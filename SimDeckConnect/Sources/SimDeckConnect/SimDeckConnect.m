#import <TargetConditionals.h>

#if SIMDECK_DEBUG && TARGET_OS_IOS && TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <Network/Network.h>

static NSString *const handled = @"SimDeckConnect.handled";
static nw_connection_t channel;
static dispatch_queue_t queue;
static BOOL paired;

static void sendData(NSData *data) {
    dispatch_data_t payload = dispatch_data_create(data.bytes, data.length, queue, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    nw_connection_send(channel, payload, NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT, true, ^(nw_error_t failure) {
        if (failure) nw_connection_cancel(channel);
    });
}

static void sendFrame(NSDictionary *frame) {
    NSError *error = nil;
    NSMutableData *data = [[NSJSONSerialization dataWithJSONObject:frame options:0 error:&error] mutableCopy];
    if (!data || data.length > 16384) {
        NSLog(@"SimDeck Connect: invalid or oversized event");
        return;
    }
    [data appendBytes:"\n" length:1];
    sendData(data);
}

static NSDictionary *safeHeaders(NSDictionary *headers) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    for (NSString *key in headers) {
        NSString *value = [headers[key] description];
        if (value.length > 256) continue;
        NSString *name = key.lowercaseString;
        if ([name isEqual:@"content-type"] || [name isEqual:@"accept"]) {
            NSString *mime = [value componentsSeparatedByString:@";"].firstObject.lowercaseString;
            if ([@[@"application/json", @"text/plain", @"text/html", @"application/octet-stream", @"*/*"] containsObject:mime])
                result[[name isEqual:@"accept"] ? @"Accept" : @"Content-Type"] = mime;
        } else if ([name isEqual:@"content-length"] && value.length > 0 && value.length < 19 &&
                   [value rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location == NSNotFound) {
            result[@"Content-Length"] = value;
        } else if ([name isEqual:@"content-encoding"] && [@[@"gzip", @"br", @"deflate", @"identity"] containsObject:value]) {
            result[@"Content-Encoding"] = value;
        }
    }
    return result;
}

static NSDictionary *preview(NSData *data) {
    if (!data.length || data.length > 32768) return nil;
    id object = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![object isKindOfClass:NSDictionary.class]) return nil;
    NSMutableDictionary *safe = [NSMutableDictionary dictionary];
    for (NSString *key in @[@"count", @"total", @"page", @"limit", @"offset", @"status", @"code", @"success", @"ok"]) {
        if ([object[key] isKindOfClass:NSNumber.class]) safe[key] = object[key];
    }
    if (safe.count < [object count]) safe[@"redacted"] = @YES;
    return safe;
}

static NSString *safePath(NSURL *url) {
    NSArray *allowed = [@"api v1 v2 v3 v4 users products items categories orders cart stores search menu profile home settings status health"
                        componentsSeparatedByString:@" "];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *part in url.pathComponents) {
        if (parts.count == 20) break;
        if (![part isEqual:@"/"]) [parts addObject:[allowed containsObject:part] ? part : @":redacted"];
    }
    return [@"/" stringByAppendingString:[parts componentsJoinedByString:@"/"]];
}

@interface SimDeckConnectProtocol : NSURLProtocol <NSURLSessionDataDelegate>
@property(nonatomic, strong) NSURLSessionDataTask *forward;
@property(nonatomic, strong) NSMutableData *previewData;
@property(nonatomic) NSUInteger received;
@property(nonatomic) NSTimeInterval started;
@property(atomic) BOOL stopped;
@end

@implementation SimDeckConnectProtocol

+ (void)load {
    @autoreleasepool {
        NSDictionary *env = NSProcessInfo.processInfo.environment;
        NSString *deviceID = env[@"SIMULATOR_UDID"];
        NSArray<NSString *> *parts = [env[@"SIMDECK_CONNECT"] componentsSeparatedByString:@":"];
        if (parts.count != 3 || !deviceID || !NSBundle.mainBundle.bundleIdentifier ||
            ![[NSUUID alloc] initWithUUIDString:parts[1]] || ![[NSUUID alloc] initWithUUIDString:parts[2]]) return;
        NSInteger port = parts.firstObject.integerValue;
        if (port < 1 || port > 65535) return;
        NSString *service = [NSString stringWithFormat:@"%ld", (long)port];
        queue = dispatch_queue_create("app.simdeck.connect", DISPATCH_QUEUE_SERIAL);
        nw_endpoint_t endpoint = nw_endpoint_create_host("127.0.0.1", service.UTF8String);
        nw_parameters_t params = nw_parameters_create_secure_tcp(NW_PARAMETERS_DISABLE_PROTOCOL, NW_PARAMETERS_DEFAULT_CONFIGURATION);
        channel = nw_connection_create(endpoint, params);
        nw_connection_set_queue(channel, queue);
        nw_connection_set_state_changed_handler(channel, ^(nw_connection_state_t state, nw_error_t error) {
            if (state == nw_connection_state_ready) {
                sendFrame(@{@"version": @1, @"appID": NSBundle.mainBundle.bundleIdentifier,
                            @"deviceID": deviceID, @"pid": @(NSProcessInfo.processInfo.processIdentifier),
                            @"token": parts[1]});
                nw_connection_receive(channel, 36, 36, ^(dispatch_data_t content, nw_content_context_t context,
                                                       bool complete, nw_error_t failure) {
                    const void *bytes = NULL;
                    size_t length = 0;
                    dispatch_data_t mapped = content ? dispatch_data_create_map(content, &bytes, &length) : nil;
                    if (failure || !mapped || length != 36 || memcmp(bytes, parts[2].UTF8String, 36) != 0) {
                        nw_connection_cancel(channel);
                        return;
                    }
                    if (![NSURLProtocol registerClass:SimDeckConnectProtocol.class]) {
                        nw_connection_cancel(channel);
                        return;
                    }
                    @synchronized (SimDeckConnectProtocol.class) { paired = YES; }
                    sendData([@"ready:1\n" dataUsingEncoding:NSUTF8StringEncoding]);
                    nw_connection_receive(channel, 1, 1, ^(dispatch_data_t data, nw_content_context_t ctx,
                                                          bool finished, nw_error_t err) {
                        nw_connection_cancel(channel);
                    });
                });
            } else if (state == nw_connection_state_failed || state == nw_connection_state_cancelled) {
                @synchronized (SimDeckConnectProtocol.class) {
                    paired = NO;
                }
                [NSURLProtocol unregisterClass:SimDeckConnectProtocol.class];
            } else if (state == nw_connection_state_waiting) {
                nw_connection_cancel(channel);
            }
        });
        nw_connection_start(channel);
    }
}

+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    @synchronized (SimDeckConnectProtocol.class) {
        if (!paired) return NO;
    }
    return ![self propertyForKey:handled inRequest:request] && request.URL.host.length > 0 &&
        [request.URL.host canBeConvertedToEncoding:NSASCIIStringEncoding] && ![request.URL.host containsString:@":"] &&
        [@[@"http", @"https"] containsObject:request.URL.scheme.lowercaseString] &&
        [@[@"GET", @"HEAD", @"POST", @"PUT", @"PATCH", @"DELETE", @"OPTIONS"] containsObject:request.HTTPMethod];
}

+ (BOOL)canInitWithTask:(NSURLSessionTask *)task {
    if (task.currentRequest.HTTPBodyStream && !task.originalRequest.HTTPBody) return NO;
    return [self canInitWithRequest:task.currentRequest];
}

+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }

- (void)startLoading {
    NSMutableURLRequest *request = [self.request mutableCopy];
    // URLSession converts data bodies to streams. Never consume the caller's stream for a preview.
    if (request.HTTPBodyStream && self.task.originalRequest.HTTPBody) request.HTTPBody = self.task.originalRequest.HTTPBody;
    [NSURLProtocol setProperty:@YES forKey:handled inRequest:request];
    NSURLSessionConfiguration *configuration = NSURLSessionConfiguration.defaultSessionConfiguration;
    configuration.protocolClasses = @[];
    NSURLSession *session = [NSURLSession sessionWithConfiguration:configuration delegate:self delegateQueue:nil];
    self.started = NSProcessInfo.processInfo.systemUptime;
    self.forward = [session dataTaskWithRequest:request];
    [self.forward resume];
    [session finishTasksAndInvalidate];
}

- (void)stopLoading {
    self.stopped = YES;
    [self.forward cancel];
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task
    didReceiveResponse:(NSURLResponse *)response completionHandler:(void (^)(NSURLSessionResponseDisposition))completion {
    if (self.stopped) { completion(NSURLSessionResponseCancel); return; }
    if ([response.MIMEType isEqual:@"application/json"]) self.previewData = [NSMutableData data];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    completion(NSURLSessionResponseAllow);
}

- (void)URLSession:(NSURLSession *)session dataTask:(NSURLSessionDataTask *)task didReceiveData:(NSData *)data {
    if (self.stopped) return;
    self.received += data.length;
    if (self.received <= 32768) [self.previewData appendData:data];
    else self.previewData = nil;
    [self.client URLProtocol:self didLoadData:data];
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
    willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
    completionHandler:(void (^)(NSURLRequest *))completion {
    NSMutableURLRequest *next = [request mutableCopy];
    [NSURLProtocol removePropertyForKey:handled inRequest:next];
    if (!self.stopped) [self.client URLProtocol:self wasRedirectedToRequest:next redirectResponse:response];
    completion(nil);
}

- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task didCompleteWithError:(NSError *)error {
    if (self.stopped) return;
    if (error) {
        [self.client URLProtocol:self didFailWithError:error];
        return;
    }
    if ([task.response isKindOfClass:NSHTTPURLResponse.class]) {
        NSHTTPURLResponse *response = (NSHTTPURLResponse *)task.response;
        NSURLRequest *request = self.request;
        NSString *origin = [NSString stringWithFormat:@"%@://%@", request.URL.scheme, request.URL.host];
        NSMutableDictionary *frame = [@{
            @"id": NSUUID.UUID.UUIDString, @"version": @1, @"method": request.HTTPMethod,
            @"origin": origin, @"path": safePath(request.URL), @"status": @(response.statusCode),
            @"durationMs": @((NSProcessInfo.processInfo.systemUptime - self.started) * 1000),
            @"bytes": @(self.received), @"requestHeaders": safeHeaders(request.allHTTPHeaderFields),
            @"responseHeaders": safeHeaders(response.allHeaderFields)
        } mutableCopy];
        if ([[request valueForHTTPHeaderField:@"Content-Type"].lowercaseString hasPrefix:@"application/json"])
            frame[@"requestJSON"] = preview(request.HTTPBody ?: self.task.originalRequest.HTTPBody);
        frame[@"responseJSON"] = preview(self.previewData);
        dispatch_async(queue, ^{ if (paired) sendFrame(frame); });
    }
    self.previewData = nil;
    [self.client URLProtocolDidFinishLoading:self];
}
@end
#endif

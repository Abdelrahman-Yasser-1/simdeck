#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI
import UniformTypeIdentifiers

struct NetworkInspector: View {
    @Bindable var monitor: NetworkMonitor
    let compact: Bool
    @Environment(DeviceHub.self) private var hub
    @Environment(\.openWindow) private var openWindow
    @State private var importToken: UUID?
    @State private var clipboardError = false
    @State private var showSetup = false
    @State private var copiedCode = false
    private var ios: Bool { monitor.target.platform == .ios }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(status).font(.callout.weight(.medium)).monospacedDigit().lineLimit(2)
                Spacer()
                if !compact {
                    if monitor.monitoring {
                        Button("Stop", systemImage: "stop.fill", action: monitor.stop)
                    } else if ios {
                        Button("Connect", systemImage: "link", action: connect)
                            .simDeckProminentButton().disabled(monitor.importing)
                            .help("Pair an iOS Simulator Debug build with the SimDeck Connect package")
                        Button("Summaries", action: start).disabled(monitor.importing)
                            .help("Start Live using CFNetwork summaries without a package")
                    } else {
                        Button("Start Live", systemImage: "play.fill", action: start)
                            .simDeckProminentButton().disabled(monitor.importing)
                    }
                    Button("Setup", systemImage: "questionmark.circle") { showSetup = true }
                        .labelStyle(.iconOnly).help("Proxy-free setup and limitations")
                        .popover(isPresented: $showSetup) { setup }
                    Menu {
                        Button("Import JSON…", action: load).disabled(monitor.importing || monitor.monitoring)
                    } label: { Label("More", systemImage: "ellipsis.circle") }
                    .labelStyle(.iconOnly).menuIndicator(.hidden).fixedSize()
                    clear
                }
            }.controlSize(.small)
            if let error = monitor.error { Text(error).font(.caption).foregroundStyle(.red) }
            if !compact, let code = monitor.setupCode { pairing(code) }
            if !compact && monitor.paired && monitor.waiting {
                UnavailableNote("Connected · Waiting for a supported URLSession response. Use the app now.")
            }
            if monitor.waiting && monitor.session != nil {
                UnavailableNote("Showing earlier results until the first live response replaces them.")
            }
            if compact {
                ForEach(monitor.recent) { event in
                    Button {
                        monitor.reveal(event)
                        openMonitor()
                    } label: { row(event) }.buttonStyle(.plain)
                }
                HStack {
                    Button("Open Monitor", action: openMonitor).simDeckProminentButton()
                    Spacer()
                    clear
                }
            } else if monitor.setupCode != nil {
                Spacer(minLength: 0)
            } else if monitor.session?.events.isEmpty ?? true {
                ContentUnavailableView {
                    Label(monitor.monitoring ? "Waiting for HTTP responses" : "Monitor a running debug app",
                          systemImage: "network")
                } description: {
                    Text(monitor.paired ? "Only new requests handled by the debug package appear here." : sourceDescription)
                } actions: {
                    Button("Setup and limitations") { showSetup = true }
                    if !monitor.monitoring {
                        Button("Import JSON…", action: load).disabled(monitor.importing)
                    }
                }
            } else {
                inspector
            }
        }
        .onDisappear {
            if let importToken { monitor.cancel(importToken) }
            if !compact { monitor.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            monitor.stop()
        }
    }

    private var status: String {
        if monitor.importing { return "Importing…" }
        if monitor.setupCode != nil { return "Pairing" }
        if monitor.paired { return monitor.waiting ? "Connected · v1" : "Connect · Live · \(monitor.session?.events.count ?? 0)" }
        if monitor.waiting { return "Waiting for HTTP" }
        guard let session = monitor.session else { return "Disconnected" }
        if monitor.fromDiagnostics {
            return "\(monitor.monitoring ? "Live" : "Stopped") · \(session.events.count)"
        }
        return session.events.count == 1 ? "Imported · 1 event" : "Imported · \(session.events.count) events"
    }

    private var sourceDescription: String {
        if ios {
            return "Connect pairs with a Debug build for method, host, redacted route, headers and JSON previews. Summaries works without the package and shows only status, timing and size."
        }
        return "Requires OkHttp response logging or an Android Studio logpoint. Requests without log entries won't appear."
    }

    private var connectInstructions: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("1. Add the local SimDeckConnect package to your app target in Xcode. Add -ObjC to Other Linker Flags for Debug.")
            Text("2. Choose Connect. In Edit Scheme → Run → Arguments, add the environment variable SIMDECK_CONNECT and paste the setup value.")
            Text("3. Run the Debug build on this simulator and wait for Connected. Remove the variable after testing.")
        }.font(.callout).fixedSize(horizontal: false, vertical: true)
    }

    private func pairing(_ code: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pair this app in Xcode").font(.headline)
            connectInstructions
            HStack {
                Text("SIMDECK_CONNECT").font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                Spacer()
                Button(copiedCode ? "Copied" : "Copy value", systemImage: "doc.on.doc") {
                    let board = NSPasteboard.general
                    board.prepareForNewContents(with: .currentHostOnly)
                    copiedCode = board.setString(code, forType: .string)
                }
            }
            UnavailableNote("One use · Expires in 5 minutes. Keep this window open. Stop revokes the code.")
        }.padding(12).simDeckCard()
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ios ? "SimDeck Connect · v1" : "Live HTTP summaries").font(.headline)
            Text(monitor.target.appID).textSelection(.enabled)
            Text(monitor.target.deviceID).font(.caption).textSelection(.enabled)
            Text(sourceDescription)
            if monitor.target.platform == .ios {
                connectInstructions
                UnavailableNote("Supports shared URLSession data tasks, not all custom sessions. Requires an Xcode Debug build with a debug dylib. For Summaries, leave unified logging enabled.")
            } else {
                Text("Run a debuggable build. If OkHttp BASIC logs are absent, attach Android Studio and add a non-suspending breakpoint where a Kotlin OkHttp response is available. In Evaluate and log, use:")
                Text(#"android.util.Log.i("SimDeckHTTP", "SimDeckHTTP ${response.request.method} ${response.request.url.scheme}://${response.request.url.host} ${response.code} ${response.receivedResponseAtMillis - response.sentRequestAtMillis}")"#)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                Text("Adjust the variable name to match your code. Remove the breakpoint when done.")
            }
            UnavailableNote("No proxy or certificate is installed. Clear stops monitoring and removes rows. Leaving this inspector stops monitoring.")
        }.fixedSize(horizontal: false, vertical: true).padding().frame(width: 350)
    }

    private func connect() {
        guard let device = hub.selectedDevice, currentTarget == monitor.target else { return }
        copiedCode = false
        monitor.connect(using: hub.ios, on: device)
    }

    private func start() {
        guard let device = hub.selectedDevice, currentTarget == monitor.target else { return }
        monitor.start(using: hub.controller(for: device.platform) as? any NetworkDiagnosticsCapable, on: device)
    }

    private var clear: some View {
        Button("Clear", systemImage: "trash") {
            monitor.clear()
            clipboardError = false
        }
        .disabled(monitor.session == nil && !monitor.importing && monitor.error == nil && !monitor.monitoring)
    }

    private var inspector: some View {
        let rows = monitor.visible
        let selected = monitor.selected
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Show", selection: $monitor.scope) {
                    ForEach(NetworkMonitor.Scope.allCases, id: \.self) { Text($0.rawValue) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                Spacer()
                Button("Copy Prompt", systemImage: "doc.on.doc") {
                    clipboardError = !monitor.copyPrompt(to: .general)
                }.disabled(rows.isEmpty).help("Copy only the visible sanitized summaries")
            }
            if clipboardError { Text("Could not copy the summaries.").font(.caption).foregroundStyle(.red) }
            TextField("Filter by method, host, route, status or log level", text: $monitor.query)
                .textFieldStyle(.roundedBorder)
            if let selected {
                GeometryReader { geometry in
                    let list = List(rows, selection: Binding(
                        get: { Optional(selected.id) }, set: { monitor.selection = $0 })
                    ) { event in row(event).tag(event.id) }
                    .listStyle(.plain).scrollContentBackground(.hidden)
                    if geometry.size.width >= 640 {
                        HStack(alignment: .top, spacing: 14) {
                            list.frame(width: geometry.size.width * 0.46)
                            Divider()
                            details(selected)
                        }
                    } else {
                        VStack {
                            list.frame(height: geometry.size.height * 0.45)
                            Divider()
                            details(selected)
                        }
                    }
                }
            } else {
                ContentUnavailableView("No matching events", systemImage: "magnifyingglass")
            }
        }
    }

    private func row(_ event: NetworkSession.Event) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(event.summary).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle((event.status ?? 0) >= 400 ? Color.red : Color.primary)
            if let details = event.details {
                Text(details.path).font(.system(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle)
            }
            HStack {
                Text(event.timestamp?.formatted(date: .omitted, time: .standard) ?? "Time unavailable")
                Spacer()
                Text(size(event))
            }.font(.caption).foregroundStyle(.secondary)
        }.monospacedDigit().padding(.vertical, 4).contentShape(Rectangle())
    }

    private func size(_ event: NetworkSession.Event) -> String {
        event.bytes.map { ByteCountFormatter.string(fromByteCount: Int64($0), countStyle: .file) } ?? "Size unavailable"
    }

    private func details(_ event: NetworkSession.Event) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("Summary").font(.headline)
                Text(event.summary).textSelection(.enabled)
                LabeledContent("Timestamp", value: event.timestamp?.ISO8601Format() ?? "Unavailable")
                if event.isRequest {
                    switch event.kind {
                    case .request(let method, _, let host):
                        LabeledContent("Request", value: "\(method) \(host)")
                    case .transaction(let host):
                        LabeledContent("Host", value: host ?? "Unavailable")
                        LabeledContent("Method", value: "Unavailable")
                    case .log: EmptyView()
                    }
                    LabeledContent("Response", value: event.status.map(String.init) ?? "Pending")
                    if let detail = event.details {
                        Text(detail.path).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                        UnavailableNote("Sanitized preview. Query strings, private headers and unapproved values are omitted.")
                        payload("Request", headers: detail.requestHeaders, json: detail.requestJSON)
                        payload("Response", headers: detail.responseHeaders, json: detail.responseJSON)
                    } else {
                        UnavailableNote(ios ? "Summary only. Use Connect with a supported Debug build for request details."
                                        : "Paths, headers and bodies are unavailable in request summaries.")
                    }
                } else {
                    UnavailableNote("Log messages are unavailable in imported summaries.")
                }
                Divider()
                Text("Metrics").font(.headline)
                LabeledContent("Size", value: size(event))
                if event.isRequest { LabeledContent("Duration", value: event.elapsed ?? "Unavailable") }
                if let curl = event.curl {
                    Divider()
                    Text("Sanitized cURL · host only").font(.headline)
                    Text(curl).font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
        }
    }

    private func payload(_ title: String, headers: [String: String], json: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            Text(title).font(.headline)
            if headers.isEmpty { UnavailableNote("No displayable headers.") }
            ForEach(headers.keys.sorted(), id: \.self) { key in
                LabeledContent(key, value: headers[key] ?? "").font(.callout)
            }
            if let json {
                Text(json).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            } else {
                UnavailableNote("No supported JSON object to preview.")
            }
        }
    }

    private func openMonitor() {
        SimDeckWindows.showNetwork(monitor: true, hub: hub, using: openWindow)
    }

    private var currentTarget: NetworkSession.Target? {
        guard let device = hub.selectedDevice, let id = hub.targetApp.identifier(for: device.platform) else { return nil }
        return NetworkSession.Target(platform: device.platform, deviceID: device.id, appID: id)
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        let token = monitor.beginImport()
        importToken = token
        guard panel.runModal() == .OK, let url = panel.url else {
            monitor.cancel(token)
            return
        }
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                try NetworkSession.read(from: url)
            }.result
            monitor.finish(result, token: token, current: currentTarget)
        }
    }
}
#endif

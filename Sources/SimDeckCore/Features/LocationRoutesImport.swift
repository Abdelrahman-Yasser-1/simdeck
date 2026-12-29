import Foundation

/// Reads routes the user brings in: a GPX file or a "latitude,longitude" list, one point per line.
public enum LocationRouteImport {
    /// Long GPX tracks are thinned to this many points, so the simctl command stays a sensible size.
    public static let maxPoints = 1000

    /// Reads GPX or a plain list, whichever `text` is. `fallbackName` is used when the text has no name.
    public static func route(
        from text: String, fallbackName: String,
        speedMetersPerSecond: Double = LocationRouteSpeed.car.metersPerSecond
    ) throws -> LocationRoute {
        let parsed: (points: [LocationRoutePoint], name: String?)
        if looksLikeGPX(text) {
            parsed = try parseGPX(text)
        } else {
            parsed = (try parsePlainList(text), nil)
        }
        let name = parsed.name.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        let route = LocationRoute(
            name: name ?? fallbackName, waypoints: thinned(parsed.points), speedMetersPerSecond: speedMetersPerSecond)
        try route.validate()
        return route
    }

    static func looksLikeGPX(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("<gpx") || lower.contains("<trkpt") || lower.contains("<rtept") || lower.contains("<wpt")
    }

    /// Track points if there are any, else route points, else waypoints (the kind Xcode's GPX files use).
    public static func parseGPX(_ text: String) throws -> (points: [LocationRoutePoint], name: String?) {
        var byKind: [String: [LocationRoutePoint]] = [:]
        let tags = try NSRegularExpression(pattern: "<(trkpt|rtept|wpt)(\\s[^>]*)?/?>", options: [.caseInsensitive])
        let attributes = try NSRegularExpression(
            pattern: "(?:^|\\s)(lat|lon)\\s*=\\s*(?:\"([^\"]*)\"|'([^']*)')", options: [.caseInsensitive])
        let ns = text as NSString
        for match in tags.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let kind = ns.substring(with: match.range(at: 1)).lowercased()
            guard match.range(at: 2).location != NSNotFound else {
                throw CommandError.invalidInput("A <\(kind)> point in the GPX has no lat and lon.")
            }
            let attributeText = ns.substring(with: match.range(at: 2))
            let attrNS = attributeText as NSString
            var values: [String: String] = [:]
            for attr in attributes.matches(in: attributeText, range: NSRange(location: 0, length: attrNS.length)) {
                let key = attrNS.substring(with: attr.range(at: 1)).lowercased()
                let valueRange = attr.range(at: 2).location != NSNotFound ? attr.range(at: 2) : attr.range(at: 3)
                values[key] = attrNS.substring(with: valueRange)
            }
            guard let lat = values["lat"].flatMap(number), let lon = values["lon"].flatMap(number) else {
                throw CommandError.invalidInput("A <\(kind)> point in the GPX has no usable lat and lon.")
            }
            let point = LocationRoutePoint(latitude: lat, longitude: lon)
            guard point.isValid else {
                throw CommandError.invalidInput("The GPX has a point that isn't a real place (\(lat), \(lon)).")
            }
            byKind[kind, default: []].append(point)
        }
        guard let points = byKind["trkpt"] ?? byKind["rtept"] ?? byKind["wpt"] else {
            throw CommandError.invalidInput("The GPX has no points. SimDeck reads <trkpt>, <rtept> and <wpt> points.")
        }
        return (points, gpxName(text))
    }

    /// The file's, track's or route's `<name>`. Names inside single points (such as an Xcode
    /// waypoint's) are left out, so the first name before any track or route point wins.
    static func gpxName(_ text: String) -> String? {
        guard let waypoints = try? NSRegularExpression(
                pattern: "<wpt(\\s[^>]*)?/>|<wpt(\\s[^>]*)?>.*?</wpt>", options: [.caseInsensitive, .dotMatchesLineSeparators]),
              let name = try? NSRegularExpression(pattern: "<name>([^<]{1,120})</name>", options: [.caseInsensitive])
        else { return nil }
        let full = text as NSString
        let stripped = waypoints.stringByReplacingMatches(
            in: text, range: NSRange(location: 0, length: full.length), withTemplate: "") as NSString
        var limit = stripped.length
        for tag in ["<trkpt", "<rtept"] {
            let found = stripped.range(of: tag, options: .caseInsensitive)
            if found.location != NSNotFound { limit = min(limit, found.location) }
        }
        guard let match = name.firstMatch(in: stripped as String, range: NSRange(location: 0, length: limit)) else {
            return nil
        }
        return stripped.substring(with: match.range(at: 1))
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// One `latitude,longitude` per line, as maps apps copy them. Blank lines and lines starting with `#` are skipped.
    public static func parsePlainList(_ text: String) throws -> [LocationRoutePoint] {
        var points: [LocationRoutePoint] = []
        for (index, rawLine) in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).enumerated() {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: ",", omittingEmptySubsequences: false)
            guard parts.count == 2, let lat = number(String(parts[0])), let lon = number(String(parts[1])) else {
                throw CommandError.invalidInput(
                    "Line \(index + 1) should be \"latitude, longitude\", such as 30.0444, 31.2357.")
            }
            let point = LocationRoutePoint(latitude: lat, longitude: lon)
            guard point.isValid else {
                throw CommandError.invalidInput(
                    "Line \(index + 1) isn't a real place. Latitude goes from -90 to 90 and longitude from -180 to 180.")
            }
            points.append(point)
        }
        return points
    }

    /// Keeps the first and last points and evenly spaced ones between, up to `limit`.
    public static func thinned(_ points: [LocationRoutePoint], limit: Int = maxPoints) -> [LocationRoutePoint] {
        guard points.count > limit, limit >= 2 else { return points }
        let step = Double(points.count - 1) / Double(limit - 1)
        return (0..<limit).map { points[Int((Double($0) * step).rounded())] }
    }

    private static func number(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        return value
    }
}

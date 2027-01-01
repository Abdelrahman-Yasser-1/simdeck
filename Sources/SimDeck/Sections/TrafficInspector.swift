#if os(macOS)
import SwiftUI
import SimDeckCore
import UniformTypeIdentifiers

struct TrafficInspector: View {
    @Bindable var session: TrafficSession
    var compact = false
    @AppStorage("slowRequest") var threshold = 500
    @AppStorage("trafficType") var scope = "All"
    @AppStorage("hideBodies") var hideBodies = false
    @State private var tab = "Overview"
    @State private var error = ""
    @State private var copied: UUID?
    @Environment(\.openWindow) private var openWindow
    @Environment(DeviceHub.self) private var hub

    private var visible: [TrafficEntry] {
        session.rows.filter { row in
            let image =
                row.headers.localizedCaseInsensitiveContains("image/")
                || ["jpg", "jpeg", "png", "webp", "gif", "svg"].contains(
                    (row.path as NSString).pathExtension.lowercased())
            return (scope == "All" || (scope == "Images") == image)
                && row.matches(session.query, filter: session.filter, threshold: Double(threshold))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(session.sample ? "Sample traffic" : "Imported HAR").font(.headline)
                Spacer()
                if session.sample {
                    if !compact {
                        Picker("Simulation", selection: $session.sampleSpeed) {
                            ForEach([NetworkProfile.full, .lte, .umts, .edge, .offline]) {
                                Text($0.displayName).tag($0)
                            }
                        }.labelsHidden().fixedSize()
                    }
                    Button(session.paused ? "Resume" : "Pause", systemImage: session.paused ? "play" : "pause") {
                        session.paused.toggle()
                    }
                    Button("Simulate request", systemImage: "plus") { session.simulate() }
                        .labelStyle(.iconOnly).disabled(session.paused).help("Simulate a request")
                }
                if !compact {
                    Button("Import HAR…", action: load).help(
                        "Replace this session with up to 500 requests from a local HTTP Archive")
                    Button("Clear", systemImage: "trash") { session.clear() }
                        .labelStyle(.iconOnly).disabled(session.rows.isEmpty).help("Clear session")
                }
            }.controlSize(.small)
            if !error.isEmpty { Text(error).foregroundStyle(.red).font(.caption) }
            if compact {
                ForEach(session.rows.prefix(3)) { row in
                    Button {
                        session.selection = row.id
                        openMonitor()
                    } label: {
                        line(row)
                    }.buttonStyle(.plain)
                }
                Button {
                    openMonitor()
                } label: {
                    Label("Open Network", systemImage: "waveform.path.ecg").frame(maxWidth: .infinity)
                }.simDeckProminentButton()
            } else if session.rows.isEmpty {
                ContentUnavailableView {
                    Label("Inspect requests", systemImage: "waveform.path.ecg")
                } description: {
                    Text("Import a local HAR or explore simulated requests. No device traffic is intercepted.")
                } actions: {
                    Button("Show sample traffic") { for _ in 0..<5 { session.simulate() } }
                        .simDeckProminentButton().disabled(session.paused)
                }
            } else {
                metrics
                GeometryReader { geometry in
                    if geometry.size.width >= 640 {
                        HStack(alignment: .top, spacing: 16) {
                            requests.frame(width: geometry.size.width * 0.47)
                            Divider()
                            details
                        }
                    } else {
                        VStack {
                            requests.frame(height: geometry.size.height * 0.43)
                            Divider()
                            details
                        }
                    }
                }
            }
        }
    }

    private func openMonitor() {
        hub.workspace.historyPage = nil
        hub.parent?.selectedDeviceID = hub.selectedDeviceID
        UserDefaults.standard.set(FeatureGroup.networking.rawValue, forKey: "selectedFeatureGroup")
        SimDeckWindows.showMain(using: openWindow)
    }

    private var metrics: some View {
        let rows = session.rows
        return HStack(spacing: 18) {
            Text("\(rows.count) total")
            Text("\(rows.filter(\.failed).count) failed").foregroundStyle(.red)
            Text("\(rows.filter { $0.duration >= Double(threshold) }.count) slow")
            Text(ByteCountFormatter.string(fromByteCount: rows.reduce(0) { $0 + Int64($1.size) }, countStyle: .file))
            Spacer()
        }
        .font(.callout.weight(.medium)).monospacedDigit().padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 14))
    }

    private var requests: some View {
        VStack {
            HStack {
                TextField("Filter requests", text: $session.query).textFieldStyle(.roundedBorder)
                Picker("Filter", selection: $session.filter) {
                    ForEach(TrafficFilter.allCases, id: \.self) { Text($0.rawValue) }
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
            }
            let rows = visible
            if rows.isEmpty {
                Text("No matches · \(scope)").foregroundStyle(.secondary).padding()
            }
            List(
                rows,
                selection: Binding(
                    get: {
                        rows.first(where: { $0.id == session.selection })?.id ?? rows.first?.id
                    }, set: { session.selection = $0 })
            ) { row in line(row).tag(row.id) }
            .listStyle(.plain).scrollContentBackground(.hidden)
        }
    }

    private func line(_ row: TrafficEntry) -> some View {
        HStack(spacing: 10) {
            Text(row.status == 0 ? "–" : "\(row.status)")
                .font(.caption.bold()).monospacedDigit().frame(width: 40, height: 24)
                .foregroundStyle(row.failed ? Color.red : .green)
                .background((row.failed ? Color.red : .green).opacity(0.12), in: Capsule())
            VStack(alignment: .leading) {
                Text(row.summary).font(.callout.weight(.medium))
                Text(row.host).foregroundStyle(.secondary).font(.caption)
            }.lineLimit(1).truncationMode(.middle)
            Spacer()
            VStack(alignment: .trailing) {
                Text(row.elapsed)
                Text(row.bytes).foregroundStyle(.secondary)
            }.font(.caption).monospacedDigit()
        }.padding(.vertical, 5).contentShape(Rectangle())
    }

    @ViewBuilder private var details: some View {
        let rows = visible
        if let row = rows.first(where: { $0.id == session.selection }) ?? rows.first {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(row.summary).font(.title3.bold())
                    Text(row.url).foregroundStyle(.secondary).textSelection(.enabled)
                    Picker("Details", selection: $tab) {
                        ForEach(["Overview", "Headers", "Response"], id: \.self) { Text($0) }
                    }.labelsHidden().pickerStyle(.segmented)
                    HStack {
                        if session.sample {
                            Button("Replay", systemImage: "arrow.counterclockwise") {
                                session.filter = .all
                                session.query = ""
                                session.simulate(replaying: row)
                            }.disabled(session.paused)
                        }
                        Button(copied == row.id ? "Copied" : "Copy report", systemImage: "doc.on.doc") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(row.report(hideBody: hideBodies), forType: .string)
                            copied = row.id
                        }
                    }.controlSize(.small)
                    if tab == "Overview" {
                        LabeledContent("Status", value: row.status == 0 ? "No connection" : "\(row.status)")
                        LabeledContent("Duration", value: row.elapsed)
                        LabeledContent("Response size", value: row.bytes)
                        Divider()
                        Text("Timing").font(.headline)
                        ForEach(["blocked", "dns", "connect", "ssl", "send", "wait", "receive"], id: \.self) { phase in
                            if let ms = row.timings[phase] {
                                HStack {
                                    Text(phase == "dns" ? "DNS" : phase.capitalized).frame(
                                        width: 62, alignment: .leading)
                                    ProgressView(value: min(ms / max(row.duration, 1), 1))
                                    Text(String(format: "%.0f ms", ms)).monospacedDigit()
                                }.font(.caption)
                            }
                        }
                    } else {
                        Text(
                            tab == "Headers"
                                ? row.headers
                                : hideBodies
                                    ? "Hidden in Network settings" : row.body.isEmpty ? "No response body" : row.body
                        )
                        .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 4)
            }
        }
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "har") ?? .data, .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        error = ""
        Task {
            do {
                let entries = try await Task.detached {
                    let file = try FileHandle(forReadingFrom: url)
                    defer { try? file.close() }
                    let limit = 32 * 1024 * 1024
                    guard let data = try file.read(upToCount: limit + 1), data.count <= limit else {
                        throw CocoaError(.fileReadTooLarge)
                    }
                    return try TrafficEntry.read(data)
                }.value
                if entries.isEmpty { error = "No HTTP requests in this archive." } else { session.load(entries) }
            } catch { self.error = "Choose a valid HTTP Archive up to 32 MB." }
        }
    }
}
#endif

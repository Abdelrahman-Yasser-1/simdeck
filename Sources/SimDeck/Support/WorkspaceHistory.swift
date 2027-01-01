#if os(macOS)
import SwiftUI
import Charts

enum HistoryPage: String, CaseIterable {
    case library = "Library"
    case builds = "Build insights"
    var symbol: String { self == .library ? "photo.stack" : "chart.bar" }
}

struct CaptureLibrary: View {
    @State private var files: [URL] = []
    @State private var error = ""
    @State private var search = ""
    @AppStorage(SettingsKey.saveFolder) private var path = ""

    var body: some View {
        VStack {
            HStack {
                TextField("Search captures", text: $search).textFieldStyle(.roundedBorder)
                Button("Refresh", systemImage: "arrow.clockwise", action: refresh)
                Button("Show folder") { NSWorkspace.shared.open(AppSettings.saveFolder) }
            }
            if files.isEmpty {
                ContentUnavailableView(
                    "No captures", systemImage: "photo.stack",
                    description: Text(
                        error.isEmpty
                            ? "Screenshots and recordings saved in \(AppSettings.saveFolder.path) appear here." : error)
                )
            } else {
                List(
                    files.filter { search.isEmpty || $0.lastPathComponent.localizedCaseInsensitiveContains(search) },
                    id: \.self
                ) { file in
                    HStack {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: file.path))
                        Text(file.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button("Open") { NSWorkspace.shared.open(file) }
                        Button("Reveal") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                    }.padding(.vertical, 5)
                }
            }
        }.padding().onChange(of: path, initial: true) { refresh() }
    }

    private func refresh() {
        do {
            let folder = try AppSettings.ensuredSaveFolder()
            files = try FileManager.default.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey], options: .skipsHiddenFiles
            )
            .filter {
                ["png", "gif", "mp4", "mov", "jpg", "jpeg"].contains($0.pathExtension.lowercased())
                    && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
            }
            .sorted { date($0) > date($1) }
            error = ""
        } catch {
            self.error = error.localizedDescription
            files = []
        }
    }

    private func date(_ file: URL) -> Date {
        (try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
    }
}

struct BuildRun: Identifiable {
    let id: String
    let title: String
    let date: Date
    let duration: Double

    static func read(_ data: Data) throws -> [Self] {
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let root = plist as? [String: Any], let logs = root["logs"] as? [String: [String: Any]] else { return [] }
        return logs.compactMap { key, record -> Self? in
            guard let start = record["timeStartedRecording"] as? Double,
                let end = record["timeStoppedRecording"] as? Double, end > start
            else { return nil }
            return Self(
                id: key, title: record["title"] as? String ?? "Build",
                date: Date(timeIntervalSinceReferenceDate: start), duration: end - start)
        }.sorted { $0.date > $1.date }
    }
}

struct BuildHistory: View {
    @State private var rows: [BuildRun] = []
    @State private var message = "Choose a project’s Logs/Build/LogStoreManifest.plist in Xcode DerivedData."

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Recent builds").font(.title2.bold())
                Spacer()
                Button("Choose build log…", action: load).simDeckProminentButton()
            }
            if rows.isEmpty {
                ContentUnavailableView("Xcode build history", systemImage: "chart.bar", description: Text(message))
            } else {
                let times = rows.map(\.duration).sorted()
                HStack(spacing: 24) {
                    Text(String(format: "Latest  %.1f s", rows[0].duration))
                    ForEach([75, 95], id: \.self) { p in
                        Text(String(format: "P%d  %.1f s", p, times[(times.count * p - 1) / 100]))
                    }
                }.font(.headline).monospacedDigit()
                Chart(Array(rows.prefix(14).reversed())) { run in
                    BarMark(x: .value("Build", run.id), y: .value("Seconds", run.duration))
                        .cornerRadius(5)
                }.chartXAxis(.hidden).frame(height: 160)
                List(rows) { row in
                    HStack {
                        Text(row.title).lineLimit(1)
                        Spacer()
                        Text(row.date.formatted()).foregroundStyle(.secondary)
                        Text(String(format: "%.1f s", row.duration)).monospacedDigit()
                    }
                }
            }
        }.padding(20)
    }

    private func load() {
        let panel = NSOpenPanel()
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            "Library/Developer/Xcode/DerivedData")
        panel.message = "Select a project’s Logs/Build/LogStoreManifest.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            rows = try BuildRun.read(Data(contentsOf: url))
            message = "No completed builds found in this file."
        } catch {
            rows = []
            message = error.localizedDescription
        }
    }
}
#endif

#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI

/// Takes a PNG screenshot of the picked simulator or emulator, saves it in the
/// save folder and, if asked, copies it to the clipboard.
struct ScreenshotSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("screenshotCopyToClipboard") private var copyToClipboard = true
    @State private var lastFile: URL?

    var body: some View {
        SectionCard(title: "Screenshot", systemImage: "camera") {
            Button(action: takeScreenshot) {
                Label("Take screenshot", systemImage: "camera").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .simDeckProminentButton()
            .disabled(hub.isBusy || hub.selectedDevice == nil)
            Toggle("Copy to clipboard", isOn: $copyToClipboard)
                .toggleStyle(.switch).controlSize(.small)
            if let lastFile {
                HStack(spacing: 6) {
                    Text(lastFile.lastPathComponent)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Button("Show in Finder") { showInFinder(lastFile) }
                        .controlSize(.small)
                }
            }
        }
    }

    private func takeScreenshot() {
        let copy = copyToClipboard
        hub.perform("Taking a screenshot…") { device, controller in
            guard let capable = controller as? any ScreenshotCapable else {
                throw CommandError.unsupported("This device can't take screenshots.")
            }
            let folder = try AppSettings.ensuredSaveFolder()
            let name = ScreenshotNaming.fileName(deviceName: device.name, date: Date())
            let url = ScreenshotNaming.uniqueURL(in: folder, fileName: name)
            try await capable.takeScreenshot(on: device, to: url)
            hub.workspace.captureFiles[device.id] = url
            lastFile = url
            guard copy else { return "Saved \(url.lastPathComponent)" }
            if ScreenshotClipboard.copy(fileAt: url) {
                return "Saved \(url.lastPathComponent) and copied it"
            }
            return "Saved \(url.lastPathComponent), but couldn't copy it to the clipboard"
        }
    }

    private func showInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            hub.show(.failure("That screenshot was moved or deleted."))
            lastFile = nil
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

/// Puts a saved PNG on the clipboard as PNG and TIFF, so any app can paste it.
@MainActor
enum ScreenshotClipboard {
    static func copy(fileAt url: URL) -> Bool {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return false }
        let item = NSPasteboardItem()
        _ = item.setData(data, forType: .png)
        if let tiff = NSImage(data: data)?.tiffRepresentation {
            _ = item.setData(tiff, forType: .tiff)
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }
}
#endif

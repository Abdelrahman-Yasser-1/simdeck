#if os(macOS)
import AppKit
import SimDeckCore
import SwiftUI
import UniformTypeIdentifiers

/// Puts a screenshot in a plain device frame on a colored background, with an
/// optional caption, at a store size. Works the same for iOS and Android.
struct FramedScreenshotSection: View {
    @Environment(DeviceHub.self) private var hub
    @AppStorage("framedScreenshotStyle") private var styleJSON = ""
    @State private var lastFile: URL?
    @State private var showStyle = false

    private var style: FramedScreenshotStyle { FramedScreenshotStyle(jsonString: styleJSON) }

    var body: some View {
        SectionCard(title: "Framed screenshot", systemImage: "iphone.gen3") {
            HStack(spacing: 8) {
                Button("Frame screenshot", action: frameNewScreenshot)
                    .simDeckProminentButton()
                    .disabled(hub.isBusy || hub.selectedDevice == nil)
                    .help("Takes a new screenshot and puts it in a device frame")
                Button("Frame image…", action: frameImage)
                    .disabled(hub.isBusy)
                    .help("Puts an existing image in a device frame")
            }
            Picker("Size", selection: binding(\.canvas)) {
                ForEach(FramedScreenshotCanvas.allCases) { canvas in
                    Text(canvas.displayName).tag(canvas)
                }
            }
            .pickerStyle(.menu)
            TextField("Caption (optional)", text: binding(\.caption))
                .textFieldStyle(.roundedBorder)
            DisclosureGroup("Style", isExpanded: $showStyle) {
                styleControls
                    .padding(.top, 4)
            }
            .font(.callout)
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

    private var styleControls: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                ColorPicker("Background", selection: colorBinding(\.background), supportsOpacity: false)
                Toggle("Fade to", isOn: gradientOn)
                    .toggleStyle(.checkbox)
                if style.gradientEnd != nil {
                    ColorPicker("Fade color", selection: gradientColor, supportsOpacity: false)
                        .labelsHidden()
                }
            }
            Picker("Frame", selection: binding(\.frameColor)) {
                ForEach(FramedScreenshotFrameColor.allCases) { color in
                    Text(color.displayName).tag(color)
                }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 10) {
                Picker("Camera", selection: binding(\.camera)) {
                    ForEach(FramedScreenshotCamera.allCases) { camera in
                        Text(camera.displayName).tag(camera)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                Picker("Caption", selection: binding(\.captionPosition)) {
                    ForEach(FramedScreenshotCaptionPosition.allCases) { position in
                        Text(position.displayName).tag(position)
                    }
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 170)
            }
            Button("Reset style") { styleJSON = "" }
                .controlSize(.small)
        }
    }

    // MARK: Bindings into the saved style

    private func binding<Value>(_ keyPath: WritableKeyPath<FramedScreenshotStyle, Value>) -> Binding<Value> {
        Binding(
            get: { style[keyPath: keyPath] },
            set: { newValue in
                var updated = style
                updated[keyPath: keyPath] = newValue
                styleJSON = updated.jsonString
            })
    }

    private func colorBinding(_ keyPath: WritableKeyPath<FramedScreenshotStyle, FramedScreenshotColor>) -> Binding<Color> {
        Binding(
            get: { style[keyPath: keyPath].swiftUIColor },
            set: { newValue in
                var updated = style
                updated[keyPath: keyPath] = FramedScreenshotColor(swiftUIColor: newValue)
                styleJSON = updated.jsonString
            })
    }

    private var gradientOn: Binding<Bool> {
        Binding(
            get: { style.gradientEnd != nil },
            set: { isOn in
                var updated = style
                updated.gradientEnd = isOn ? FramedScreenshotSectionDefaults.fadeColor : nil
                styleJSON = updated.jsonString
            })
    }

    private var gradientColor: Binding<Color> {
        Binding(
            get: { (style.gradientEnd ?? FramedScreenshotSectionDefaults.fadeColor).swiftUIColor },
            set: { newValue in
                var updated = style
                updated.gradientEnd = FramedScreenshotColor(swiftUIColor: newValue)
                styleJSON = updated.jsonString
            })
    }

    // MARK: Actions

    private func frameNewScreenshot() {
        let style = self.style
        hub.perform("Taking and framing a screenshot…") { device, controller in
            guard let capable = controller as? any ScreenshotCapable else {
                throw CommandError.unsupported("This device can't take screenshots.")
            }
            let temp = FileManager.default.temporaryDirectory
                .appendingPathComponent("SimDeck-frame-\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: temp) }
            try await capable.takeScreenshot(on: device, to: temp)
            let folder = try AppSettings.ensuredSaveFolder()
            let name = FramedScreenshotNaming.framedFileName(
                for: ScreenshotNaming.fileName(deviceName: device.name, date: Date()))
            let url = ScreenshotNaming.uniqueURL(in: folder, fileName: name)
            try FramedScreenshotRenderer.render(imageAt: temp, style: style, to: url)
            hub.workspace.captureFiles[device.id] = url
            lastFile = url
            return "Saved \(url.lastPathComponent)"
        }
    }

    private func frameImage() {
        // Read these before the open panel takes focus, which can close the menu bar window.
        let hub = self.hub
        let style = self.style
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Frame"
        panel.message = "Pick a screenshot to put in a frame."
        NSApp.activate()
        guard panel.runModal() == .OK, let source = panel.url else { return }
        do {
            let folder = try AppSettings.ensuredSaveFolder()
            let name = FramedScreenshotNaming.framedFileName(for: source.lastPathComponent)
            let url = ScreenshotNaming.uniqueURL(in: folder, fileName: name)
            try FramedScreenshotRenderer.render(imageAt: source, style: style, to: url)
            lastFile = url
            hub.show(.success("Saved \(url.lastPathComponent)"))
        } catch {
            hub.show(.failure(error.localizedDescription))
        }
    }

    private func showInFinder(_ url: URL) {
        guard FileManager.default.fileExists(atPath: url.path) else {
            hub.show(.failure("That framed picture was moved or deleted."))
            lastFile = nil
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

enum FramedScreenshotSectionDefaults {
    /// The second color when "Fade to" is first turned on: a deep indigo.
    static let fadeColor = FramedScreenshotColor(red: 0.20, green: 0.16, blue: 0.55)
}
#endif

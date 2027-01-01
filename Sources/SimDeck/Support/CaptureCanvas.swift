#if os(macOS)
import SwiftUI
import SimDeckCore

/// Preview the most recent explicit capture. No background screen polling.
struct CaptureCanvas: View {
    let device: Device
    @Environment(DeviceHub.self) private var hub
    @State private var zoom = 1.0
    @State private var image: NSImage?
    @State private var offset = CGSize.zero
    @GestureState private var drag = CGSize.zero

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(
                        LinearGradient(
                            colors: [.blue.opacity(0.22), .purple.opacity(0.16), .pink.opacity(0.12)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                if let image {
                    Image(nsImage: image).resizable().scaledToFit()
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        .padding(22).scaleEffect(zoom)
                        .offset(x: offset.width + drag.width, y: offset.height + drag.height)
                        .gesture(
                            DragGesture().updating($drag) { value, state, _ in state = value.translation }
                                .onEnded { value in
                                    offset.width += value.translation.width
                                    offset.height += value.translation.height
                                })
                } else {
                    VStack(spacing: 14) {
                        Image(
                            systemName: device.name.contains("iPad")
                                ? "ipad" : device.platform == .ios ? "iphone" : "smartphone"
                        ).font(.system(size: 60, weight: .thin))
                        Text("Preview \(device.name)").font(.headline)
                        Button("Load preview", action: refresh).simDeckProminentButton().disabled(hub.isBusy)
                    }.padding()
                }
            }.clipShape(RoundedRectangle(cornerRadius: 22))
            HStack(spacing: 14) {
                Button("Zoom out", systemImage: "minus") { zoom -= 0.25 }.disabled(zoom <= 0.5)
                Text(zoom, format: .percent).monospacedDigit()
                Button("Zoom in", systemImage: "plus") { zoom += 0.25 }.disabled(zoom >= 3)
                Divider().frame(height: 16)
                Button("Fit", systemImage: "viewfinder") { reset() }
                Button("Refresh preview", systemImage: "arrow.clockwise", action: refresh).disabled(hub.isBusy)
            }.labelStyle(.iconOnly).buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 10)
                .simDeckGlass(in: Capsule()).disabled(image == nil)
        }
        .onChange(of: hub.captureFiles[device.id], initial: true) {
            if let url = hub.captureFiles[device.id] {
                image = NSImage(contentsOf: url)
                reset()
            }
        }
    }

    private func reset() {
        zoom = 1
        offset = .zero
    }

    private func refresh() {
        hub.perform("Loading preview…") { device, controller in
            guard let source = controller as? any ScreenshotCapable else {
                throw CommandError.unsupported("Preview unavailable")
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".png")
            defer { try? FileManager.default.removeItem(at: url) }
            try await source.takeScreenshot(on: device, to: url)
            guard let result = NSImage(data: try Data(contentsOf: url)) else {
                throw CommandError.invalidOutput("Couldn’t load preview.")
            }
            image = result
            reset()
            return "Preview updated"
        }
    }
}
#endif

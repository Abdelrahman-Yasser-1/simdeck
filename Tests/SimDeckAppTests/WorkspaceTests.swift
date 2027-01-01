#if os(macOS)
import Foundation
import SimDeckCore
import Testing
@testable import SimDeck

@Suite struct WorkspaceTests {
    @Test func buildHistoryExcludesIncompleteRunsAndSortsNewestFirst() throws {
        let data = try PropertyListSerialization.data(
            fromPropertyList: [
                "logs": [
                    "a": ["timeStartedRecording": 10, "timeStoppedRecording": 24],
                    "b": ["timeStartedRecording": 30, "timeStoppedRecording": 38],
                    "c": ["timeStartedRecording": 45],
                ]
            ], format: .binary, options: 0)
        #expect(try BuildRun.read(data).map { $0.duration } == [8, 14])
    }

    @MainActor @Test func activeDeviceNeedsAnUnambiguousWindow() {
        let phone = Device(id: "A", name: "Phone", osVersion: "iOS 26", platform: .ios)
        let other = Device(id: "B", name: "Phone", osVersion: "iOS 26", platform: .ios)
        let android = Device(id: "emulator-5554", name: "Pixel", osVersion: "Android 15", platform: .android)
        let frame = CGRect(x: 0, y: 0, width: 300, height: 650)
        let window = PanelTarget(owner: "Simulator", title: "Phone", frame: frame, windowID: 2)
        #expect(PanelFrameSource.focusedDevice(in: [phone, other], front: window) == nil)
        #expect(PanelFrameSource.focusedDevice(in: [phone, android], front: window)?.id == "A")
        let emulator = PanelTarget(owner: "emulator", title: "Pixel:5554", frame: frame, windowID: 3)
        #expect(PanelFrameSource.focusedDevice(in: [phone, android], front: emulator)?.id == "emulator-5554")
    }

    @MainActor @Test func sampleSpeedNeverModifiesImportedTraffic() throws {
        let session = TrafficSession()
        session.sampleSpeed = .offline
        session.simulate()
        let entry = try #require(session.rows.first)
        #expect(entry.status == 0)
        session.load([entry])
        session.sampleSpeed = .full
        session.simulate(replaying: entry)
        #expect(session.rows.count == 1)
        #expect(session.rows.first?.status == 0)
    }

    @Test func gapAppliesBeforeReveal() {
        var layout = PanelLayout()
        let steps = PanelOrder.steps(
            anchor: 9, placement: .right,
            target: CGRect(x: 100, y: 100, width: 300, height: 600),
            size: CGSize(width: 340, height: 500),
            screen: CGRect(x: 0, y: 0, width: 1200, height: 900), layout: &layout, gap: 24)
        #expect(steps == [.move(CGPoint(x: 424, y: 200)), .order(9)])
    }

    @Test func importedTrafficKeepsTimingAndExcludesSecrets() throws {
        let json =
            #"{"log":{"entries":[{"time":500,"request":{"method":"GET","url":"https://user:secret@example.org/items?key=secret","headers":[{"name":"AUTHORIZATION","value":"secret"}]},"response":{"status":502,"headers":[{"name":"Set-Cookie","value":"secret"}],"content":{"size":128,"text":"private"}},"timings":{"dns":-1,"wait":450}}]}}"#
        let row = try #require(try TrafficEntry.read(Data(json.utf8)).first)
        #expect(row.url == "https://example.org/items")
        #expect(row.matches("ITEMS", filter: .failed, threshold: 1000))
        #expect(row.matches("", filter: .slow, threshold: 500))
        #expect(!row.matches("", filter: .slow, threshold: 501))
        #expect(!row.report(hideBody: false).contains("secret"))
        #expect(!row.report(hideBody: true).contains("private"))
        #expect(row.report(hideBody: false).contains("private"))
        #expect(row.timings == ["wait": 450])
    }

    @MainActor @Test func pauseAndClearAreLocalToDevice() {
        let store = TrafficStore()
        let first = store.session("a")
        first.simulate()
        first.paused = true
        first.simulate()
        #expect(store.session("a").rows.count == 1)
        #expect(store.session("b").rows.isEmpty)
        first.clear()
        #expect(first.rows.isEmpty)
    }
}
#endif

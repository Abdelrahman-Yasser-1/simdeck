import Foundation
import Testing
@testable import SimDeckCore

@Suite struct ToolLocatorTests {
    private func locator(existing: Set<String>, env: [String: String] = [:]) -> ToolLocator {
        ToolLocator(environment: env, homeDirectory: URL(fileURLWithPath: "/Users/me")) { existing.contains($0) }
    }

    @Test func findsAdbInAndroidHomeFirst() {
        let found = locator(
            existing: ["/sdk/platform-tools/adb", "/Users/me/Library/Android/sdk/platform-tools/adb"],
            env: ["ANDROID_HOME": "/sdk"]
        ).locateAdb()
        #expect(found?.path == "/sdk/platform-tools/adb")
    }

    @Test func fallsBackToTheAndroidStudioDefault() {
        let found = locator(existing: ["/Users/me/Library/Android/sdk/platform-tools/adb"]).locateAdb()
        #expect(found?.path == "/Users/me/Library/Android/sdk/platform-tools/adb")
    }

    @Test func overrideWinsAndExpandsTilde() {
        let tool = locator(existing: ["/Users/me/tools/adb", "/opt/homebrew/bin/adb"])
        #expect(tool.locateAdb(override: "~/tools/adb")?.path == "/Users/me/tools/adb")
    }

    @Test func missingOverrideFindsNothing() {
        let tool = locator(existing: ["/opt/homebrew/bin/adb"])
        #expect(tool.locateAdb(override: "/nope/adb") == nil)
    }

    @Test func blankOverrideIsIgnored() {
        let tool = locator(existing: ["/opt/homebrew/bin/adb"])
        #expect(tool.locateAdb(override: "  ")?.path == "/opt/homebrew/bin/adb")
    }

    @Test func findsXcrun() {
        #expect(locator(existing: ["/usr/bin/xcrun"]).locateXcrun()?.path == "/usr/bin/xcrun")
        #expect(locator(existing: []).locateXcrun() == nil)
    }

    @Test func skipsTheXcrunStubWhenXcodeIsMissing() {
        let tool = locator(existing: ["/usr/bin/xcrun"])
        #expect(tool.locateXcrunIfXcodeInstalled(developerDirectory: nil) == nil)
        #expect(tool.locateXcrunIfXcodeInstalled(developerDirectory: "/Library/Developer/CommandLineTools") == nil)
    }

    @Test func findsXcrunWhenXcodeHasSimctl() {
        let dev = "/Applications/Xcode.app/Contents/Developer"
        let tool = locator(existing: ["/usr/bin/xcrun", dev + "/usr/bin/simctl"])
        #expect(tool.locateXcrunIfXcodeInstalled(developerDirectory: dev)?.path == "/usr/bin/xcrun")
    }

    @Test func developerDirEnvironmentWins() {
        let tool = locator(existing: ["/usr/bin/xcrun", "/X/usr/bin/simctl"], env: ["DEVELOPER_DIR": "/X"])
        #expect(tool.locateXcrunIfXcodeInstalled(developerDirectory: nil)?.path == "/usr/bin/xcrun")
    }

    @Test func settingsOverrideSkipsTheXcodeCheck() {
        let tool = locator(existing: ["/opt/xcrun"])
        #expect(tool.locateXcrunIfXcodeInstalled(override: "/opt/xcrun", developerDirectory: nil)?.path == "/opt/xcrun")
    }
}

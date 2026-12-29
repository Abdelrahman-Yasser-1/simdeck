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
}

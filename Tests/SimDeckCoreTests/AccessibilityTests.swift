import Foundation
import Testing
@testable import SimDeckCore

@Suite struct AccessibilityTests {
    let iPhone = Device(id: "UDID-1", name: "iPhone 16", osVersion: "iOS 18.2", platform: .ios)
    let pixel34 = Device(id: "emulator-5554", name: "Pixel 7", osVersion: "Android 14", platform: .android, apiLevel: 34)
    let pixel33 = Device(id: "emulator-5556", name: "Pixel 6", osVersion: "Android 13", platform: .android, apiLevel: 33)
    let pixel30 = Device(id: "emulator-5558", name: "Pixel 4", osVersion: "Android 11", platform: .android, apiLevel: 30)
    let pixelUnknown = Device(id: "emulator-5560", name: "Booting", osVersion: "Android", platform: .android)

    func ios(_ runner: FakeCommandRunner) -> IOSSimulatorController {
        IOSSimulatorController(runner: runner, xcrun: .fakeXcrun)
    }

    func android(_ runner: FakeCommandRunner) -> AndroidEmulatorController {
        AndroidEmulatorController(runner: runner, adb: .fakeAdb)
    }

    func okRunner() -> FakeCommandRunner {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(stdout: ""))
        return runner
    }

    func androidSize(_ value: String, on device: Device) throws -> AccessibilityTextSize {
        try #require(AccessibilityTextSize.options(for: device).first { $0.value == value })
    }

    // MARK: Number formatting

    @Test func fontScalesUseADotAndOneDecimalAtLeast() {
        #expect(AccessibilitySupport.formatFontScale(0.85) == "0.85")
        #expect(AccessibilitySupport.formatFontScale(1.0) == "1.0")
        #expect(AccessibilitySupport.formatFontScale(1.15) == "1.15")
        #expect(AccessibilitySupport.formatFontScale(1.3) == "1.3")
        #expect(AccessibilitySupport.formatFontScale(2.0) == "2.0")
        #expect(AccessibilityTextSize.androidSizes(apiLevel: 34).map(\.value)
            == ["0.85", "1.0", "1.15", "1.3", "1.5", "1.8", "2.0"])
    }

    @Test func fontScaleIgnoresTheMacsRegion() {
        // A comma-decimal region must not change what goes to the emulator.
        let german = String(format: "%.2f", locale: Locale(identifier: "de_DE"), 1.15)
        #expect(german == "1,15")
        #expect(AccessibilitySupport.formatFontScale(1.15) == "1.15")
    }

    // MARK: Sizes and gating

    @Test func iosHasTwelveSizesWithLargeAsDefault() {
        #expect(AccessibilityTextSize.iosSizes.map(\.value) == [
            "extra-small", "small", "medium", "large", "extra-large", "extra-extra-large",
            "extra-extra-extra-large", "accessibility-medium", "accessibility-large",
            "accessibility-extra-large", "accessibility-extra-extra-large",
            "accessibility-extra-extra-extra-large",
        ])
        #expect(AccessibilityTextSize.defaultSize(for: .ios).value == "large")
        #expect(AccessibilityTextSize.largest(for: iPhone).value == "accessibility-extra-extra-extra-large")
    }

    @Test func twoHundredPercentNeedsAndroid14() {
        #expect(AccessibilityTextSize.largest(for: pixel34).value == "2.0")
        #expect(AccessibilityTextSize.largest(for: pixel33).value == "1.8")
        #expect(!AccessibilityTextSize.options(for: pixel33).contains { $0.value == "2.0" })
        #expect(AccessibilityTextSize.largest(for: pixelUnknown).value == "2.0")
        #expect(AccessibilityTextSize.defaultSize(for: .android).title == "100% (default)")
    }

    @Test func unsupportedReasonsAreHonest() {
        #expect(AccessibilitySetting.boldText.unavailableReason(on: iPhone)?.contains("no command for bold text") == true)
        #expect(AccessibilitySetting.increasedContrast.unavailableReason(on: iPhone) == nil)
        #expect(AccessibilitySetting.textSize.unavailableReason(on: iPhone) == nil)
        #expect(AccessibilitySetting.boldText.unavailableReason(on: pixel30) == "Bold text needs Android 12 or newer.")
        #expect(AccessibilitySetting.boldText.unavailableReason(on: pixel33) == nil)
        #expect(AccessibilitySetting.boldText.unavailableReason(on: pixelUnknown) == nil)
        let lollipopless = Device(id: "emulator-1", name: "Old", osVersion: "Android 4.4", platform: .android, apiLevel: 19)
        #expect(AccessibilitySetting.increasedContrast.unavailableReason(on: lollipopless)
            == "High contrast text needs Android 5 or newer.")
        #expect(AccessibilitySetting.increasedContrast.title(for: .ios) == "Increase contrast")
        #expect(AccessibilitySetting.increasedContrast.title(for: .android) == "High contrast text")
    }

    // MARK: iOS commands

    @Test func iosSetsTextSizeAndContrast() async throws {
        let runner = okRunner()
        let controller = ios(runner)
        let size = try #require(AccessibilityTextSize.iosSizes.first { $0.value == "accessibility-large" })
        try await controller.setTextSize(size, on: iPhone)
        try await controller.setIncreasedContrast(true, on: iPhone)
        try await controller.setIncreasedContrast(false, on: iPhone)
        #expect(runner.argumentLists == [
            ["simctl", "ui", "UDID-1", "content_size", "accessibility-large"],
            ["simctl", "ui", "UDID-1", "increase_contrast", "enabled"],
            ["simctl", "ui", "UDID-1", "increase_contrast", "disabled"],
        ])
    }

    @Test func iosBoldTextIsUnsupportedAndRunsNothing() async {
        let runner = okRunner()
        await #expect(throws: CommandError.self) {
            try await ios(runner).setBoldText(true, on: iPhone)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func iosResetGoesBackToLargeAndNoContrast() async throws {
        let runner = okRunner()
        try await ios(runner).resetAccessibility(on: iPhone)
        #expect(runner.argumentLists == [
            ["simctl", "ui", "UDID-1", "content_size", "large"],
            ["simctl", "ui", "UDID-1", "increase_contrast", "disabled"],
        ])
    }

    @Test func iosRejectsAnAndroidSize() async throws {
        let runner = okRunner()
        let size = try androidSize("1.15", on: pixel34)
        await #expect(throws: CommandError.invalidInput("That text size is for Android, not iOS.")) {
            try await ios(runner).setTextSize(size, on: iPhone)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func iosReadsCurrentSettings() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "ui", "UDID-1", "content_size"], CommandResult(stdout: "extra-large\n"))
        runner.stub(["simctl", "ui", "UDID-1", "increase_contrast"], CommandResult(stdout: "enabled\n"))
        let state = try await ios(runner).currentAccessibility(on: iPhone)
        #expect(state.textSize?.value == "extra-large")
        #expect(state.increasedContrast == true)
        #expect(state.boldText == nil)
    }

    @Test func iosReadToleratesOlderXcode() async throws {
        let runner = FakeCommandRunner()
        runner.stub(["simctl", "ui", "UDID-1", "content_size"], CommandResult(stdout: "unsupported\n"))
        runner.stub(["simctl", "ui", "UDID-1", "increase_contrast"],
                    CommandResult(exitCode: 1, stdout: "", stderr: "Unrecognized subcommand"))
        let state = try await ios(runner).currentAccessibility(on: iPhone)
        #expect(state == AccessibilityState())
    }

    @Test func iosFailureShowsSimctlMessage() async throws {
        let runner = FakeCommandRunner()
        runner.stub(where: { _ in true }, CommandResult(exitCode: 2, stdout: "", stderr: "Invalid device: UDID-1"))
        do {
            try await ios(runner).setIncreasedContrast(true, on: iPhone)
            Issue.record("Expected an error")
        } catch {
            #expect(error.localizedDescription == "Invalid device: UDID-1")
        }
    }

    // MARK: Android commands

    @Test func androidSetsEachSetting() async throws {
        let runner = okRunner()
        let controller = android(runner)
        try await controller.setTextSize(try androidSize("1.15", on: pixel34), on: pixel34)
        try await controller.setTextSize(try androidSize("2.0", on: pixel34), on: pixel34)
        try await controller.setBoldText(true, on: pixel34)
        try await controller.setBoldText(false, on: pixel34)
        try await controller.setIncreasedContrast(true, on: pixel34)
        try await controller.setIncreasedContrast(false, on: pixel34)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "settings put system font_scale 1.15"],
            ["-s", "emulator-5554", "shell", "settings put system font_scale 2.0"],
            ["-s", "emulator-5554", "shell", "settings put secure font_weight_adjustment 300"],
            ["-s", "emulator-5554", "shell", "settings put secure font_weight_adjustment 0"],
            ["-s", "emulator-5554", "shell", "settings put secure high_text_contrast_enabled 1"],
            ["-s", "emulator-5554", "shell", "settings put secure high_text_contrast_enabled 0"],
        ])
    }

    @Test func androidRefusesTwoHundredPercentBeforeAndroid14() async throws {
        let runner = okRunner()
        let twoX = try androidSize("2.0", on: pixel34)
        await #expect(throws: CommandError.unsupported("Text at 200% needs Android 14 or newer.")) {
            try await android(runner).setTextSize(twoX, on: pixel33)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidRefusesAMadeUpScale() async {
        let runner = okRunner()
        let odd = AccessibilityTextSize(platform: .android, value: "1.0; reboot", title: "Odd", fontScale: 1.0)
        await #expect(throws: CommandError.self) {
            try await android(runner).setTextSize(odd, on: pixel34)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidBoldTextNeedsAndroid12() async {
        let runner = okRunner()
        await #expect(throws: CommandError.unsupported("Bold text needs Android 12 or newer.")) {
            try await android(runner).setBoldText(true, on: pixel30)
        }
        #expect(runner.argumentLists.isEmpty)
    }

    @Test func androidResetSkipsBoldOnOldVersions() async throws {
        let runner = okRunner()
        try await android(runner).resetAccessibility(on: pixel30)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5558", "shell", "settings put system font_scale 1.0"],
            ["-s", "emulator-5558", "shell", "settings put secure high_text_contrast_enabled 0"],
        ])
    }

    @Test func androidResetOnNewVersions() async throws {
        let runner = okRunner()
        try await android(runner).resetAccessibility(on: pixel34)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "settings put system font_scale 1.0"],
            ["-s", "emulator-5554", "shell", "settings put secure font_weight_adjustment 0"],
            ["-s", "emulator-5554", "shell", "settings put secure high_text_contrast_enabled 0"],
        ])
    }

    @Test func androidReadsCurrentSettings() async throws {
        let read = ["-s", "emulator-5554", "shell",
                    "settings get system font_scale; settings get secure font_weight_adjustment; settings get secure high_text_contrast_enabled"]
        let runner = FakeCommandRunner()
        runner.stub(read, CommandResult(stdout: "1.3\n300\n1\n"))
        let state = try await android(runner).currentAccessibility(on: pixel34)
        #expect(state.textSize?.value == "1.3")
        #expect(state.boldText == true)
        #expect(state.increasedContrast == true)

        runner.stub(read, CommandResult(stdout: "null\nnull\nnull\n"))
        let fresh = try await android(runner).currentAccessibility(on: pixel34)
        #expect(fresh == AccessibilityState(
            textSize: AccessibilityTextSize.defaultSize(for: .android), boldText: false, increasedContrast: false))
    }

    @Test func androidParsesOddValues() {
        #expect(AccessibilityTextSize.parseAndroid("1.149999976158142")?.value == "1.15")
        #expect(AccessibilityTextSize.parseAndroid("1.1") == nil)
        #expect(AccessibilityTextSize.parseAndroid("garbage") == nil)
        #expect(AccessibilityState.parseAndroid("1.0\r\n0\r\n0\r\n").boldText == false)
        #expect(AccessibilityState.parseAndroid("1.0").boldText == nil)
    }

    // MARK: Presets

    @Test func largestTextPreset() async throws {
        let runner = okRunner()
        let message = try await android(runner).applyAccessibilityPreset(.largestText, on: pixel33)
        #expect(message == "Text size is now 180%.")
        #expect(runner.argumentLists == [["-s", "emulator-5556", "shell", "settings put system font_scale 1.8"]])

        let iosRunner = okRunner()
        _ = try await ios(iosRunner).applyAccessibilityPreset(.largestText, on: iPhone)
        #expect(iosRunner.argumentLists == [
            ["simctl", "ui", "UDID-1", "content_size", "accessibility-extra-extra-extra-large"],
        ])
    }

    @Test func boldAndContrastPresetOnAndroid() async throws {
        let runner = okRunner()
        let message = try await android(runner).applyAccessibilityPreset(.boldAndContrast, on: pixel34)
        #expect(message == "Bold text and high contrast text are on.")
        #expect(runner.argumentLists == [
            ["-s", "emulator-5554", "shell", "settings put secure font_weight_adjustment 300"],
            ["-s", "emulator-5554", "shell", "settings put secure high_text_contrast_enabled 1"],
        ])
    }

    @Test func boldAndContrastPresetOnIOSSaysBoldIsMissing() async throws {
        let runner = okRunner()
        let message = try await ios(runner).applyAccessibilityPreset(.boldAndContrast, on: iPhone)
        #expect(message == "Increase contrast is on. Bold text can't be switched by command on this device.")
        #expect(runner.argumentLists == [["simctl", "ui", "UDID-1", "increase_contrast", "enabled"]])
    }

    @Test func boldAndContrastPresetOnOldAndroidOnlyDoesContrast() async throws {
        let runner = okRunner()
        _ = try await android(runner).applyAccessibilityPreset(.boldAndContrast, on: pixel30)
        #expect(runner.argumentLists == [
            ["-s", "emulator-5558", "shell", "settings put secure high_text_contrast_enabled 1"],
        ])
    }

    @Test func resetPreset() async throws {
        let runner = okRunner()
        let message = try await ios(runner).applyAccessibilityPreset(.reset, on: iPhone)
        #expect(message == "Text size and contrast are back to normal.")
        #expect(runner.argumentLists.count == 2)

        let androidRunner = okRunner()
        let androidMessage = try await android(androidRunner).applyAccessibilityPreset(.reset, on: pixel34)
        #expect(androidMessage == "Text size, bold text and contrast are back to normal.")
        #expect(androidRunner.argumentLists.count == 3)
    }
}

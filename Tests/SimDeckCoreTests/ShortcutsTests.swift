import Foundation
import Testing
@testable import SimDeckCore

@Suite struct ShortcutsTests {
    // MARK: Keys

    @Test func letterAndDigitKeyCodesMatchCarbon() {
        // kVK_ANSI_* from Carbon's Events.h.
        let expected: [String: UInt32] = [
            "A": 0x00, "B": 0x0B, "C": 0x08, "D": 0x02, "E": 0x0E, "F": 0x03, "G": 0x05, "H": 0x04,
            "I": 0x22, "J": 0x26, "K": 0x28, "L": 0x25, "M": 0x2E, "N": 0x2D, "O": 0x1F, "P": 0x23,
            "Q": 0x0C, "R": 0x0F, "S": 0x01, "T": 0x11, "U": 0x20, "V": 0x09, "W": 0x0D, "X": 0x07,
            "Y": 0x10, "Z": 0x06,
            "0": 0x1D, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15, "5": 0x17, "6": 0x16, "7": 0x1A,
            "8": 0x1C, "9": 0x19,
        ]
        for (character, code) in expected {
            #expect(ShortcutsKey(character)?.keyCode == code, "\(character)")
        }
        #expect(ShortcutsKey.all.count == 36)
        #expect(Set(ShortcutsKey.all.map(\.keyCode)).count == 36)
        #expect(ShortcutsKey.all.first?.character == "A")
        #expect(ShortcutsKey.all.last?.character == "9")
    }

    @Test func keysAcceptLowercaseAndRejectEverythingElse() {
        #expect(ShortcutsKey("s")?.character == "S")
        #expect(ShortcutsKey("") == nil)
        #expect(ShortcutsKey("SS") == nil)
        #expect(ShortcutsKey("-") == nil)
        #expect(ShortcutsKey(" ") == nil)
        #expect(ShortcutsKey("é") == nil)
    }

    // MARK: Modifiers

    @Test func modifiersMapToCarbonMasks() {
        #expect(ShortcutsModifiers.command.carbonMask == 256)
        #expect(ShortcutsModifiers.shift.carbonMask == 512)
        #expect(ShortcutsModifiers.option.carbonMask == 2048)
        #expect(ShortcutsModifiers.control.carbonMask == 4096)
        #expect(ShortcutsModifiers.standard.carbonMask == 256 | 2048 | 4096)
        #expect(ShortcutsModifiers([]).carbonMask == 0)
    }

    @Test func modifierSymbolsFollowMenuOrder() {
        #expect(ShortcutsModifiers.standard.symbols == "⌃⌥⌘")
        #expect(ShortcutsModifiers([.command, .shift, .control, .option]).symbols == "⌃⌥⇧⌘")
        #expect(ShortcutsModifiers([.shift, .command]).symbols == "⇧⌘")
    }

    @Test func everyPresetHasAtLeastTwoKeysAndIsUnique() {
        #expect(ShortcutsModifiers.presets.first == .standard)
        #expect(Set(ShortcutsModifiers.presets).count == ShortcutsModifiers.presets.count)
        for preset in ShortcutsModifiers.presets {
            #expect(preset.symbols.count >= 2, "\(preset.symbols)")
        }
    }

    // MARK: Bindings

    @Test func defaultsAreControlOptionCommandSRL() {
        let config = ShortcutsConfiguration.standard
        #expect(config.bindings.map(\.displayString) == ["⌃⌥⌘S", "⌃⌥⌘R", "⌃⌥⌘L"])
        #expect(config.bindings.map(\.action) == ShortcutsAction.allCases)
        let allOn = config.bindings.allSatisfy { $0.isEnabled }
        #expect(allOn)
        let screenshot = config.binding(for: .screenshot)
        #expect(screenshot.carbonKeyCode == 0x01)
        #expect(screenshot.carbonModifiers == 6400)
    }

    @Test func hotKeyIDsAreNonZeroAndRoundTrip() {
        #expect(Set(ShortcutsAction.allCases.map(\.hotKeyID)).count == 3)
        for action in ShortcutsAction.allCases {
            #expect(action.hotKeyID != 0)
            #expect(ShortcutsAction(hotKeyID: action.hotKeyID) == action)
        }
        #expect(ShortcutsAction(hotKeyID: 0) == nil)
        #expect(ShortcutsAction(hotKeyID: 99) == nil)
    }

    @Test func updateReplacesOnlyThatAction() {
        var config = ShortcutsConfiguration.standard
        config.update(ShortcutsBinding(action: .recordToggle, key: ShortcutsKey("7")!, modifiers: [.shift, .command], isEnabled: false))
        #expect(config.binding(for: .recordToggle).displayString == "⇧⌘7")
        #expect(config.binding(for: .recordToggle).isEnabled == false)
        #expect(config.binding(for: .screenshot) == .standard(for: .screenshot))
        #expect(config.binding(for: .lastDeepLink) == .standard(for: .lastDeepLink))
    }

    @Test func initFillsMissingActionsAndFixesOddModifiers() {
        let odd = ShortcutsBinding(action: .lastDeepLink, key: ShortcutsKey("K")!, modifiers: [.command])
        let config = ShortcutsConfiguration(bindings: [odd])
        #expect(config.bindings.count == 3)
        #expect(config.binding(for: .lastDeepLink).displayString == "⌃⌥⌘K")
        #expect(config.binding(for: .screenshot) == .standard(for: .screenshot))
    }

    // MARK: Conflicts

    @Test func noConflictsByDefault() {
        #expect(ShortcutsConfiguration.standard.conflicts().isEmpty)
        #expect(ShortcutsConfiguration.standard.bindingsToRegister().count == 3)
    }

    @Test func laterShortcutWithSameKeysIsTheConflict() {
        var config = ShortcutsConfiguration.standard
        config.update(ShortcutsBinding(action: .lastDeepLink, key: ShortcutsKey("S")!))
        #expect(config.conflicts() == [.lastDeepLink: .screenshot])
        #expect(config.bindingsToRegister().map(\.action) == [.screenshot, .recordToggle])
    }

    @Test func sameKeyWithOtherModifiersIsNoConflict() {
        var config = ShortcutsConfiguration.standard
        config.update(ShortcutsBinding(action: .lastDeepLink, key: ShortcutsKey("S")!, modifiers: [.option, .command]))
        #expect(config.conflicts().isEmpty)
    }

    @Test func turnedOffShortcutsNeverConflict() {
        var config = ShortcutsConfiguration.standard
        config.update(ShortcutsBinding(action: .screenshot, key: ShortcutsKey("R")!, isEnabled: false))
        #expect(config.conflicts().isEmpty)
        #expect(config.bindingsToRegister().map(\.action) == [.recordToggle, .lastDeepLink])
    }

    @Test func allThreeOnTheSameKeysPointAtTheFirst() {
        let key = ShortcutsKey("1")!
        let config = ShortcutsConfiguration(bindings: ShortcutsAction.allCases.map { ShortcutsBinding(action: $0, key: key) })
        #expect(config.conflicts() == [.recordToggle: .screenshot, .lastDeepLink: .screenshot])
        #expect(config.bindingsToRegister().map(\.action) == [.screenshot])
    }

    // MARK: Storage

    @Test func roundTripsThroughJSON() throws {
        var config = ShortcutsConfiguration.standard
        config.update(ShortcutsBinding(action: .screenshot, key: ShortcutsKey("4")!, modifiers: [.control, .shift, .command], isEnabled: false))
        let data = try config.encoded()
        #expect(ShortcutsConfiguration.decode(data) == config)
    }

    @Test func storedJSONIsReadable() throws {
        let data = try ShortcutsConfiguration.standard.encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains(#""action":"screenshot""#))
        #expect(text.contains(#""key":"S""#))
        #expect(text.contains(#""modifiers":11"#))
    }

    @Test func missingOrBrokenDataGivesDefaults() {
        #expect(ShortcutsConfiguration.decode(nil) == .standard)
        #expect(ShortcutsConfiguration.decode(Data()) == .standard)
        #expect(ShortcutsConfiguration.decode(Data("not json".utf8)) == .standard)
        #expect(ShortcutsConfiguration.decode(Data(#"{"bindings":"nope"}"#.utf8)) == .standard)
    }

    @Test func badEntryIsSkippedAndTheRestKept() {
        let json = #"""
        {"bindings":[
          {"action":"screenshot","key":"%","modifiers":11,"isEnabled":true},
          {"action":"recordToggle","key":"9","modifiers":10,"isEnabled":false},
          {"action":"teleport","key":"T","modifiers":11,"isEnabled":true}
        ]}
        """#
        let config = ShortcutsConfiguration.decode(Data(json.utf8))
        #expect(config.binding(for: .screenshot) == .standard(for: .screenshot))
        #expect(config.binding(for: .recordToggle) == ShortcutsBinding(action: .recordToggle, key: ShortcutsKey("9")!, modifiers: [.option, .command], isEnabled: false))
        #expect(config.binding(for: .lastDeepLink) == .standard(for: .lastDeepLink))
    }

    @Test func duplicateActionsKeepTheFirst() {
        let json = #"""
        {"bindings":[
          {"action":"screenshot","key":"A","modifiers":11,"isEnabled":true},
          {"action":"screenshot","key":"B","modifiers":11,"isEnabled":true}
        ]}
        """#
        let config = ShortcutsConfiguration.decode(Data(json.utf8))
        #expect(config.bindings.count == 3)
        #expect(config.binding(for: .screenshot).key.character == "A")
    }

    // MARK: Status

    @Test func registrationStatusFromCarbonResult() {
        #expect(ShortcutsStatus.fromRegistration(0) == .registered)
        #expect(ShortcutsStatus.fromRegistration(-9878) == .taken)
        #expect(ShortcutsStatus.fromRegistration(-50) == .failed(-50))
    }

    @Test func statusMessagesInPlainWords() {
        #expect(ShortcutsStatus.registered.message(keys: "⌃⌥⌘S") == "Ready: press ⌃⌥⌘S in any app")
        #expect(ShortcutsStatus.taken.message(keys: "⌃⌥⌘S") == "Another app already uses ⌃⌥⌘S. Pick another key.")
        #expect(ShortcutsStatus.sameAs(.screenshot).message(keys: "⌃⌥⌘S") == "Same keys as Screenshot. Pick another key.")
        #expect(ShortcutsStatus.failed(-50).message(keys: "⌃⌥⌘S").contains("error -50"))
        #expect(ShortcutsStatus.off.message(keys: "⌃⌥⌘S") == "Off")
        #expect(!ShortcutsStatus.registered.isProblem)
        #expect(!ShortcutsStatus.off.isProblem)
        #expect(ShortcutsStatus.taken.isProblem)
        #expect(ShortcutsStatus.sameAs(.recordToggle).isProblem)
    }

    // MARK: Carbon numbers

    @Test func fourCharCodeMatchesOSTypeLayout() {
        #expect(ShortcutsCarbon.fourCharCode("SDck") == 0x5344_636B)
        #expect(ShortcutsCarbon.fourCharCode("abcd") == 0x6162_6364)
        #expect(ShortcutsCarbon.fourCharCode("abc") == nil)
        #expect(ShortcutsCarbon.fourCharCode("abcde") == nil)
        #expect(ShortcutsCarbon.fourCharCode("abç1") == nil)
        #expect(ShortcutsCarbon.fourCharCode(ShortcutsCarbon.signature) != nil)
        #expect(ShortcutsCarbon.exclusiveOption == 2)
    }

    // MARK: Last link

    @Test func lastLinkNeedsSomethingSent() {
        #expect(throws: CommandError.invalidInput("No link sent yet. Open one in the Deep links card first.")) {
            try ShortcutsLastLink.validated(nil)
        }
        #expect(throws: CommandError.invalidInput("No link sent yet. Open one in the Deep links card first.")) {
            try ShortcutsLastLink.validated("   ")
        }
    }

    @Test func lastLinkIsCheckedLikeATypedOne() throws {
        #expect(try ShortcutsLastLink.validated(" myapp://home?x=1 ") == "myapp://home?x=1")
        #expect(throws: CommandError.self) { try ShortcutsLastLink.validated("no-scheme") }
    }
}

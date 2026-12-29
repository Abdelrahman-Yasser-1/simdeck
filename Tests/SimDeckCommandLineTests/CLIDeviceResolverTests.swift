import Foundation
import Testing
import SimDeckCore
@testable import SimDeckCommandLine

@Suite struct CLIDeviceResolverTests {
    let iPhone = CLIFixture.iPhone
    let pixel = CLIFixture.pixel

    func message(_ query: String?, _ scan: DeviceScan, notes: [String] = []) -> String? {
        do {
            _ = try CLIDeviceResolver.resolve(query, in: scan, notes: notes)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    @Test func usesTheOnlyBootedDevice() throws {
        #expect(try CLIDeviceResolver.resolve(nil, in: DeviceScan(devices: [pixel])) == pixel)
        #expect(try CLIDeviceResolver.resolve("  ", in: DeviceScan(devices: [pixel])) == pixel)
    }

    @Test func severalDevicesNeedAChoice() throws {
        let text = try #require(message(nil, DeviceScan(devices: [iPhone, pixel])))
        #expect(text.contains("2 devices are booted"))
        #expect(text.contains("iPhone 16 (iOS 18.2)  AAAA-1111"))
        #expect(text.contains("Pixel 7 (Android 14)  emulator-5554"))
    }

    @Test func matchesIDsAndNamesWhateverTheCase() throws {
        let scan = DeviceScan(devices: [iPhone, pixel])
        #expect(try CLIDeviceResolver.resolve("aaaa-1111", in: scan) == iPhone)
        #expect(try CLIDeviceResolver.resolve("EMULATOR-5554", in: scan) == pixel)
        #expect(try CLIDeviceResolver.resolve("iphone 16", in: scan) == iPhone)
        #expect(try CLIDeviceResolver.resolve("PIXEL 7", in: scan) == pixel)
    }

    @Test func doesntGuessFromPartOfAName() throws {
        let text = try #require(message("iPhone", DeviceScan(devices: [iPhone, pixel])))
        #expect(text.hasPrefix("No booted device matches \"iPhone\". Booted devices:"))
        #expect(text.contains("AAAA-1111"))
    }

    @Test func ambiguousNameListsTheMatches() throws {
        let twin = Device(id: "CCCC-3333", name: "iPhone 16", osVersion: "iOS 17.5", platform: .ios)
        let text = try #require(message("iPhone 16", DeviceScan(devices: [iPhone, twin, pixel])))
        #expect(text.contains("matches 2 booted devices"))
        #expect(text.contains("AAAA-1111"))
        #expect(text.contains("CCCC-3333"))
        #expect(!text.contains("emulator-5554"))
        // The UDID still picks one.
        #expect(try CLIDeviceResolver.resolve("CCCC-3333", in: DeviceScan(devices: [iPhone, twin])) == twin)
    }

    @Test func noDevicesExplainsWhy() throws {
        let scan = DeviceScan(devices: [], problems: [.android: "adb server didn't start"])
        let text = try #require(message(nil, scan, notes: ["xcrun wasn't found."]))
        #expect(text.contains("No booted iOS simulator or Android emulator was found."))
        #expect(text.contains("Android: adb server didn't start"))
        #expect(text.contains("xcrun wasn't found."))
        let named = try #require(message("Pixel 7", scan))
        #expect(named.hasPrefix("No booted device matches \"Pixel 7\"."))
    }
}

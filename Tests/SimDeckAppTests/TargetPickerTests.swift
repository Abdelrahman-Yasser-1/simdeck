#if os(macOS)
import Testing
import Foundation
import SimDeckCore
@testable import SimDeck

@Suite struct TargetPickerTests {
    @Test func packagedLabelReaderIsDex() throws {
        let file = try #require(TargetCatalog.labelReader)
        let data = try Data(contentsOf: file)
        #expect(data.starts(with: Data("dex\n".utf8)))
    }

    @Test func updatingASavedTargetReplacesOnlyThatIdentifier() {
        var catalog = TargetCatalog(saved: Data())
        catalog.save(AppChoice(id: "com.one", name: "First"))
        catalog.save(AppChoice(id: "com.two", name: "Second"))
        catalog.save(AppChoice(id: "com.one", name: "Updated"))
        let restored = TargetCatalog(saved: catalog.encoded)
        #expect(restored.saved.map(\.name) == ["Updated", "Second"])
        catalog.remove("com.one")
        #expect(catalog.saved.map(\.id) == ["com.two"])
    }
}
#endif

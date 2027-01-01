#if os(macOS)
import Foundation
import SimDeckCore
import Testing
@testable import SimDeck

@Suite struct DevicePanelUITests {
    @Test func featureGroupsUseTheNewNamesAndOrder() {
        #expect(FeatureGroup.allCases.map(\.rawValue) == [
            "Captures",
            "Design comparison",
            "App actions",
            "Accessibility",
            "Networking",
            "Device and hardware tools",
        ])
        #expect(FeatureGroup.allCases.map(\.systemImage) == [
            "camera",
            "square.on.square.dashed",
            "app.badge",
            "accessibility",
            "antenna.radiowaves.left.and.right",
            "wrench.and.screwdriver",
        ])
        #expect(Set(FeatureGroup.allCases.map(\.id)).count == FeatureGroup.allCases.count)
        #expect(Set(FeatureGroup.allCases.map(\.systemImage)).count == FeatureGroup.allCases.count)
    }

    @Test func legacySavedFeatureGroupsStillOpenTheRightTab() {
        #expect(FeatureGroup(rawValue: "Capture") == .captures)
        #expect(FeatureGroup(rawValue: "Design") == .design)
        #expect(FeatureGroup(rawValue: "App") == .app)
        #expect(FeatureGroup(rawValue: "Network") == .networking)
        #expect(FeatureGroup(rawValue: "Device") == .device)
        #expect(FeatureGroup(rawValue: "Hardware") == .device)
        #expect(FeatureGroup(rawValue: "Not a feature group") == nil)

        for group in FeatureGroup.allCases {
            #expect(FeatureGroup(rawValue: group.rawValue) == group)
        }
    }

    @Test func targetAppSummaryShowsTheIdentifierForThePickedDevice() {
        let ios = TargetAppSummary.resolve(
            platform: .ios,
            iosBundleID: "  com.example.ios \n",
            androidPackage: "com.example.android")
        #expect(ios.label == "iOS bundle ID")
        #expect(ios.identifier == "com.example.ios")
        #expect(ios.isSet)
        #expect(ios.displayValue == "com.example.ios")
        #expect(ios.relevantPlatform == .ios)

        let android = TargetAppSummary.resolve(
            platform: .android,
            iosBundleID: "com.example.ios",
            androidPackage: " com.example.android ")
        #expect(android.label == "Android package")
        #expect(android.identifier == "com.example.android")
        #expect(android.isSet)
        #expect(android.relevantPlatform == .android)
    }

    @Test func targetAppSummaryWithoutADevicePrefersTheSetValueAndHandlesEmptyValues() {
        let iosOnly = TargetAppSummary.resolve(
            platform: nil,
            iosBundleID: "com.example.ios",
            androidPackage: "com.example.android")
        #expect(iosOnly.label == "iOS bundle ID")
        #expect(iosOnly.identifier == "com.example.ios")

        let androidOnly = TargetAppSummary.resolve(
            platform: nil,
            iosBundleID: "   ",
            androidPackage: "com.example.android")
        #expect(androidOnly.label == "Android package")
        #expect(androidOnly.identifier == "com.example.android")

        let empty = TargetAppSummary.resolve(
            platform: nil,
            iosBundleID: " ",
            androidPackage: "\n")
        #expect(empty.label == "Target app")
        #expect(empty.identifier == nil)
        #expect(!empty.isSet)
        #expect(empty.displayValue == "Not set")

        let emptyForPlatform = TargetAppSummary.resolve(
            platform: .android,
            iosBundleID: "com.example.ios",
            androidPackage: "")
        #expect(emptyForPlatform.label == "Android package")
        #expect(emptyForPlatform.identifier == nil)
        #expect(emptyForPlatform.relevantPlatform == .android)
    }

    @Test func collapsedPanelFrameKeepsTheTopLeftAnchor() {
        let expanded = CGRect(x: 120, y: 240, width: 380, height: 760)
        let collapsed = DevicePanelMetrics.anchoringTopLeft(
            to: expanded,
            size: DevicePanelMetrics.collapsedContentSize)
        #expect(collapsed.minX == expanded.minX)
        #expect(collapsed.maxY == expanded.maxY)
        #expect(collapsed.size == DevicePanelMetrics.collapsedContentSize)

        let restored = DevicePanelMetrics.anchoringTopLeft(to: collapsed, size: expanded.size)
        #expect(restored.minX == expanded.minX)
        #expect(restored.maxY == expanded.maxY)
        #expect(restored.size == expanded.size)
    }

    @Test func expandedPanelRestoresAtLeastItsMinimumSize() {
        #expect(DevicePanelMetrics.restoredContentSize(CGSize(width: 100, height: 100))
                == DevicePanelMetrics.expandedMinimum)
        let larger = CGSize(width: 440, height: 820)
        #expect(DevicePanelMetrics.restoredContentSize(larger) == larger)
        #expect(DevicePanelMetrics.collapsedContentSize.width
                < DevicePanelMetrics.expandedMinimum.width)
        #expect(DevicePanelMetrics.collapsedContentSize.height
                < DevicePanelMetrics.expandedMinimum.height)
    }

    @Test @MainActor func renderedGroupSlugsAreStableAndUnique() {
        let slugs = FeatureGroup.allCases.map { ScreenshotRendering.slug(for: $0) }
        #expect(slugs == [
            "captures",
            "design-comparison",
            "app-actions",
            "accessibility",
            "networking",
            "device-and-hardware-tools",
        ])
        #expect(Set(slugs).count == FeatureGroup.allCases.count)
        #expect(slugs.allSatisfy { !$0.contains(" ") })
    }

    @Test func everyFeatureSectionIsReachableInExactlyOneGroup() {
        let grouped = FeatureGroup.allCases.flatMap(\.sections)
        #expect(grouped.count == 27)
        #expect(Set(grouped).count == grouped.count)
        #expect(Set(grouped) == Set(FeatureSectionID.allCases))
        #expect(FeatureGroup.allCases.allSatisfy { !$0.sections.isEmpty })
    }
}
#endif

import SwiftUI
import UIKit
import XCTest
@testable import BroWatch

@MainActor
final class ThemeTests: XCTestCase {
    func testBroThemeWatchUsesBroAppsMetricsAndTighterLayout() {
        let theme = BroTheme.watch
        XCTAssertEqual(theme.metrics.controlRadius, 15)
        XCTAssertEqual(theme.metrics.cardRadius, 24)
        XCTAssertEqual(theme.fontDesign, .rounded)
        XCTAssertNotNil(theme.accent)
        XCTAssertEqual(BroLayoutMetrics.outerCardPadding, 12)
        XCTAssertEqual(BroLayoutMetrics.headerHorizontalInset, 6)
        XCTAssertEqual(BroLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius), 12)
        XCTAssertEqual(BroLayoutMetrics.innerCornerRadius(for: 16), 10)
        XCTAssertEqual(BroDesignDefaults.defaultPreset, .ocean)
    }

    func testSyncedOceanAccentColorSetPassesWCAGAAInLightAndDarkModes() throws {
        let appBundle = Bundle(for: AppearanceStore.self)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        let accentAsset = try XCTUnwrap(
            UIColor(named: "AccentColor", in: appBundle, compatibleWith: nil),
            "Missing synced AccentColor asset"
        )
        assertRGBA(
            accentAsset.resolvedColor(with: lightTraits),
            expected: (0x0E, 0x74, 0x90, 1.0),
            label: "AccentColor asset light"
        )
        assertRGBA(
            accentAsset.resolvedColor(with: darkTraits),
            expected: (0x22, 0xD3, 0xEE, 1.0),
            label: "AccentColor asset dark"
        )

        // Retired legacy colorsets should no longer exist in Assets.xcassets
        for retiredName in ["OceanHero", "OceanHighlight", "Paper", "Card"] {
            XCTAssertNil(
                UIColor(named: retiredName, in: appBundle, compatibleWith: nil),
                "Retired colorset \(retiredName) should be removed"
            )
        }
    }

    func testOceanPaletteLiteralRGBAValuesInLightAndDarkModes() {
        let ocean = BroPreset.ocean.palette
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        let slots: [(label: String, color: UIColor, light: (CGFloat, CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat, CGFloat))] = [
            ("ocean.accent", ocean.accentUIColor, (0x0E, 0x74, 0x90, 1.0), (0x22, 0xD3, 0xEE, 1.0)),
            ("ocean.onAccent", ocean.onAccentUIColor, (0xFF, 0xFF, 0xFF, 1.0), (0x0B, 0x11, 0x20, 1.0)),
            ("ocean.heroSurface", ocean.heroSurfaceUIColor, (0x0E, 0x4F, 0x66, 1.0), (0x0B, 0x36, 0x47, 1.0)),
            ("ocean.heroHighlight", ocean.heroHighlightUIColor, (0x67, 0xE8, 0xF9, 1.0), (0x67, 0xE8, 0xF9, 1.0)),
            ("ocean.paper", ocean.paperUIColor, (0xF4, 0xF7, 0xFA, 1.0), (0x0B, 0x11, 0x20, 1.0)),
            ("ocean.card", ocean.cardUIColor, (0xFF, 0xFF, 0xFF, 1.0), (0x11, 0x1A, 0x2E, 1.0)),
        ]

        for slot in slots {
            assertRGBA(
                slot.color.resolvedColor(with: lightTraits),
                expected: slot.light,
                label: "\(slot.label) light"
            )
            assertRGBA(
                slot.color.resolvedColor(with: darkTraits),
                expected: slot.dark,
                label: "\(slot.label) dark"
            )
        }
    }

    func testLivePresetSwitchingUpdatesBroActivePaletteAndBroColor() {
        let originalPreset = BroActivePalette.shared.preset
        defer { BroActivePalette.shared.preset = originalPreset }

        let store = AppearanceStore(defaults: nil, syncsActivePalette: true)
        XCTAssertEqual(store.preset, .ocean)
        XCTAssertEqual(BroActivePalette.shared.preset, .ocean)

        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        assertRGBA(
            UIColor(BroColor.accent).resolvedColor(with: lightTraits),
            expected: (0x0E, 0x74, 0x90, 1.0),
            label: "BroColor.accent ocean light"
        )

        store.preset = .evergreen
        XCTAssertEqual(BroActivePalette.shared.preset, .evergreen)
        assertRGBA(
            UIColor(BroColor.accent).resolvedColor(with: lightTraits),
            expected: (0x12, 0x64, 0x51, 1.0),
            label: "BroColor.accent evergreen light"
        )

        store.preset = .indigo
        XCTAssertEqual(BroActivePalette.shared.preset, .indigo)
        assertRGBA(
            UIColor(BroColor.accent).resolvedColor(with: lightTraits),
            expected: (0x43, 0x38, 0xCA, 1.0),
            label: "BroColor.accent indigo light"
        )
    }

    func testAppVersionInfoFormatsVersionAndBuild() {
        XCTAssertEqual(
            AppVersionInfo.formattedFooter(infoDictionary: [
                "CFBundleShortVersionString": "0.1.0",
                "CFBundleVersion": "1",
            ]),
            "bro-watch v0.1.0 (1)"
        )
        XCTAssertEqual(
            AppVersionInfo.formattedFooter(infoDictionary: [
                "CFBundleShortVersionString": "1.2.3",
                "CFBundleVersion": NSNumber(value: 42),
            ]),
            "bro-watch v1.2.3 (42)"
        )
        XCTAssertEqual(
            AppVersionInfo.formattedFooter(infoDictionary: [
                "CFBundleShortVersionString": "2.0.0",
            ]),
            "bro-watch v2.0.0"
        )
        XCTAssertEqual(
            AppVersionInfo.formattedFooter(infoDictionary: nil),
            "bro-watch v0.1.0"
        )
    }

    private func assertRGBA(
        _ color: UIColor,
        expected: (CGFloat, CGFloat, CGFloat, CGFloat),
        label: String
    ) {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        XCTAssertTrue(color.getRed(&r, green: &g, blue: &b, alpha: &a), "Could not extract RGB for \(label)")
        XCTAssertEqual(r * 255, expected.0, accuracy: 1.0, "\(label) red mismatch")
        XCTAssertEqual(g * 255, expected.1, accuracy: 1.0, "\(label) green mismatch")
        XCTAssertEqual(b * 255, expected.2, accuracy: 1.0, "\(label) blue mismatch")
        XCTAssertEqual(a, expected.3, accuracy: 0.01, "\(label) alpha mismatch")
    }
}

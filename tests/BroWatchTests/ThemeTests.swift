import SwiftUI
import UIKit
import XCTest
@testable import BroWatch

@MainActor
final class ThemeTests: XCTestCase {
    func testRegistryThemeWatchUsesBroAppsMetrics() {
        let theme = RegistryTheme.watch
        XCTAssertEqual(theme.metrics.controlRadius, 15)
        XCTAssertEqual(theme.metrics.cardRadius, 24)
        XCTAssertEqual(theme.fontDesign, .rounded)
        XCTAssertNotNil(theme.accent)
        XCTAssertEqual(EditorialLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius), 12)
    }

    func testOceanTealColorSetsResolveInLightAndDarkModes() throws {
        let expected: [(name: String, light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat))] = [
            ("AccentColor", (0x08, 0x91, 0xB2), (0x22, 0xD3, 0xEE)),
            ("OceanHero", (0x0E, 0x4F, 0x66), (0x0B, 0x36, 0x47)),
            ("OceanHighlight", (0x67, 0xE8, 0xF9), (0x67, 0xE8, 0xF9)),
            ("Paper", (0xF4, 0xF7, 0xFA), (0x0B, 0x11, 0x20)),
            ("Card", (0xFF, 0xFF, 0xFF), (0x11, 0x1A, 0x2E)),
        ]

        let appBundle = Bundle(for: AppearanceStore.self)
        let lightTraits = UITraitCollection(userInterfaceStyle: .light)
        let darkTraits = UITraitCollection(userInterfaceStyle: .dark)

        for entry in expected {
            let color = try XCTUnwrap(
                UIColor(named: entry.name, in: appBundle, compatibleWith: nil),
                "Missing color asset \(entry.name)"
            )

            assertRGB(
                color.resolvedColor(with: lightTraits),
                expected: entry.light,
                label: "\(entry.name) light"
            )
            assertRGB(
                color.resolvedColor(with: darkTraits),
                expected: entry.dark,
                label: "\(entry.name) dark"
            )
        }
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

    private func assertRGB(
        _ color: UIColor,
        expected: (CGFloat, CGFloat, CGFloat),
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
        XCTAssertEqual(a, 1.0, accuracy: 0.01, "\(label) alpha mismatch")
    }
}

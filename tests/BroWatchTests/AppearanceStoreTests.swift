import SwiftUI
import XCTest
@testable import BroWatch

@MainActor
final class AppearanceStoreTests: XCTestCase {
    private func makeIsolatedDefaults() -> UserDefaults {
        let suiteName = "local.bro-watch.tests.appearance.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock {
            UserDefaults.standard.removePersistentDomain(forName: suiteName)
        }
        return defaults
    }

    func testDefaultsToSystemAndOceanWhenUnset() {
        let defaults = makeIsolatedDefaults()
        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.mode, .system)
        XCTAssertEqual(store.preset, .ocean)
        XCTAssertNil(store.mode.colorScheme)
    }

    func testPersistsAndRestoresSelectedModeAndPreset() {
        let defaults = makeIsolatedDefaults()
        let store = AppearanceStore(defaults: defaults)
        store.mode = .dark
        store.preset = .ember

        XCTAssertEqual(defaults.string(forKey: AppearanceStore.modeKey), "dark")
        XCTAssertEqual(defaults.string(forKey: AppearanceStore.presetKey), "ember")

        let restored = AppearanceStore(defaults: defaults)
        XCTAssertEqual(restored.mode, .dark)
        XCTAssertEqual(restored.mode.colorScheme, .dark)
        XCTAssertEqual(restored.preset, .ember)
    }

    func testInvalidStoredValuesFallBackToDefaults() {
        let defaults = makeIsolatedDefaults()
        defaults.set("sepia", forKey: AppearanceStore.modeKey)
        defaults.set("neon", forKey: AppearanceStore.presetKey)
        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.mode, .system)
        XCTAssertEqual(store.preset, .ocean)
    }

    func testTestStoreEnvironmentDisablesUserDefaultsPersistence() {
        let previousMode = UserDefaults.standard.string(forKey: AppearanceStore.modeKey)
        let previousPreset = UserDefaults.standard.string(forKey: AppearanceStore.presetKey)
        defer {
            if let previousMode {
                UserDefaults.standard.set(previousMode, forKey: AppearanceStore.modeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AppearanceStore.modeKey)
            }
            if let previousPreset {
                UserDefaults.standard.set(previousPreset, forKey: AppearanceStore.presetKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AppearanceStore.presetKey)
            }
        }

        UserDefaults.standard.removeObject(forKey: AppearanceStore.modeKey)
        UserDefaults.standard.removeObject(forKey: AppearanceStore.presetKey)
        let store = AppearanceStore(environment: ["BRO_WATCH_TEST_STORE": "temporary"])
        store.mode = .light
        store.preset = .rose

        XCTAssertTrue(store.isIsolated)
        XCTAssertEqual(store.mode, .light)
        XCTAssertEqual(store.preset, .rose)
        XCTAssertNil(UserDefaults.standard.string(forKey: AppearanceStore.modeKey))
        XCTAssertNil(UserDefaults.standard.string(forKey: AppearanceStore.presetKey))
    }

    func testSyncsActivePaletteWhenEnabled() {
        let originalPreset = BroActivePalette.shared.preset
        defer { BroActivePalette.shared.preset = originalPreset }

        let defaults = makeIsolatedDefaults()
        defaults.set("graphite", forKey: AppearanceStore.presetKey)

        let store = AppearanceStore(defaults: defaults, syncsActivePalette: true)
        XCTAssertEqual(BroActivePalette.shared.preset, .graphite)

        store.preset = .evergreen
        XCTAssertEqual(BroActivePalette.shared.preset, .evergreen)

        store.resetDefaults()
        XCTAssertEqual(store.mode, .system)
        XCTAssertEqual(store.preset, .ocean)
        XCTAssertEqual(BroActivePalette.shared.preset, .ocean)
        XCTAssertNil(defaults.string(forKey: AppearanceStore.modeKey))
        XCTAssertNil(defaults.string(forKey: AppearanceStore.presetKey))
    }

    func testModeAndPresetMetadataValues() {
        XCTAssertEqual(BroAppearanceMode.system.displayName, "System")
        XCTAssertEqual(BroAppearanceMode.light.displayName, "Light")
        XCTAssertEqual(BroAppearanceMode.dark.displayName, "Dark")
        XCTAssertEqual(BroAppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(BroAppearanceMode.dark.colorScheme, .dark)
        XCTAssertFalse(BroAppearanceMode.system.systemImage.isEmpty)
        XCTAssertFalse(BroAppearanceMode.light.systemImage.isEmpty)
        XCTAssertFalse(BroAppearanceMode.dark.systemImage.isEmpty)
        XCTAssertEqual(BroPreset.allCases.count, 6)
        XCTAssertEqual(BroPreset.ocean.displayName, "Ocean")
    }
}

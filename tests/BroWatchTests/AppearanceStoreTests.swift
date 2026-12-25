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

    func testDefaultsToSystemWhenUnset() {
        let defaults = makeIsolatedDefaults()
        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.mode, .system)
        XCTAssertNil(store.mode.colorScheme)
    }

    func testPersistsAndRestoresSelectedMode() {
        let defaults = makeIsolatedDefaults()
        let store = AppearanceStore(defaults: defaults)
        store.mode = .dark

        XCTAssertEqual(defaults.string(forKey: AppearanceStore.modeKey), "dark")

        let restored = AppearanceStore(defaults: defaults)
        XCTAssertEqual(restored.mode, .dark)
        XCTAssertEqual(restored.mode.colorScheme, .dark)
    }

    func testInvalidStoredValueFallsBackToSystem() {
        let defaults = makeIsolatedDefaults()
        defaults.set("sepia", forKey: AppearanceStore.modeKey)
        let store = AppearanceStore(defaults: defaults)
        XCTAssertEqual(store.mode, .system)
    }

    func testTestStoreEnvironmentDisablesUserDefaultsPersistence() {
        let previous = UserDefaults.standard.string(forKey: AppearanceStore.modeKey)
        defer {
            if let previous {
                UserDefaults.standard.set(previous, forKey: AppearanceStore.modeKey)
            } else {
                UserDefaults.standard.removeObject(forKey: AppearanceStore.modeKey)
            }
        }

        UserDefaults.standard.removeObject(forKey: AppearanceStore.modeKey)
        let store = AppearanceStore(environment: ["BRO_WATCH_TEST_STORE": "temporary"])
        store.mode = .light

        XCTAssertEqual(store.mode, .light)
        XCTAssertNil(UserDefaults.standard.string(forKey: AppearanceStore.modeKey))
    }

    func testModeMetadataValues() {
        XCTAssertEqual(AppearanceMode.system.displayName, "System")
        XCTAssertEqual(AppearanceMode.light.displayName, "Light")
        XCTAssertEqual(AppearanceMode.dark.displayName, "Dark")
        XCTAssertEqual(AppearanceMode.light.colorScheme, .light)
        XCTAssertEqual(AppearanceMode.dark.colorScheme, .dark)
        XCTAssertFalse(AppearanceMode.system.systemImage.isEmpty)
        XCTAssertFalse(AppearanceMode.light.systemImage.isEmpty)
        XCTAssertFalse(AppearanceMode.dark.systemImage.isEmpty)
    }
}

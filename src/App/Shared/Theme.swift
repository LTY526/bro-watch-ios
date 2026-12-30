import SwiftUI

extension BroTheme {
    @MainActor
    static var watch: BroTheme {
        BroTheme.from(palette: BroPreset.ocean.palette)
    }
}

import SwiftUI
import UnswapCore

/// What the menu bar item shows. `quiet` is for people who already run Stats or iStat Menus:
/// a plain icon until memory pressure leaves normal, then the usual colored shape and percentage.
enum MenuBarStyle: String, CaseIterable, Identifiable {
    case pressure
    case quiet

    static let storageKey = "unswap.menuBarStyle"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .pressure: "Always show memory pressure"
        case .quiet: "Only when memory is tight"
        }
    }
}

struct MenuBarStylePicker: View {
    @AppStorage(MenuBarStyle.storageKey) private var style = MenuBarStyle.pressure

    var body: some View {
        Picker("Menu bar", selection: $style) {
            ForEach(MenuBarStyle.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier(UnswapAccessibilityID.settingsMenuBarStyle)
    }
}

extension MemoryStats.Pressure {
    /// A different shape per level, so the state never depends on color alone.
    var symbolName: String {
        switch self {
        case .normal: "circle.fill"
        case .warning: "triangle.fill"
        case .critical: "diamond.fill"
        }
    }
}

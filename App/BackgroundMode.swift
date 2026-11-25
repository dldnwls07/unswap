import SwiftUI

/// Controls whether Unswap stays running in the menu bar when closing windows or pressing Cmd+Q.
enum BackgroundMode: String, CaseIterable, Identifiable, Sendable {
    case alwaysKeepRunning
    case closeWindowOnly
    case allowSystemQuit

    static let storageKey = "unswap.backgroundMode"

    static var current: BackgroundMode {
        let raw = UserDefaults.standard.string(forKey: storageKey)
        return raw.flatMap(BackgroundMode.init(rawValue:)) ?? .alwaysKeepRunning
    }

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .alwaysKeepRunning: "On"
        case .closeWindowOnly: "Window close only"
        case .allowSystemQuit: "Off"
        }
    }

    var summary: LocalizedStringKey {
        switch self {
        case .alwaysKeepRunning: "Keep running in the menu bar even on Cmd+Q and Cmd+W"
        case .closeWindowOnly: "Keep running when closing windows (Cmd+W), but quit on Cmd+Q"
        case .allowSystemQuit: "Allow quitting normally with Cmd+Q or when closing the last window"
        }
    }

    var statusSymbol: String {
        switch self {
        case .alwaysKeepRunning: "shield.fill"
        case .closeWindowOnly: "macwindow"
        case .allowSystemQuit: "power.circle"
        }
    }

    var keepsRunningOnQuitShortcut: Bool {
        self == .alwaysKeepRunning
    }

    var keepsRunningAfterClosingWindow: Bool {
        self != .allowSystemQuit
    }
}

/// Three-option selector matching the menu-bar utility card layout (active indicator dot + title + description).
struct BackgroundModePicker: View {
    @Binding var selection: BackgroundMode

    var body: some View {
        VStack(spacing: 2) {
            ForEach(BackgroundMode.allCases) { mode in
                modeRow(for: mode)
            }
        }
    }

    private func modeRow(for mode: BackgroundMode) -> some View {
        let isSelected = selection == mode
        return Button {
            selection = mode
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .fill(isSelected ? Color.primary : Color.clear)
                    .frame(width: 6, height: 6)
                    .padding(.top, 6)
                VStack(alignment: .leading, spacing: 3) {
                    Text(mode.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(mode.summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.primary.opacity(0.08) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Compact borderless icon trigger that opens a `BackgroundModePicker` popover.
struct BackgroundModePopoverButton: View {
    @Binding var selection: BackgroundMode
    let arrowEdge: Edge
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Label("Background mode", systemImage: selection.statusSymbol)
                .labelStyle(.iconOnly)
        }
        .buttonStyle(.borderless)
        .help("Background mode")
        .popover(isPresented: $isPresented, arrowEdge: arrowEdge) {
            BackgroundModePicker(selection: $selection)
                .frame(width: 290)
                .padding(8)
        }
    }
}

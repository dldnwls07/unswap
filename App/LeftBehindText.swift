import SwiftUI
import UnswapCore

// How the App words Core's `LeftBehind`; Core decides who left what.

extension GuardianProcess {
    /// Subtitle part: the app that left the process behind, or the one still running it.
    var launcherText: Text? {
        if let leftBehind { return Text("Left by \(leftBehind.launcher)") }
        return descriptor.parentName.map { Text(verbatim: $0) }
    }

    /// Row detail level that still shows `launcherText`: a narrow row drops a running launcher first,
    /// but keeps the one that left the process behind longer than the project name.
    var launcherDetail: Int { leftBehind == nil ? 3 : 1 }
}

extension LeftBehind {
    func context(workingFolder: String?) -> Text {
        let since = Date(timeIntervalSince1970: sinceWall / .seconds(1))
            .formatted(.relative(presentation: .numeric))
        if let workingFolder {
            return Text("Left behind by \(launcher), \(since) (working folder: \(workingFolder)).")
        }
        return Text("Left behind by \(launcher), \(since).")
    }
}

/// Memory page: which apps left development processes behind. Hidden when none did.
struct LeftoversSection: View {
    let shares: [LeftoverShare]

    var body: some View {
        if !shares.isEmpty {
            Section {
                ForEach(shares, id: \.launcher) { share in
                    HStack(spacing: 8) {
                        Text(verbatim: share.launcher).fontWeight(.medium)
                        Text("^[\(share.processCount) process](inflect: true)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Text(verbatim: guardianBytes(share.bytes)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("Left behind by apps")
            } footer: {
                Text("""
                The app window or session that started these processes has ended, but they still run. \
                Unswap only knows apps it saw running since it started.
                """)
            }
        }
    }
}

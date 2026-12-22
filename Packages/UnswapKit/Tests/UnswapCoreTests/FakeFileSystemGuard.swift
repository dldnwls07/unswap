import Foundation
import Synchronization
@testable import UnswapCore

final class FakeFileSystemGuard: FileSystemGuard, Sendable {
    struct State: Sendable {
        var existingPaths: Set<String> = []
        var protectedPaths: Set<String> = []
        var symlinkPaths: Set<String> = []
        var resolvedPaths: [String: String] = [:]
        var modifiedDates: [String: Date] = [:]
        var trashedPaths: [String] = []
        var removedPaths: [String] = []
        var trashFails = false
    }

    private let state: Mutex<State>

    init(
        existing: Set<String> = [],
        protected: Set<String> = [],
        symlinks: Set<String> = [],
        resolved: [String: String] = [:],
        modified: [String: Date] = [:]
    ) {
        self.state = Mutex(State(
            existingPaths: existing,
            protectedPaths: protected,
            symlinkPaths: symlinks,
            resolvedPaths: resolved,
            modifiedDates: modified
        ))
    }

    var trashedPaths: [String] { state.withLock { $0.trashedPaths } }
    var removedPaths: [String] { state.withLock { $0.removedPaths } }

    func failTrash() {
        state.withLock { $0.trashFails = true }
    }

    func setModified(_ path: String, _ date: Date) {
        state.withLock { $0.modifiedDates[path] = date }
    }

    func addSymlink(_ path: String) {
        state.withLock { _ = $0.symlinkPaths.insert(path) }
    }

    func exists(atPath path: String) -> Bool {
        state.withLock { $0.existingPaths.contains(path) }
    }

    func isProtectedFromDeletion(atPath path: String) -> Bool {
        state.withLock { $0.protectedPaths.contains(path) }
    }

    func hasSymlinkBelowHome(_ path: String, home: String) -> Bool {
        let containsSymlink = state.withLock { $0.symlinkPaths.contains(path) }
        guard path.hasPrefix(home + "/") else { return true }
        return containsSymlink
    }

    func resolveSymlinks(atPath path: String) -> String {
        state.withLock { $0.resolvedPaths[path] ?? path }
    }

    func regularFileModificationDate(atPath path: String) -> Date? {
        state.withLock { $0.modifiedDates[path] }
    }

    func trashItem(atPath path: String) throws {
        struct TrashFailed: Error {}
        if state.withLock({ $0.trashFails }) { throw TrashFailed() }
        state.withLock { $0.trashedPaths.append(path) }
    }

    func removeItem(atPath path: String) throws {
        state.withLock { $0.removedPaths.append(path) }
    }
}

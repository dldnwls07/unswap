import Darwin
import Foundation
import UnswapCore

public struct DarwinFileSystemGuard: FileSystemGuard, Sendable {
    public init() {}

    public func exists(atPath path: String) -> Bool {
        var fileStatus = stat()
        return lstat(path, &fileStatus) == 0
    }

    public func isProtectedFromDeletion(atPath path: String) -> Bool {
        var fileStatus = stat()
        if lstat(path, &fileStatus) == 0 {
            // SF_RESTRICTED (0x0008_0000) is omitted from Darwin's Swift overlay.
            let protectedFlags: UInt32 = 0x0008_0000 | UInt32(SF_IMMUTABLE) | UInt32(UF_IMMUTABLE)
            if fileStatus.st_flags & protectedFlags != 0 {
                return true
            }
        }

        let bufSize = listxattr(path, nil, 0, XATTR_NOFOLLOW)
        if bufSize > 0 {
            var buffer = [CChar](repeating: 0, count: bufSize)
            let read = listxattr(path, &buffer, bufSize, XATTR_NOFOLLOW)
            if read > 0 {
                let names = Data(bytes: &buffer, count: read)
                    .split(separator: 0)
                    .compactMap { String(data: $0, encoding: .utf8) }
                if names.contains("com.apple.rootless") {
                    return true
                }
            }
        }

        return false
    }

    public func hasSymlinkBelowHome(_ path: String, home: String) -> Bool {
        let normalizedHome = URL(fileURLWithPath: home).standardizedFileURL.path
        var current = URL(fileURLWithPath: path).standardizedFileURL.path
        guard current.lowercased().hasPrefix(normalizedHome.lowercased() + "/") else { return true }

        while current.count > normalizedHome.count {
            var info = stat()
            guard lstat(current, &info) == 0 else { return true }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                return true
            }
            let parent = (current as NSString).deletingLastPathComponent
            guard parent.count < current.count else { return true }
            current = parent
        }
        return false
    }

    public func resolveSymlinks(atPath path: String) -> String {
        var ancestor = URL(fileURLWithPath: path).standardizedFileURL
        var missingSuffix: [String] = []
        while ancestor.path != "/", !FileManager.default.fileExists(atPath: ancestor.path) {
            missingSuffix.append(ancestor.lastPathComponent)
            ancestor.deleteLastPathComponent()
        }
        let resolvedBase = ancestor.resolvingSymlinksInPath()
        return missingSuffix.reversed().reduce(resolvedBase) {
            $0.appendingPathComponent($1)
        }.standardizedFileURL.path
    }

    public func trashItem(atPath path: String) throws {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }

    public func removeItem(atPath path: String) throws {
        try FileManager.default.removeItem(atPath: path)
    }

    public static func liveGradleOwnerProbe(
        source: LibprocSource = LibprocSource()
    ) -> @Sendable () async -> OwnerPresence {
        {
            do {
                let snapshots = try await source.snapshot(argvFor: ["java"])
                return DevToolCacheCatalog.gradleOwnerState(from: snapshots)
            } catch {
                return .unknown(error.localizedDescription)
            }
        }
    }
}

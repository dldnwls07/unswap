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
        let homeParts = URL(fileURLWithPath: home).standardizedFileURL.pathComponents
        let pathParts = URL(fileURLWithPath: path).standardizedFileURL.pathComponents
        guard pathParts.count > homeParts.count else { return true }
        for (index, homePart) in homeParts.enumerated() {
            let lhs = pathParts[index].precomposedStringWithCanonicalMapping.lowercased()
            let rhs = homePart.precomposedStringWithCanonicalMapping.lowercased()
            guard lhs == rhs else { return true }
        }

        var currentParts = pathParts
        while currentParts.count > homeParts.count {
            let current = NSString.path(withComponents: currentParts)
            var info = stat()
            guard lstat(current, &info) == 0 else { return true }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                return true
            }
            currentParts.removeLast()
        }
        return false
    }

    public func resolveSymlinks(atPath path: String) -> String {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        var pending = standardized.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var resolved: [String] = []
        var depth = 0
        let maxDepth = 40

        while !pending.isEmpty {
            let component = pending.removeFirst()
            if component == "." { continue }
            if component == ".." {
                if !resolved.isEmpty { resolved.removeLast() }
                continue
            }
            let candidate = "/" + (resolved + [component]).joined(separator: "/")
            var info = stat()
            if lstat(candidate, &info) == 0,
               (info.st_mode & S_IFMT) == S_IFLNK,
               depth < maxDepth,
               let target = readLinkTarget(atPath: candidate) {
                depth += 1
                let targetParts = target.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
                if target.hasPrefix("/") {
                    resolved = []
                }
                pending = targetParts + pending
            } else {
                resolved.append(component)
            }
        }
        return "/" + resolved.joined(separator: "/")
    }

    private func readLinkTarget(atPath path: String) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = readlink(path, &buffer, buffer.count - 1)
        guard length > 0, length < buffer.count else { return nil }
        return String(bytes: buffer.prefix(length).map { UInt8(bitPattern: $0) }, encoding: .utf8)
    }

    public func regularFileModificationDate(atPath path: String) -> Date? {
        var fileStatus = stat()
        guard lstat(path, &fileStatus) == 0, (fileStatus.st_mode & S_IFMT) == S_IFREG else { return nil }
        let modified = fileStatus.st_mtimespec
        return Date(timeIntervalSince1970: Double(modified.tv_sec) + Double(modified.tv_nsec) / 1_000_000_000)
    }

    public func trashItem(atPath path: String) throws {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
    }

    public func removeItem(atPath path: String) throws {
        try FileManager.default.removeItem(atPath: path)
    }

    /// Reads argv only for the owner's candidate executables (`CacheOwner.executableNames`).
    public static func liveToolOwnerProbe(
        source: LibprocSource = LibprocSource()
    ) -> @Sendable (CacheOwner) async -> OwnerPresence {
        { owner in
            let names = owner.executableNames
            do {
                let snapshots = try await source.snapshot(argvFor: ArgvSelector { names.contains($0.lowercased()) })
                return owner.state(from: snapshots)
            } catch {
                return .unknown(error.localizedDescription)
            }
        }
    }

    public static func liveGradleOwnerProbe(
        source: LibprocSource = LibprocSource()
    ) -> @Sendable () async -> OwnerPresence {
        {
            do {
                let snapshots = try await source.snapshot(argvFor: ArgvSelector { $0.lowercased() == "java" })
                return DevToolCacheCatalog.gradleOwnerState(from: snapshots)
            } catch {
                return .unknown(error.localizedDescription)
            }
        }
    }
}

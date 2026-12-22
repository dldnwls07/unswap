import Darwin
import Foundation
import UnswapCore

/// Names what left a sweep root's abandoned partial downloads behind, so the user can fix the cause.
enum PartialDownloadSummary {
    /// Groups the files by `PartialDownloadRule.sourceFolder`, largest first, at most three. An npx run's
    /// folder is named by the package it ran (the `dependencies` of that run's own package.json), and runs
    /// of one package under different specs (`ruflo@latest`, `ruflo@3`) merge into one source.
    static func sources(paths: [String], sizes: [UInt64], rootPath: String) -> [PartialDownloadSource] {
        var byFolder: [String: (count: Int, bytes: UInt64)] = [:]
        for (path, bytes) in zip(paths, sizes) {
            guard let folder = PartialDownloadRule.sourceFolder(ofFile: path, inRoot: rootPath) else { continue }
            byFolder[folder, default: (0, 0)].count += 1
            byFolder[folder, default: (0, 0)].bytes &+= bytes
        }
        var byName: [String: (count: Int, bytes: UInt64)] = [:]
        for (folder, total) in byFolder {
            if Task.isCancelled { return [] }
            let name = npxPackageName(folder: folder, rootPath: rootPath) ?? folder
            byName[name, default: (0, 0)].count += total.count
            byName[name, default: (0, 0)].bytes &+= total.bytes
        }
        return byName.map { PartialDownloadSource(name: $0.key, fileCount: $0.value.count, sizeBytes: $0.value.bytes) }
            .sorted { ($0.sizeBytes, $1.name) > ($1.sizeBytes, $0.name) }
            .prefix(3).map { $0 }
    }

    /// Reads at most 64 KB from a regular, non-symlinked package.json; anything else keeps the folder name.
    private static func npxPackageName(folder: String, rootPath: String) -> String? {
        guard rootPath.hasSuffix("/.npm/_npx") else { return nil }
        let descriptor = open("\(rootPath)/\(folder)/package.json", O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_size <= 64 * 1024,
              let data = try? handle.read(upToCount: 64 * 1024),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let dependencies = json["dependencies"] as? [String: Any], !dependencies.isEmpty else { return nil }
        return dependencies.keys.sorted().joined(separator: ", ")
    }
}

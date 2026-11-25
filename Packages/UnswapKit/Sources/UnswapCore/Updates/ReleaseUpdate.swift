import Foundation

public struct SemanticVersion: Comparable, Hashable, Sendable {
    public let components: [Int]
    public let prerelease: String?

    public var normalized: String {
        let base = components.map(String.init).joined(separator: ".")
        return prerelease.map { "\(base)-\($0)" } ?? base
    }

    public init?(_ string: String) {
        var value = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        guard !value.isEmpty else { return nil }

        let parts = value.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(numbers.count),
              numbers.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            return nil
        }
        let parsed = numbers.compactMap { Int($0) }
        guard parsed.count == numbers.count else { return nil }

        if parts.count == 2 {
            guard !parts[1].isEmpty,
                  parts[1].utf8.allSatisfy({
                      (48...57).contains($0) || (65...90).contains($0)
                          || (97...122).contains($0) || $0 == 46 || $0 == 45
                  }) else {
                return nil
            }
        }

        self.components = parsed + Array(repeating: 0, count: 3 - parsed.count)
        self.prerelease = parts.count == 2 ? String(parts[1]) : nil
    }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        if lhs.components != rhs.components {
            return lhs.components.lexicographicallyPrecedes(rhs.components)
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil), (nil, _?):
            return false
        case (_?, nil):
            return true
        case let (left?, right?):
            return left.compare(right, options: .numeric) == .orderedAscending
        }
    }
}

public struct GitHubReleaseAsset: Decodable, Hashable, Sendable {
    public let name: String
    public let browserDownloadURL: URL

    public init(name: String, browserDownloadURL: URL) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
    }

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
    }
}

public struct GitHubRelease: Decodable, Hashable, Sendable {
    public let tagName: String
    public let htmlURL: URL
    public let body: String?
    public let draft: Bool
    public let prerelease: Bool
    public let assets: [GitHubReleaseAsset]

    public init(
        tagName: String,
        htmlURL: URL,
        body: String? = nil,
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [GitHubReleaseAsset] = []
    ) {
        self.tagName = tagName
        self.htmlURL = htmlURL
        self.body = body
        self.draft = draft
        self.prerelease = prerelease
        self.assets = assets
    }

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case draft
        case prerelease
        case assets
    }
}

public struct UpdateOffer: Hashable, Sendable {
    public let version: String
    public let releaseURL: URL
    public let downloadURL: URL?
    public let checksumURL: URL?
    public let notes: String?

    public init(
        version: String,
        releaseURL: URL,
        downloadURL: URL?,
        checksumURL: URL?,
        notes: String?
    ) {
        self.version = version
        self.releaseURL = releaseURL
        self.downloadURL = downloadURL
        self.checksumURL = checksumURL
        self.notes = notes
    }
}

public struct UpdatePolicy: Hashable, Sendable {
    public static let defaultRepository = "dldnwls07/unswap"
    public static let defaultCheckInterval: Duration = .seconds(7 * 24 * 60 * 60)

    public let repository: String
    public let checkInterval: Duration

    public init(
        repository: String = UpdatePolicy.defaultRepository,
        checkInterval: Duration = UpdatePolicy.defaultCheckInterval
    ) {
        self.repository = repository
        self.checkInterval = checkInterval
    }

    public func isStableAppRelease(_ release: GitHubRelease) -> Bool {
        guard !release.draft, !release.prerelease,
              let version = SemanticVersion(release.tagName),
              version.prerelease == nil,
              isTrustedGitHubURL(release.htmlURL, pathPrefix: "/releases/tag/") else {
            return false
        }

        return release.assets.contains(where: isAppArchiveAsset)
    }

    public func selectUpdate(
        from releases: [GitHubRelease],
        currentVersion: String,
        skippedVersion: String?,
        includeSkipped: Bool
    ) -> UpdateOffer? {
        guard let installed = SemanticVersion(currentVersion) else { return nil }
        guard let latest = releases.filter(isStableAppRelease).max(by: { lhs, rhs in
            SemanticVersion(lhs.tagName)! < SemanticVersion(rhs.tagName)!
        }),
        let latestVersion = SemanticVersion(latest.tagName),
        latestVersion > installed else {
            return nil
        }

        if !includeSkipped, let skippedVersion {
            let normalizedSkipped = SemanticVersion(skippedVersion)?.normalized ?? skippedVersion
            if normalizedSkipped == latestVersion.normalized {
                return nil
            }
        }

        let archives = latest.assets.filter(isAppArchiveAsset)
        let primaryArchive = archives.first { $0.name.lowercased().hasSuffix(".dmg") }
            ?? archives.first { $0.name.lowercased().hasSuffix(".zip") }

        let checksums = latest.assets.filter {
            let name = $0.name.lowercased()
            return !name.contains("cli")
                && name.hasSuffix(".sha256")
                && isTrustedGitHubURL($0.browserDownloadURL, pathPrefix: "/releases/download/")
        }
        let matchingChecksum = primaryArchive.flatMap { archive in
            let expected = archive.name.lowercased() + ".sha256"
            return checksums.first { $0.name.lowercased() == expected }
        } ?? checksums.first

        let trimmedNotes = latest.body?.trimmingCharacters(in: .whitespacesAndNewlines)
        return UpdateOffer(
            version: latestVersion.normalized,
            releaseURL: latest.htmlURL,
            downloadURL: primaryArchive?.browserDownloadURL,
            checksumURL: matchingChecksum?.browserDownloadURL,
            notes: trimmedNotes?.isEmpty == true ? nil : trimmedNotes
        )
    }

    private func isAppArchiveAsset(_ asset: GitHubReleaseAsset) -> Bool {
        let name = asset.name.lowercased()
        let matchesPrefix = name.hasPrefix("unswap-") || name == "unswap.dmg" || name == "unswap.zip"
        return matchesPrefix
            && !name.contains("cli")
            && (name.hasSuffix(".dmg") || name.hasSuffix(".zip"))
            && isTrustedGitHubURL(asset.browserDownloadURL, pathPrefix: "/releases/download/")
    }

    private func isTrustedGitHubURL(_ url: URL, pathPrefix: String) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.lowercased() == "github.com"
            && url.user == nil
            && url.password == nil
            && url.port == nil
            && url.path.lowercased().hasPrefix("/\(repository.lowercased())\(pathPrefix)")
    }
}

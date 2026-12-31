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

        let buildParts = value.split(separator: "+", maxSplits: 1, omittingEmptySubsequences: false)
        if buildParts.count == 2, !Self.isValidIdentifiers(buildParts[1], allowLeadingZeros: true) {
            return nil
        }

        let parts = buildParts[0].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let numbers = parts[0].split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(numbers.count),
              numbers.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }) else {
            return nil
        }
        let parsed = numbers.compactMap { Int($0) }
        guard parsed.count == numbers.count else { return nil }

        if parts.count == 2, !Self.isValidIdentifiers(parts[1], allowLeadingZeros: false) {
            return nil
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
            return prereleaseLessThan(left, right)
        }
    }

    private static func isValidIdentifiers(_ raw: Substring, allowLeadingZeros: Bool) -> Bool {
        let identifiers = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard !identifiers.isEmpty else { return false }
        return identifiers.allSatisfy { id in
            guard !id.isEmpty, id.utf8.allSatisfy({
                (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
            }) else { return false }
            if !allowLeadingZeros, isAllDigits(id), id.count > 1, id.utf8.first == 48 {
                return false
            }
            return true
        }
    }

    private static func isAllDigits(_ text: Substring) -> Bool {
        !text.isEmpty && text.utf8.allSatisfy { (48...57).contains($0) }
    }

    private static func prereleaseLessThan(_ left: String, _ right: String) -> Bool {
        let lhs = left.split(separator: ".", omittingEmptySubsequences: false)
        let rhs = right.split(separator: ".", omittingEmptySubsequences: false)
        for (leftID, rightID) in zip(lhs, rhs) where leftID != rightID {
            let leftNumeric = isAllDigits(leftID)
            let rightNumeric = isAllDigits(rightID)
            if leftNumeric && rightNumeric {
                return leftID.count != rightID.count
                    ? leftID.count < rightID.count
                    : leftID.utf8.lexicographicallyPrecedes(rightID.utf8)
            }
            if leftNumeric != rightNumeric { return leftNumeric }
            return leftID.utf8.lexicographicallyPrecedes(rightID.utf8)
        }
        return lhs.count < rhs.count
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
        guard let latestEntry = releases.filter(isStableAppRelease)
            .compactMap({ release in SemanticVersion(release.tagName).map { (release: release, version: $0) } })
            .max(by: { $0.version < $1.version }),
        latestEntry.version > installed else {
            return nil
        }
        let latest = latestEntry.release
        let latestVersion = latestEntry.version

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
        }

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
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "github.com",
              url.user == nil,
              url.password == nil,
              url.port == nil,
              let encodedPath = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath else {
            return false
        }
        let lowerEncoded = encodedPath.lowercased()
        let lowerPath = url.path.lowercased()
        let expectedPrefix = "/\(repository.lowercased())\(pathPrefix)"
        guard lowerEncoded.hasPrefix(expectedPrefix),
              lowerPath.hasPrefix(expectedPrefix),
              !lowerEncoded.contains("%2e"),
              !lowerEncoded.contains("%5c"),
              !lowerEncoded.contains("%2f"),
              !lowerEncoded.contains("\\"),
              !lowerPath.contains("\\") else {
            return false
        }
        let rawSegments = encodedPath.split(separator: "/", omittingEmptySubsequences: false)
        let decodedSegments = url.path.split(separator: "/", omittingEmptySubsequences: false)
        return !rawSegments.contains { $0 == "." || $0 == ".." }
            && !decodedSegments.contains { $0 == "." || $0 == ".." }
    }
}

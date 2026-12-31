import Foundation
import Testing
@testable import UnswapCore

private let downloadRoot = "https://github.com/dldnwls07/unswap/releases/download"

private func makeRelease(
    tag: String,
    url: String = "https://github.com/dldnwls07/unswap/releases/tag/",
    draft: Bool = false,
    prerelease: Bool = false,
    assets: [(String, String)],
    body: String? = nil
) throws -> GitHubRelease {
    GitHubRelease(
        tagName: tag,
        htmlURL: try #require(URL(string: "\(url)\(tag)")),
        body: body,
        draft: draft,
        prerelease: prerelease,
        assets: try assets.map {
            GitHubReleaseAsset(name: $0.0, browserDownloadURL: try #require(URL(string: $0.1)))
        }
    )
}

@Test func semanticVersionComparesNumericallyAndHandlesPrereleases() throws {
    #expect(try #require(SemanticVersion("v0.10.0")) > #require(SemanticVersion("v0.2.0")))
    #expect(try #require(SemanticVersion("1.0.0")) > #require(SemanticVersion("1.0.0-beta.1")))
    #expect(SemanticVersion("v1.2") == SemanticVersion("1.2.0"))
    #expect(SemanticVersion("0.1.0+42") == SemanticVersion("0.1.0"))
    #expect(SemanticVersion("0.1.0+build.01")?.normalized == "0.1.0")
    #expect(SemanticVersion("") == nil)
    #expect(SemanticVersion("cli-v1.0.0") == nil)
    #expect(SemanticVersion("1.2.3.4") == nil)
    for invalid in ["1.0.0-alpha.01", "1.0.0-..a", "1.0.0-rc.", "1.0.0+", "1.0.0+a..b"] {
        #expect(SemanticVersion(invalid) == nil, "\(invalid)")
    }

    let ordered = [
        "1.0.0-1", "1.0.0-10a", "1.0.0-2a", "1.0.0-alpha", "1.0.0-alpha.1", "1.0.0-alpha.beta",
        "1.0.0-alpha-1", "1.0.0-beta", "1.0.0-beta.2", "1.0.0-beta.11", "1.0.0-rc.1", "1.0.0-rc-1", "1.0.0"
    ]
    let parsed = try ordered.map { try #require(SemanticVersion($0), "\($0)") }
    for index in 0..<(parsed.count - 1) {
        #expect(parsed[index] < parsed[index + 1], "\(ordered[index]) < \(ordered[index + 1])")
        #expect(!(parsed[index + 1] < parsed[index]))
        #expect(parsed[index] != parsed[index + 1])
    }

    let policy = UpdatePolicy()
    let release = try makeRelease(
        tag: "v0.2.0",
        assets: [("Unswap-0.2.0.zip", "\(downloadRoot)/v0.2.0/Unswap-0.2.0.zip")]
    )
    #expect(policy.selectUpdate(
        from: [release], currentVersion: "0.1.0+42", skippedVersion: nil, includeSkipped: false
    )?.version == "0.2.0")
}

@Test func filtersDraftPrereleaseCLIAndUntrustedURLs() throws {
    let policy = UpdatePolicy()

    let cliOnly = try makeRelease(
        tag: "v0.9.0",
        assets: [("unswap-cli-v0.9.0-macos-arm64.zip", "\(downloadRoot)/v0.9.0/unswap-cli-v0.9.0-macos-arm64.zip")]
    )
    let draft = try makeRelease(
        tag: "v0.8.0",
        draft: true,
        assets: [("Unswap-0.8.0.dmg", "\(downloadRoot)/v0.8.0/Unswap-0.8.0.dmg")]
    )
    let prerelease = try makeRelease(
        tag: "v0.7.0-rc.1",
        prerelease: true,
        assets: [("Unswap-0.7.0-rc.1.dmg", "\(downloadRoot)/v0.7.0-rc.1/Unswap-0.7.0-rc.1.dmg")]
    )
    let wrongHost = try makeRelease(
        tag: "v0.6.0",
        url: "http://evil.example.com/dldnwls07/unswap/releases/tag/",
        assets: [("Unswap-0.6.0.dmg", "\(downloadRoot)/v0.6.0/Unswap-0.6.0.dmg")]
    )
    let valid = try makeRelease(
        tag: "v0.2.0",
        assets: [
            ("unswap-cli-v0.2.0-macos-arm64.zip", "\(downloadRoot)/v0.2.0/unswap-cli-v0.2.0-macos-arm64.zip"),
            ("Unswap-0.2.0.dmg", "\(downloadRoot)/v0.2.0/Unswap-0.2.0.dmg"),
            ("Unswap-0.2.0.dmg.sha256", "\(downloadRoot)/v0.2.0/Unswap-0.2.0.dmg.sha256")
        ],
        body: "Added Process Guardian cleanup."
    )

    #expect(!policy.isStableAppRelease(cliOnly))
    #expect(!policy.isStableAppRelease(draft))
    #expect(!policy.isStableAppRelease(prerelease))
    #expect(!policy.isStableAppRelease(wrongHost))
    #expect(policy.isStableAppRelease(valid))

    let selected = policy.selectUpdate(
        from: [cliOnly, draft, prerelease, wrongHost, valid],
        currentVersion: "0.1.0",
        skippedVersion: nil,
        includeSkipped: false
    )
    #expect(selected?.version == "0.2.0")
    #expect(selected?.downloadURL?.lastPathComponent == "Unswap-0.2.0.dmg")
    #expect(selected?.checksumURL?.lastPathComponent == "Unswap-0.2.0.dmg.sha256")
    #expect(selected?.notes == "Added Process Guardian cleanup.")
}

@Test func respectsSkippedVersionOnlyDuringAutomaticChecks() throws {
    let policy = UpdatePolicy()
    let valid = try makeRelease(
        tag: "v0.2.0",
        assets: [("Unswap-0.2.0.zip", "\(downloadRoot)/v0.2.0/Unswap-0.2.0.zip")]
    )

    let autoOffer = policy.selectUpdate(
        from: [valid],
        currentVersion: "0.1.0",
        skippedVersion: "0.2.0",
        includeSkipped: false
    )
    #expect(autoOffer == nil)

    let manualOffer = policy.selectUpdate(
        from: [valid],
        currentVersion: "0.1.0",
        skippedVersion: "0.2.0",
        includeSkipped: true
    )
    #expect(manualOffer?.version == "0.2.0")
}

@Test func rejectsReleaseWithUntrustedAssetDownloadURL() throws {
    let policy = UpdatePolicy()
    let spoofedAsset = try makeRelease(
        tag: "v0.5.0",
        assets: [
            ("Unswap-0.5.0.dmg", "https://evil.example.com/Unswap-0.5.0.dmg"),
            ("Unswap-0.5.0.dmg.sha256", "https://evil.example.com/Unswap-0.5.0.dmg.sha256")
        ]
    )

    #expect(!policy.isStableAppRelease(spoofedAsset))
    let offer = policy.selectUpdate(
        from: [spoofedAsset],
        currentVersion: "0.1.0",
        skippedVersion: nil,
        includeSkipped: true
    )
    #expect(offer == nil)
}

@Test func rejectsPathTraversalAndDoesNotFallbackToWrongChecksum() throws {
    let policy = UpdatePolicy()
    let traversal = try makeRelease(
        tag: "v0.4.0",
        assets: [
            ("Unswap-0.4.0.dmg", "\(downloadRoot)/v0.4.0/../../other/repo/Unswap-0.4.0.dmg")
        ]
    )
    let encodedTraversal = try makeRelease(
        tag: "v0.4.1",
        assets: [
            ("Unswap-0.4.1.dmg", "\(downloadRoot)/v0.4.1/%2e%2e/other/Unswap-0.4.1.dmg")
        ]
    )
    let dotSegment = try makeRelease(
        tag: "v0.4.2",
        assets: [
            ("Unswap-0.4.2.dmg", "\(downloadRoot)/v0.4.2/./Unswap-0.4.2.dmg")
        ]
    )
    #expect(!policy.isStableAppRelease(traversal))
    #expect(!policy.isStableAppRelease(encodedTraversal))
    #expect(!policy.isStableAppRelease(dotSegment))

    let mismatchedChecksum = try makeRelease(
        tag: "v0.3.0",
        assets: [
            ("Unswap-0.3.0.dmg", "\(downloadRoot)/v0.3.0/Unswap-0.3.0.dmg"),
            ("Unswap-0.3.0.zip", "\(downloadRoot)/v0.3.0/Unswap-0.3.0.zip"),
            ("Unswap-0.3.0.zip.sha256", "\(downloadRoot)/v0.3.0/Unswap-0.3.0.zip.sha256")
        ]
    )
    let offer = try #require(policy.selectUpdate(
        from: [mismatchedChecksum], currentVersion: "0.1.0", skippedVersion: nil, includeSkipped: true
    ))
    #expect(offer.downloadURL?.lastPathComponent == "Unswap-0.3.0.dmg")
    #expect(offer.checksumURL == nil)
}

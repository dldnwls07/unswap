import Foundation
import Testing
import UnswapCore
@testable import unswap_cli

@Suite struct CachesOutputTests {
    private func sampleEntry(
        id: String = "uv-cache",
        path: String = "~/.cache/uv",
        sizeBytes: UInt64 = 1_000,
        lastModifiedAt: String? = "2026-12-20T01:02:03Z",
        eligible: Bool = true,
        refusalReason: String? = nil
    ) -> CachesJSONEntry {
        CachesJSONEntry(
            id: id,
            path: path,
            category: "packageCache",
            safety: "safe",
            recovery: "automatic",
            sizeBytes: sizeBytes,
            fileCount: 4,
            lastModifiedAt: lastModifiedAt,
            eligible: eligible,
            refusalReason: refusalReason
        )
    }

    @Test func cachesJSONEncodesArrayWithoutEscapingSlashes() throws {
        let entries = [
            sampleEntry(),
            sampleEntry(
                id: "gradle-caches",
                path: "~/.gradle/caches",
                sizeBytes: 2_000,
                lastModifiedAt: nil,
                eligible: false,
                refusalReason: "owner active (gradle/kotlin)"
            )
        ]
        let data = try encodeCachesJSON(entries)
        let text = try #require(String(bytes: data, encoding: .utf8))
        #expect(!text.contains("\\/"))
        #expect(text.contains("\"~/.cache/uv\""))
        #expect(text.contains("\"owner active (gradle/kotlin)\""))

        let decoded = try #require(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
        #expect(decoded.count == 2)
        #expect(decoded[0]["id"] as? String == "uv-cache")
        #expect(decoded[0]["lastModifiedAt"] as? String == "2026-12-20T01:02:03Z")
        #expect(decoded[0]["eligible"] as? Bool == true)
        #expect(decoded[1]["eligible"] as? Bool == false)
        #expect(decoded[1]["lastModifiedAt"] == nil)
        #expect(decoded[1]["refusalReason"] as? String == "owner active (gradle/kotlin)")
    }

    @Test func cachesListFormatsEmptyAndPopulatedTotalsUsingEligibleEntriesOnly() {
        #expect(formatCachesList([]) == "No allow-listed developer caches found.")

        let text = formatCachesList([
            sampleEntry(id: "uv-cache", path: "~/.cache/uv", sizeBytes: 1_000, eligible: true, refusalReason: nil),
            sampleEntry(
                id: "gradle-caches",
                path: "~/.gradle/caches",
                sizeBytes: 5_000,
                eligible: false,
                refusalReason: "owner active (PID 10)"
            )
        ])
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines[0].contains("uv-cache\tsafe\t"))
        #expect(lines[0].hasSuffix("\t~/.cache/uv\teligible"))
        #expect(lines[1].hasSuffix("\t~/.gradle/caches\trefused: owner active (PID 10)"))
        let expectedTotal = ByteCountFormatter.string(fromByteCount: 1_000, countStyle: .file)
        #expect(lines[2] == "Total reclaimable: \(expectedTotal)")
    }

    @Test func cacheCleanMessagesFormatRefusalsErrorsAndOutcomes() throws {
        #expect(formatUnknownCacheError(rootID: "bogus") == "Refused: unknown cache id 'bogus'.")
        #expect(formatCacheRefusal(displayPath: "~/.gradle/caches", reason: "symlink in path")
            == "Refused ~/.gradle/caches: symlink in path.")
        #expect(formatCacheFailure(displayPath: "~/.cache/uv", message: "permission denied")
            == "Failed to clean ~/.cache/uv: permission denied")
        let sweep = try #require(DevToolCacheCatalog.roots.first { $0.id == "partial-downloads-xdg" })
        let uvRoot = try #require(DevToolCacheCatalog.roots.first { $0.id == "uv-xdg" })
        #expect(cleanupTargetDescription(for: sweep) == "abandoned partial downloads in ~/.cache")
        #expect(cleanupTargetDescription(for: uvRoot) == "~/.cache/uv")
        #expect(formatCacheCleaned(displayPath: "~/.cache/uv", trashed: true, dryRun: true)
            == "Dry run: would move ~/.cache/uv to Trash.")
        #expect(formatCacheCleaned(displayPath: "~/.cache/uv", trashed: true, dryRun: false)
            == "Moved ~/.cache/uv to Trash.")
        #expect(formatCacheCleaned(displayPath: "~/.cache/uv", trashed: false, dryRun: false)
            == "Removed ~/.cache/uv.")
    }
}

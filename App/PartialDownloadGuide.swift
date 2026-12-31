import Foundation
import SwiftUI
import UnswapCore
import UnswapSystem

extension CacheGuideCatalog {
    static func registerPartialDownloads(into map: inout [String: CacheGuide]) {
        let base = CacheGuide(
            title: "Abandoned partial downloads (~/.cache)",
            summary:
                "Temp files from downloads killed mid-way, such as a model fetch that a timeout restarts on every run.",
            whatStaysSafe:
                "Only these temp files move to Trash; finished files and protected caches like Hugging Face stay.",
            afterDeleting:
                "Nothing breaks: no tool ever resumes these files. A tool that needs the download starts it again.",
            symbolName: "arrow.down.circle.dotted"
        )
        map["partial-downloads-xdg"] = base
        map["partial-downloads-npx"] = base.withTitle("Abandoned partial downloads (npx)")
    }
}

/// The biggest source of a sweep root's abandoned files, as the scan found it; nothing for whole roots.
struct PartialDownloadSourceRow: View {
    let sources: [PartialDownloadSource]

    var body: some View {
        if let top = sources.first {
            LabeledContent("Mostly left by") {
                Text("\(top.name) · ^[\(top.fileCount) file](inflect: true)")
                    .textSelection(.enabled)
            }
        }
    }
}

extension CacheEntryStatus {
    /// A sweep moves only the files it found, so the confirmation must not read as trashing the folder.
    var trashConfirmation: LocalizedStringKey {
        root.partialDownloadsOnly
            ? """
            Move ^[\(fileCount) abandoned file](inflect: true) to Trash? The folder stays. \
            You can put them back anytime.
            """
            : "Move this cache to Trash? You can put it back from Trash anytime."
    }
}

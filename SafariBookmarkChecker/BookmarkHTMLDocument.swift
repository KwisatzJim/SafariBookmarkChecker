import SwiftUI
import UniformTypeIdentifiers

struct BookmarkHTMLDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.html] }

    let data: Data

    init(originalData: Data, originalBookmarks: [Bookmark], editedBookmarks: [Bookmark]) throws {
        data = try BookmarkHTMLExporter().export(
            originalData: originalData,
            originalBookmarks: originalBookmarks,
            editedBookmarks: editedBookmarks
        )
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

private struct BookmarkHTMLExporter {
    func export(originalData: Data, originalBookmarks: [Bookmark], editedBookmarks: [Bookmark]) throws -> Data {
        guard var html = String(data: originalData, encoding: .utf8)
            ?? String(data: originalData, encoding: .isoLatin1) else {
            throw ExportError.unreadableSource
        }

        let pattern = #"<a\b[^>]*\bhref\s*=\s*([\"'])(.*?)\1[^>]*>(.*?)</a\s*>"#
        let expression = try NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        let matches = expression.matches(in: html, range: NSRange(html.startIndex..., in: html))
        let originalIndices = Set(originalBookmarks.compactMap(\.sourceIndex))
        let editedByIndex = Dictionary(uniqueKeysWithValues: editedBookmarks.compactMap { bookmark in
            bookmark.sourceIndex.map { ($0, bookmark) }
        })

        for (sourceIndex, match) in matches.enumerated().reversed() {
            guard originalIndices.contains(sourceIndex) else { continue }

            guard let bookmark = editedByIndex[sourceIndex] else {
                if let range = Range(match.range(at: 0), in: html) {
                    html.removeSubrange(range)
                }
                continue
            }

            let attributeQuote: Character = if
                let quoteRange = Range(match.range(at: 1), in: html),
                let quote = html[quoteRange].first
            {
                quote
            } else {
                "\""
            }

            if let titleRange = Range(match.range(at: 3), in: html) {
                html.replaceSubrange(titleRange, with: escapeText(bookmark.title))
            }
            if let addressRange = Range(match.range(at: 2), in: html) {
                html.replaceSubrange(
                    addressRange,
                    with: escapeAttribute(bookmark.url.absoluteString, quotedBy: attributeQuote)
                )
            }
        }

        guard let output = html.data(using: .utf8) else {
            throw ExportError.couldNotEncode
        }
        return output
    }

    private func escapeText(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private func escapeAttribute(_ value: String, quotedBy quote: Character) -> String {
        let escaped = escapeText(value)
        if quote == "'" {
            return escaped.replacingOccurrences(of: "'", with: "&#39;")
        }
        return escaped.replacingOccurrences(of: "\"", with: "&quot;")
    }

    private enum ExportError: LocalizedError {
        case unreadableSource
        case couldNotEncode

        var errorDescription: String? {
            switch self {
            case .unreadableSource: "The original bookmark file could not be read for exporting."
            case .couldNotEncode: "The cleaned bookmark file could not be created."
            }
        }
    }
}

import Foundation

struct BookmarkHTMLParser {
    func parse(_ data: Data) throws -> [Bookmark] {
        guard let html = String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1) else {
            throw ParserError.unreadableText
        }

        let pattern = #"<h3\b[^>]*>(.*?)</h3\s*>|<dl\b[^>]*>|</dl\s*>|<a\b[^>]*\bhref\s*=\s*([\"'])(.*?)\2[^>]*>(.*?)</a\s*>"#
        let expression = try NSRegularExpression(
            pattern: pattern,
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        )
        let fullRange = NSRange(html.startIndex..., in: html)
        let tokens = expression.matches(in: html, range: fullRange)
        var bookmarks: [Bookmark] = []
        var folderPath: [String] = []
        var folderOpenedByDL: [Bool] = []
        var pendingFolder: String?
        var sourceIndex = 0

        for token in tokens {
            guard let tokenRange = Range(token.range(at: 0), in: html) else { continue }
            let tokenText = String(html[tokenRange])
            let lowercasedToken = tokenText.lowercased()

            if token.range(at: 1).location != NSNotFound,
               let headingRange = Range(token.range(at: 1), in: html) {
                let heading = String(html[headingRange]).replacingOccurrences(
                    of: #"<[^>]+>"#,
                    with: "",
                    options: .regularExpression
                )
                pendingFolder = decodeHTMLEntities(heading)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                continue
            }

            if lowercasedToken.hasPrefix("<dl") {
                if let pendingFolder, !pendingFolder.isEmpty {
                    folderPath.append(pendingFolder)
                    folderOpenedByDL.append(true)
                } else {
                    folderOpenedByDL.append(false)
                }
                pendingFolder = nil
                continue
            }

            if lowercasedToken.hasPrefix("</dl") {
                if folderOpenedByDL.popLast() == true {
                    folderPath.removeLast()
                }
                pendingFolder = nil
                continue
            }

            defer { sourceIndex += 1 }
            guard
                let addressRange = Range(token.range(at: 3), in: html),
                let titleRange = Range(token.range(at: 4), in: html)
            else {
                continue
            }

            let address = decodeHTMLEntities(String(html[addressRange]))
            guard
                let url = URL(string: address),
                let scheme = url.scheme?.lowercased(),
                scheme == "http" || scheme == "https"
            else {
                continue
            }

            let rawTitle = String(html[titleRange])
            let titleWithoutTags = rawTitle.replacingOccurrences(
                of: #"<[^>]+>"#,
                with: "",
                options: .regularExpression
            )
            let title = decodeHTMLEntities(titleWithoutTags)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            bookmarks.append(Bookmark(
                sourceIndex: sourceIndex,
                folderPath: folderPath,
                title: title.isEmpty ? address : title,
                url: url
            ))
        }

        guard !bookmarks.isEmpty else {
            throw ParserError.noBookmarks
        }

        return bookmarks
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&", options: .caseInsensitive)
            .replacingOccurrences(of: "&quot;", with: "\"", options: .caseInsensitive)
            .replacingOccurrences(of: "&#39;", with: "'", options: .caseInsensitive)
            .replacingOccurrences(of: "&apos;", with: "'", options: .caseInsensitive)
            .replacingOccurrences(of: "&lt;", with: "<", options: .caseInsensitive)
            .replacingOccurrences(of: "&gt;", with: ">", options: .caseInsensitive)
    }
}

extension BookmarkHTMLParser {
    enum ParserError: LocalizedError {
        case unreadableText
        case noBookmarks

        var errorDescription: String? {
            switch self {
            case .unreadableText:
                "The selected file could not be read as HTML text."
            case .noBookmarks:
                "No web bookmarks were found. Please choose an HTML file exported by Safari."
            }
        }
    }
}

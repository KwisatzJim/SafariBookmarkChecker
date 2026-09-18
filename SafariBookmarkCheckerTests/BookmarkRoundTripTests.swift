import Foundation
import XCTest
@testable import SafariBookmarkChecker

final class BookmarkRoundTripTests: XCTestCase {
    func testParserReadsWebBookmarksAndIgnoresNonWebLinks() throws {
        let bookmarks = try BookmarkHTMLParser().parse(Data(sampleHTML.utf8))

        XCTAssertEqual(bookmarks.count, 3)
        XCTAssertEqual(bookmarks.map(\.title), ["Apple & News", "Old Page", "Keep Me"])
        XCTAssertEqual(bookmarks[0].url.absoluteString, "https://www.apple.com/?a=1&b=2")
        XCTAssertEqual(bookmarks.map(\.sourceIndex), [0, 1, 3])
        XCTAssertEqual(bookmarks.map(\.folderPath), [["Favorites"], ["Favorites"], ["Archive"]])
    }

    func testExporterPreservesFoldersWhileEditingAndDeleting() throws {
        let originalData = Data(sampleHTML.utf8)
        let original = try BookmarkHTMLParser().parse(originalData)
        var edited = original
        edited[0].title = "Apple Updated"
        edited[0].url = try XCTUnwrap(URL(string: "https://www.apple.com/new"))
        edited.remove(at: 1)

        let document = try BookmarkHTMLDocument(
            originalData: originalData,
            originalBookmarks: original,
            editedBookmarks: edited
        )
        let output = try XCTUnwrap(String(data: document.data, encoding: .utf8))

        XCTAssertTrue(output.contains("<H3>Favorites</H3>"))
        XCTAssertTrue(output.contains("<H3>Archive</H3>"))
        XCTAssertTrue(output.contains("HREF=\"https://www.apple.com/new\""))
        XCTAssertTrue(output.contains(">Apple Updated</A>"))
        XCTAssertFalse(output.contains("https://example.com/missing"))
        XCTAssertTrue(output.contains("mailto:person@example.com"))
        XCTAssertTrue(output.contains("https://example.com/keep"))
    }

    func testUnchangedRoundTripRetainsEveryBookmark() throws {
        let originalData = Data(sampleHTML.utf8)
        let original = try BookmarkHTMLParser().parse(originalData)
        let document = try BookmarkHTMLDocument(
            originalData: originalData,
            originalBookmarks: original,
            editedBookmarks: original
        )
        let reparsed = try BookmarkHTMLParser().parse(document.data)

        XCTAssertEqual(reparsed.map(\.title), original.map(\.title))
        XCTAssertEqual(reparsed.map(\.url), original.map(\.url))
    }

    func testExporterEscapesApostropheInSingleQuotedAddress() throws {
        let originalData = Data("<DL><DT><A HREF='https://example.com/old'>Old</A></DL>".utf8)
        let original = try BookmarkHTMLParser().parse(originalData)
        var edited = original
        edited[0].url = try XCTUnwrap(URL(string: "https://example.com/person's-page"))

        let document = try BookmarkHTMLDocument(
            originalData: originalData,
            originalBookmarks: original,
            editedBookmarks: edited
        )
        let output = try XCTUnwrap(String(data: document.data, encoding: .utf8))

        XCTAssertTrue(output.contains("HREF='https://example.com/person&#39;s-page'"))
        XCTAssertEqual(try BookmarkHTMLParser().parse(document.data)[0].url, edited[0].url)
    }

    func testParserReadsNestedFolderPaths() throws {
        let nestedHTML = """
        <!DOCTYPE NETSCAPE-Bookmark-file-1>
        <DL><p>
            <DT><H3>Work</H3>
            <DL><p>
                <DT><H3>Reference</H3>
                <DL><p>
                    <DT><A HREF="https://developer.apple.com">Apple Developer</A>
                </DL><p>
            </DL><p>
        </DL><p>
        """

        let bookmarks = try BookmarkHTMLParser().parse(Data(nestedHTML.utf8))

        XCTAssertEqual(bookmarks.count, 1)
        XCTAssertEqual(bookmarks[0].folderPath, ["Work", "Reference"])
    }

    func testDuplicateDetectorNormalizesSafeURLDifferences() throws {
        let bookmarks = [
            Bookmark(folderPath: ["Favorites"], title: "One", url: try XCTUnwrap(URL(string: "https://EXAMPLE.com/"))),
            Bookmark(folderPath: ["Work"], title: "Two", url: try XCTUnwrap(URL(string: "https://example.com:443"))),
            Bookmark(title: "Three", url: try XCTUnwrap(URL(string: "https://example.com/?page=2")))
        ]

        let counts = BookmarkDuplicateDetector().duplicateCounts(for: bookmarks)

        XCTAssertEqual(counts[bookmarks[0].id], 2)
        XCTAssertEqual(counts[bookmarks[1].id], 2)
        XCTAssertNil(counts[bookmarks[2].id])
    }

    func testCheckResultsCanBePersistedAndRestored() throws {
        let results: [BookmarkCheckResult] = [
            .working(statusCode: 200),
            .redirected(
                statusCode: 301,
                destination: try XCTUnwrap(URL(string: "https://example.com/new"))
            ),
            .restricted(statusCode: 403),
            .broken(statusCode: 404),
            .rateLimited,
            .serverError(statusCode: 503),
            .timedOut,
            .networkError("Offline")
        ]

        let encoded = try JSONEncoder().encode(results)
        let restored = try JSONDecoder().decode([BookmarkCheckResult].self, from: encoded)

        XCTAssertEqual(restored, results)
    }

    private let sampleHTML = """
    <!DOCTYPE NETSCAPE-Bookmark-file-1>
    <META HTTP-EQUIV="Content-Type" CONTENT="text/html; charset=UTF-8">
    <TITLE>Bookmarks</TITLE>
    <H1>Bookmarks</H1>
    <DL><p>
        <DT><H3>Favorites</H3>
        <DL><p>
            <DT><A HREF="https://www.apple.com/?a=1&amp;b=2" ADD_DATE="1">Apple &amp; News</A>
            <DT><A HREF="https://example.com/missing">Old Page</A>
        </DL><p>
        <DT><H3>Archive</H3>
        <DL><p>
            <DT><A HREF="mailto:person@example.com">Email</A>
            <DT><A HREF="https://example.com/keep">Keep Me</A>
        </DL><p>
    </DL><p>
    """
}

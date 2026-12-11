import Foundation

@main
struct BookmarkProbeValidation {
    static func main() async {
        let base = URL(string: CommandLine.arguments[1])!
        let validator = BookmarkValidator()
        let cases: [(String, BookmarkCheckResult)] = [
            ("/head404", .working(statusCode: 200)),
            ("/missing", .broken(statusCode: 404)),
            ("/gone", .broken(statusCode: 410)),
            ("/redirect", .redirected(statusCode: 200, destination: base.appending(path: "head404"))),
            ("/headers-only", .working(statusCode: 200)),
            ("/untyped-prefix", .working(statusCode: 200)),
        ]

        for (path, expected) in cases {
            let url = URL(string: path, relativeTo: base)!.absoluteURL
            let result = await validator.check(Bookmark(title: path, url: url))
            precondition(result == expected, "\(path): expected \(expected), got \(result)")
            print("PASS \(path): \(result.label)")
        }

        let stalled = Bookmark(title: "Stalled", url: base.appending(path: "cancel"))
        let pending = Task { await validator.check(stalled) }
        let ready = await validator.check(Bookmark(title: "Ready", url: base.appending(path: "cancel-ready")))
        precondition(ready == .working(statusCode: 200), "Stalled request did not start")
        let start = ContinuousClock.now
        pending.cancel()
        guard case .networkError = await pending.value else {
            preconditionFailure("Cancelled request should finish without a bookmark status")
        }
        precondition(start.duration(to: .now) < .seconds(3), "Cancellation waited for the stalled response")
        print("PASS parent cancellation before headers")
    }
}

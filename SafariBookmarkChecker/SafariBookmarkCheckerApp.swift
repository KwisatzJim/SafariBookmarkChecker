import AppKit
import SwiftUI

@main
struct SafariBookmarkCheckerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WelcomeView()
        }
        .defaultSize(width: 760, height: 520)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard UnexportedChangesTracker.shared.hasChanges else {
            return .terminateNow
        }

        let alert = NSAlert()
        alert.messageText = "Quit Without Exporting?"
        alert.informativeText = "Your bookmark edits and deletions have not been exported."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Quit Without Exporting")
        alert.buttons[1].hasDestructiveAction = true

        if alert.runModal() == .alertSecondButtonReturn {
            UnexportedChangesTracker.shared.hasChanges = false
            return .terminateNow
        }
        return .terminateCancel
    }
}

@MainActor
final class UnexportedChangesTracker {
    static let shared = UnexportedChangesTracker()
    var hasChanges = false

    private init() {}
}

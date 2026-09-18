import AppKit
import SwiftUI

@main
struct SafariBookmarkCheckerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            WelcomeView()
        }
        .defaultSize(width: 1_180, height: 700)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Undo Bookmark Change") {
                    NotificationCenter.default.post(name: .bookmarkUndoRequested, object: nil)
                }
                .keyboardShortcut("z", modifiers: .command)

                Button("Redo Bookmark Change") {
                    NotificationCenter.default.post(name: .bookmarkRedoRequested, object: nil)
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            CommandMenu("Bookmark") {
                Button("Open in Safari") {
                    NotificationCenter.default.post(name: .bookmarkOpenRequested, object: nil)
                }
                .keyboardShortcut(.return, modifiers: [])

                Button("Edit Bookmark…") {
                    NotificationCenter.default.post(name: .bookmarkEditRequested, object: nil)
                }
                .keyboardShortcut("e", modifiers: .command)

                Button("Delete Bookmark…") {
                    NotificationCenter.default.post(name: .bookmarkDeleteRequested, object: nil)
                }
                .keyboardShortcut(.delete, modifiers: [])
            }
        }
    }
}

extension Notification.Name {
    static let bookmarkUndoRequested = Notification.Name("bookmarkUndoRequested")
    static let bookmarkRedoRequested = Notification.Name("bookmarkRedoRequested")
    static let bookmarkOpenRequested = Notification.Name("bookmarkOpenRequested")
    static let bookmarkEditRequested = Notification.Name("bookmarkEditRequested")
    static let bookmarkDeleteRequested = Notification.Name("bookmarkDeleteRequested")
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

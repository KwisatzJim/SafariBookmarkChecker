import AppKit
import SwiftUI

struct WindowCloseGuard: NSViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            context.coordinator.attach(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            context.coordinator.attach(to: nsView.window)
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        private weak var window: NSWindow?

        func attach(to window: NSWindow?) {
            guard let window, self.window !== window else { return }
            self.window = window

            guard let closeButton = window.standardWindowButton(.closeButton) else { return }
            closeButton.target = self
            closeButton.action = #selector(requestClose)
        }

        @objc private func requestClose() {
            guard let window else { return }
            guard UnexportedChangesTracker.shared.hasChanges else {
                window.close()
                return
            }

            let alert = NSAlert()
            alert.messageText = "Close Without Exporting?"
            alert.informativeText = "Your bookmark edits and deletions have not been exported."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Close Without Exporting")
            alert.buttons[1].hasDestructiveAction = true

            alert.beginSheetModal(for: window) { response in
                guard response == .alertSecondButtonReturn else { return }
                UnexportedChangesTracker.shared.hasChanges = false
                window.close()
            }
        }
    }
}

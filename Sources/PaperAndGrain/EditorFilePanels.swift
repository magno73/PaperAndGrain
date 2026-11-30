import AppKit

/// The app edits one book window. Keep its file dialogs attached to that window and
/// return from the button action immediately, including when there is no window yet.
@MainActor
enum EditorFilePanels {
    private static var presenting = false

    /// The book window. The Help and Settings windows can be key too (⌘S while reading Help),
    /// but a document sheet never belongs there.
    static let bookWindowID = "book"

    private static var parentWindow: NSWindow? {
        // The app has a single book window; prefer it even when Help or Settings is key.
        if let book = NSApp.windows.first(where: {
            $0.sheetParent == nil && $0.identifier?.rawValue.hasPrefix(bookWindowID) == true && isBookWindow($0)
        }) {
            return book
        }
        for candidate in [NSApp.keyWindow, NSApp.mainWindow].compactMap({ $0 }) {
            let window = candidate.sheetParent ?? candidate
            if isBookWindow(window) { return window }
        }
        // The key window may temporarily be nil as an alert sheet finishes.
        return NSApp.windows.first { window in
            window.isVisible && window.sheetParent == nil && isBookWindow(window)
        }
    }

    static func isBookWindow(_ window: NSWindow) -> Bool {
        guard !(window is NSPanel), window.canBecomeMain else { return false }
        let identifier = window.identifier?.rawValue ?? ""
        return !identifier.hasPrefix(HelpView.windowID) && !identifier.localizedCaseInsensitiveContains("settings")
    }

    static func present(_ panel: NSSavePanel, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard !presenting else {
            completion(.cancel)
            return
        }
        let owner = parentWindow
        guard owner != nil || NSApp.isActive else {
            completion(.cancel)
            return
        }
        presenting = true
        let show: () -> Void = {
            let finish: (NSApplication.ModalResponse) -> Void = { response in
                panel.orderOut(nil)
                presenting = false
                completion(response)
            }
            if let currentOwner = parentWindow ?? owner, currentOwner.attachedSheet == nil {
                panel.beginSheetModal(for: currentOwner, completionHandler: finish)
            } else {
                panel.begin(completionHandler: finish)
            }
        }
        if let owner, owner.attachedSheet != nil {
            waitForAttachedSheetToEnd(on: owner, onReady: show) {
                presenting = false
                completion(.cancel)
            }
        } else {
            show()
        }
    }

    static func present(_ alert: NSAlert, completion: @escaping (NSApplication.ModalResponse) -> Void) {
        guard !presenting, let owner = parentWindow else {
            completion(.cancel)
            return
        }
        presenting = true
        let show: () -> Void = {
            guard let currentOwner = parentWindow ?? Optional(owner), currentOwner.attachedSheet == nil else {
                presenting = false
                completion(.cancel)
                return
            }
            alert.beginSheetModal(for: currentOwner) { response in
                // AppKit finishes dismissing its alert after this completion returns.
                // Start a subsequent file sheet on the next pass through the event loop.
                DispatchQueue.main.async {
                    presenting = false
                    completion(response)
                }
            }
        }
        if owner.attachedSheet != nil {
            waitForAttachedSheetToEnd(on: owner, onReady: show) {
                presenting = false
                completion(.cancel)
            }
        } else {
            show()
        }
    }

    /// SwiftUI's sheet dismissal can fire before AppKit finishes detaching `window.attachedSheet`.
    /// Wait briefly for the outgoing sheet to finish instead of silently dropping the next panel.
    private static func waitForAttachedSheetToEnd(on window: NSWindow,
                                                  onReady: @escaping () -> Void,
                                                  onTimeout: @escaping () -> Void) {
        final class Waiter {
            var observer: NSObjectProtocol?
            var finished = false
        }
        let waiter = Waiter()
        let finish: (Bool) -> Void = { ready in
            guard !waiter.finished else { return }
            waiter.finished = true
            if let observer = waiter.observer {
                NotificationCenter.default.removeObserver(observer)
                waiter.observer = nil
            }
            if ready { onReady() } else { onTimeout() }
        }
        waiter.observer = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndSheetNotification, object: window, queue: .main
        ) { _ in
            DispatchQueue.main.async {
                if window.attachedSheet == nil { finish(true) }
            }
        }
        Task { @MainActor in
            let deadline = ContinuousClock.now + .milliseconds(1500)
            while !waiter.finished {
                if window.attachedSheet == nil {
                    finish(true)
                    return
                }
                if ContinuousClock.now >= deadline {
                    finish(false)
                    return
                }
                try? await Task.sleep(for: .milliseconds(25))
            }
        }
    }
}

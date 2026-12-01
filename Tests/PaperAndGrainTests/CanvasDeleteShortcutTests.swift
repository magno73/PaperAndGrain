import AppKit
import XCTest
@testable import PaperAndGrain

final class CanvasDeleteShortcutTests: XCTestCase {
    func testRecognizesBothMacDeletionKeys() {
        XCTAssertTrue(CanvasDeleteShortcut.isDeleteKey(51, modifiers: [], isRepeat: false))
        XCTAssertTrue(CanvasDeleteShortcut.isDeleteKey(117, modifiers: [.function], isRepeat: false))
        XCTAssertTrue(CanvasDeleteShortcut.isDeleteKey(51, modifiers: [.capsLock], isRepeat: false))
    }

    func testNavigatorDeleteRequiresTheSameSelectedPage() {
        let page = UUID()
        let focused = EditorKeyboardTarget.navigatorPage(page)
        XCTAssertEqual(focused.deletionTarget(selectedPageID: page), focused)
        XCTAssertEqual(focused.deletionTarget(selectedPageID: UUID()), .none)
        XCTAssertEqual(focused.deletionTarget(selectedPageID: nil), .none)
        XCTAssertEqual(EditorKeyboardTarget.canvas.deletionTarget(selectedPageID: page), .canvas)
        XCTAssertEqual(EditorKeyboardTarget.none.deletionTarget(selectedPageID: page), .none)
    }

    func testNavigatorDeleteKeepsFocusOnNextPageForConsecutiveDeletes() {
        let first = UUID()
        let second = UUID()
        XCTAssertEqual(EditorKeyboardTarget.navigatorPage(first).afterDeletingNavigatorPage(nextPageID: second),
                       .navigatorPage(second))
        XCTAssertEqual(EditorKeyboardTarget.navigatorPage(first).afterDeletingNavigatorPage(nextPageID: nil), .none)
        XCTAssertEqual(EditorKeyboardTarget.canvas.afterDeletingNavigatorPage(nextPageID: second), .none)
        XCTAssertEqual(EditorKeyboardTarget.navigatorCover.afterDeletingNavigatorPage(nextPageID: second), .none)
        XCTAssertEqual(EditorKeyboardTarget.none.afterDeletingNavigatorPage(nextPageID: second), .none)
    }

    func testPassesThroughOtherShortcutsAndRepeats() {
        XCTAssertFalse(CanvasDeleteShortcut.isDeleteKey(0, modifiers: [], isRepeat: false))
        XCTAssertFalse(CanvasDeleteShortcut.isDeleteKey(51, modifiers: [], isRepeat: true))
        for modifier: NSEvent.ModifierFlags in [.command, .shift, .control, .option] {
            XCTAssertFalse(CanvasDeleteShortcut.isDeleteKey(51, modifiers: modifier, isRepeat: false))
            XCTAssertFalse(CanvasDeleteShortcut.isDeleteKey(117, modifiers: [.function, modifier], isRepeat: false))
        }
    }
}

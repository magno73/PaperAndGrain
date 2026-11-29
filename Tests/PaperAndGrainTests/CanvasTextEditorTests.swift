import AppKit
import SwiftUI
import XCTest
@testable import PaperAndGrain

final class CanvasTextEditorTests: XCTestCase {
    func testCanvasTextStyleMatchesBoxStoryCaptionAndCoverTypography() {
        let template = BookTemplate.allCases.first!
        var book = Book(title: "Namibia", template: template)
        book.typography = EditorialTypography(
            title: EditorialTextStyle(fontName: "Georgia", pointSize: 28, alignment: .center, color: 0x112233, lineSpacing: 1.25),
            body: EditorialTextStyle(fontName: "HelveticaNeue", pointSize: 13, alignment: .justified, color: 0x223344, lineSpacing: 1.4),
            caption: EditorialTextStyle(fontName: "HelveticaNeue", pointSize: 9.5, alignment: .right, color: 0x334455, lineSpacing: 1.15)
        )
        let box = PageTextBox(text: "Hello", frame: PageRect(x: 0.1, y: 0.1, width: 0.5, height: 0.2))
        let page = BookPage(layout: .text, text: "Story body", heading: "Chapter 1", textBoxes: [box])
        book.pages = [page]

        let boxStyle = CanvasTextStyle.textBox(box, book: book, placeholder: "Text Box")
        XCTAssertEqual(boxStyle.alignment, .justified)
        XCTAssertEqual(boxStyle.pointSize, 13)
        XCTAssertEqual(boxStyle.color, 0x223344)
        XCTAssertEqual(boxStyle.lineHeightMultiple, 1.4, accuracy: 0.001)
        let attrs = boxStyle.attributes(scale: 2.0)
        let paragraph = attrs[.paragraphStyle] as? NSParagraphStyle
        XCTAssertEqual(paragraph?.alignment, .justified)
        XCTAssertEqual(paragraph?.lineSpacing ?? 0, boxStyle.lineSpacing * 2.0, accuracy: 0.01)

        let titleStyle = CanvasTextStyle.editorial(role: .title, page: page, book: book, width: 400, overPhoto: false, placeholder: "Heading")
        XCTAssertEqual(titleStyle.alignment, .center)
        XCTAssertEqual(titleStyle.pointSize, 28)
        XCTAssertEqual(titleStyle.tracking, book.editorialStyle.titleTracking, accuracy: 0.001)

        let captionStyle = CanvasTextStyle.caption(book: book, onPhoto: false, placeholder: "Caption")
        XCTAssertEqual(captionStyle.alignment, .right)
        XCTAssertEqual(captionStyle.pointSize, 9.5)
        XCTAssertEqual(captionStyle.lineSpacing, 1)

        // Named template front cover must use coverStyle size when no override is set.
        let plainCoverBook = Book(title: "Short", template: template)
        let geometry = BookCoverGeometry(book: plainCoverBook, front: true)
        let coverStyle = CanvasTextStyle.cover(front: true, book: plainCoverBook, geometry: geometry,
                                               text: "Short", width: geometry.titleFrame?.width ?? 300, placeholder: "Title")
        XCTAssertEqual(coverStyle.pointSize, plainCoverBook.editorialStyle.coverStyle.titleSize, accuracy: 0.01)
    }

    func testReturnAndEnterKeysStartTextEditingWithoutModifiers() {
        XCTAssertTrue(CanvasDeleteShortcut.isEditTextKey(36, modifiers: [], isRepeat: false))
        XCTAssertTrue(CanvasDeleteShortcut.isEditTextKey(76, modifiers: [], isRepeat: false))
        XCTAssertFalse(CanvasDeleteShortcut.isEditTextKey(36, modifiers: [.shift], isRepeat: false))
        XCTAssertFalse(CanvasDeleteShortcut.isEditTextKey(36, modifiers: [.command], isRepeat: false))
        XCTAssertFalse(CanvasDeleteShortcut.isEditTextKey(36, modifiers: [], isRepeat: true))
    }

    @MainActor
    func testStoryCutAndPasteUndoRestoresStoryTextOnlyOnTargetPage() {
        let p1 = BookPage(layout: .text, text: "Original story", heading: "Original heading")
        let p2 = BookPage(layout: .text, text: "Page two untouched", heading: "Heading two")
        var book = Book(title: "Undo Story", pages: [p1, p2])
        let binding = Binding(get: { book }, set: { book = $0 })
        let undo = UndoManager()
        let target = EditorUndo()

        let previous = book.pages
        book.pages[0].removeObjects([.story])
        target.register(undo, binding: binding, bookID: book.id, pages: previous, name: "Cut",
                        restoringStoryOnPageID: p1.id)
        // Simulate typing on page 2 before undoing Cut on page 1.
        book.pages[1].text = "Page two edited meanwhile"

        undo.undo()
        XCTAssertEqual(book.pages[0].heading, "Original heading")
        XCTAssertEqual(book.pages[0].text, "Original story")
        XCTAssertEqual(book.pages[1].text, "Page two edited meanwhile")

        undo.redo()
        XCTAssertNil(book.pages[0].heading)
        XCTAssertEqual(book.pages[0].text, "")
        XCTAssertEqual(book.pages[1].text, "Page two edited meanwhile")
    }

    @MainActor
    func testInlineTextEditSessionUndoAndRedoForBoxStoryCaptionAndCover() {
        let box = PageTextBox(text: "Before box", frame: PageRect(x: 0.1, y: 0.1, width: 0.5, height: 0.2))
        let photo = BookPhoto(name: "a.jpg", filename: "a.jpg", pixelWidth: 800, pixelHeight: 600, caption: "Old cap")
        let page = BookPage(layout: .text, photoIDs: [photo.id], text: "Old story", heading: "Old head", textBoxes: [box])
        var book = Book(title: "Title", photos: [photo], pages: [page], cover: BookCover(title: "Old cover"))
        let binding = Binding(get: { book }, set: { book = $0 })
        let undo = UndoManager()
        let target = EditorUndo()

        book.pages[0].textBoxes?[0].text = "After box"
        target.registerTextEdit(undo, binding: binding, bookID: book.id,
                                target: .box(pageID: page.id, boxID: box.id), previous: "Before box", name: "Edit Text")
        undo.undo()
        XCTAssertEqual(book.pages[0].textBoxes?[0].text, "Before box")
        undo.redo()
        XCTAssertEqual(book.pages[0].textBoxes?[0].text, "After box")

        book.photos[0].caption = "New cap"
        target.registerTextEdit(undo, binding: binding, bookID: book.id,
                                target: .caption(photoID: photo.id), previous: "Old cap", name: "Edit Text")
        undo.undo()
        XCTAssertEqual(book.photos[0].caption, "Old cap")

        book.cover?.title = "New cover"
        target.registerTextEdit(undo, binding: binding, bookID: book.id,
                                target: .cover(.front), previous: "Old cover", name: "Edit Text")
        undo.undo()
        XCTAssertEqual(book.cover?.title, "Old cover")
    }
}

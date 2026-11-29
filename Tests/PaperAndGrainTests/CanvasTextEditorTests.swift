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

    func testEditorialRichTextApplyingNormalizingAndUpdatingRuns() {
        let text = "Hello bright world"
        let length = (text as NSString).length

        // Apply bold to "bright" (6..<12)
        let runs1 = EditorialRichText.applying({ $0.bold = true }, to: NSRange(location: 6, length: 6), in: nil, textLength: length)
        XCTAssertEqual(runs1, [EditorialTextRun(location: 6, length: 6, style: EditorialInlineStyle(bold: true))])

        // Apply italic overlapping "ight wo" (8..<15) -> splits into 3 clean runs
        let runs2 = EditorialRichText.applying({ $0.italic = true }, to: NSRange(location: 8, length: 7), in: runs1, textLength: length)
        XCTAssertEqual(runs2, [
            EditorialTextRun(location: 6, length: 2, style: EditorialInlineStyle(bold: true)),
            EditorialTextRun(location: 8, length: 4, style: EditorialInlineStyle(bold: true, italic: true)),
            EditorialTextRun(location: 12, length: 3, style: EditorialInlineStyle(italic: true)),
        ])

        // Clearing bold across all runs keeps italic intact and merges adjacent identical italic runs
        let runs3 = EditorialRichText.updatingAll(runs2, textLength: length) { $0.bold = nil }
        XCTAssertEqual(runs3, [
            EditorialTextRun(location: 8, length: 7, style: EditorialInlineStyle(italic: true)),
        ])

        // Clearing italic too removes all runs (nil)
        let runs4 = EditorialRichText.updatingAll(runs3, textLength: length) { $0.italic = nil }
        XCTAssertNil(runs4)
    }

    func testEditorialRichTextAdjustedPreservesOffsetsAcrossEditsAndEmoji() {
        // "Hi 🌍 world" -> UTF-16 lengths: "Hi " (3), "🌍" (2), " " (1), "world" (5)
        let initial = "Hi 🌍 world"
        let runs = [EditorialTextRun(location: 6, length: 5, style: EditorialInlineStyle(color: 0xCC0000, bold: true))]

        // Prefix insert shifts run right by UTF-16 delta
        let afterInsert = EditorialRichText.adjusted(runs, from: initial, to: "Oh! Hi 🌍 world")
        XCTAssertEqual(afterInsert, [EditorialTextRun(location: 10, length: 5, style: EditorialInlineStyle(color: 0xCC0000, bold: true))])

        // Typing inside a styled word expands it
        let expanded = EditorialRichText.adjusted(runs, from: initial, to: "Hi 🌍 wonderful")
        XCTAssertEqual(expanded?.first?.location, 6)
        XCTAssertEqual(expanded?.first?.length, 9)
        XCTAssertEqual(expanded?.first?.style.bold, true)

        // Inserting with explicit pending typingStyle applies that style only to newly typed chars
        let typed = EditorialRichText.adjusted(nil, from: "Hello ", to: "Hello bold",
                                               insertedStyle: EditorialInlineStyle(bold: true, underline: true))
        XCTAssertEqual(typed, [EditorialTextRun(location: 6, length: 4, style: EditorialInlineStyle(bold: true, underline: true))])

        // Deleting all styled text cleans runs back to nil
        let deleted = EditorialRichText.adjusted(runs, from: initial, to: "Hi 🌍 ")
        XCTAssertNil(deleted)
    }

    func testEditorialRichTextInspectSingleMixedAndCaret() {
        let text = "Normal Bold Both"
        let len = (text as NSString).length
        let runs = [
            EditorialTextRun(location: 7, length: 4, style: EditorialInlineStyle(fontName: "HelveticaNeue", pointSize: 18, bold: true)),
            EditorialTextRun(location: 12, length: 4, style: EditorialInlineStyle(color: 0xAA1122, bold: true, italic: true, underline: true, tracking: 1.5)),
        ]

        // Uniform styled range ("Bold")
        let uniform = EditorialRichText.inspect(range: NSRange(location: 7, length: 4), in: runs, textLength: len,
                                                baseFont: "Georgia", baseSize: 12, baseColor: 0x222222,
                                                baseBold: nil, baseItalic: nil, baseUnderline: nil, baseStrikethrough: nil, baseTracking: 0)
        XCTAssertEqual(uniform.fontName, "HelveticaNeue")
        XCTAssertFalse(uniform.fontMixed)
        XCTAssertEqual(uniform.pointSize, 18)
        XCTAssertFalse(uniform.sizeMixed)
        XCTAssertEqual(uniform.bold, true)
        XCTAssertFalse(uniform.boldMixed)
        XCTAssertEqual(uniform.italic, false)

        // Mixed range spanning "Normal Bold"
        let mixed = EditorialRichText.inspect(range: NSRange(location: 0, length: 11), in: runs, textLength: len,
                                              baseFont: "Georgia", baseSize: 12, baseColor: 0x222222,
                                              baseBold: nil, baseItalic: nil, baseUnderline: nil, baseStrikethrough: nil, baseTracking: 0)
        XCTAssertTrue(mixed.fontMixed)
        XCTAssertNil(mixed.fontName)
        XCTAssertTrue(mixed.sizeMixed)
        XCTAssertNil(mixed.pointSize)
        XCTAssertTrue(mixed.boldMixed)
        XCTAssertNil(mixed.bold)
        XCTAssertFalse(mixed.colorMixed)
        XCTAssertEqual(mixed.color, 0x222222)

        // Caret with pending typingStyle overrides base
        let caret = EditorialRichText.inspect(range: NSRange(location: 2, length: 0), in: runs, textLength: len,
                                              baseFont: "Georgia", baseSize: 12, baseColor: 0x222222,
                                              baseBold: nil, baseItalic: nil, baseUnderline: nil, baseStrikethrough: nil, baseTracking: 0,
                                              typingStyle: EditorialInlineStyle(italic: true, strikethrough: true))
        XCTAssertEqual(caret.italic, true)
        XCTAssertEqual(caret.strikethrough, true)
        XCTAssertFalse(caret.italicMixed)
    }

    func testResolveFontBoldItalicAndStyleToggleShortcutKeys() {
        let bold = EditorialRichText.resolveFont(name: "Georgia", size: 14, bold: true, italic: false)
        XCTAssertTrue(NSFontManager.shared.traits(of: bold.font).contains(.boldFontMask))
        XCTAssertFalse(NSFontManager.shared.traits(of: bold.font).contains(.italicFontMask))

        let boldItalic = EditorialRichText.resolveFont(name: "Georgia", size: 14, bold: true, italic: true)
        let traits = NSFontManager.shared.traits(of: boldItalic.font)
        XCTAssertTrue(traits.contains(.boldFontMask))
        XCTAssertTrue(traits.contains(.italicFontMask))

        let stripped = EditorialRichText.resolveFont(name: "Georgia-Bold", size: 14, bold: false, italic: nil)
        XCTAssertFalse(NSFontManager.shared.traits(of: stripped.font).contains(.boldFontMask))

        XCTAssertEqual(CanvasDeleteShortcut.styleToggleKey("b", modifiers: .command, isRepeat: false), .bold)
        XCTAssertEqual(CanvasDeleteShortcut.styleToggleKey("i", modifiers: .command, isRepeat: false), .italic)
        XCTAssertEqual(CanvasDeleteShortcut.styleToggleKey("u", modifiers: .command, isRepeat: false), .underline)
        XCTAssertNil(CanvasDeleteShortcut.styleToggleKey("b", modifiers: [.command, .shift], isRepeat: false))
        XCTAssertNil(CanvasDeleteShortcut.styleToggleKey("b", modifiers: .command, isRepeat: true))
    }

    func testPageCompositionAndCoverRenderPerRangeInlineRuns() {
        let boxRun = EditorialTextRun(
            location: 6, length: 5,
            style: EditorialInlineStyle(pointSize: 20, color: 0xCC2211, bold: true, italic: true,
                                        underline: true, strikethrough: true, tracking: 2.0)
        )
        let box = PageTextBox(text: "Hello world!", frame: PageRect(x: 0.1, y: 0.1, width: 0.6, height: 0.3), textRuns: [boxRun])
        let page = BookPage(
            layout: .text,
            text: "Start focus end",
            heading: "Title here",
            textBoxes: [box],
            headingRuns: [EditorialTextRun(location: 0, length: 5, style: EditorialInlineStyle(underline: true))],
            storyRuns: [EditorialTextRun(location: 6, length: 5, style: EditorialInlineStyle(bold: true))]
        )
        let cover = BookCover(
            title: "My Trip",
            frontTitleRuns: [EditorialTextRun(location: 3, length: 4, style: EditorialInlineStyle(italic: true))]
        )
        let book = Book(title: "My Trip", pages: [page], cover: cover)

        let renderedBox = PageComposition.boxText(box: box, book: book)
        let normalAttrs = renderedBox.attributes(at: 0, effectiveRange: nil)
        let styledAttrs = renderedBox.attributes(at: 7, effectiveRange: nil)
        let normalFont = normalAttrs[NSAttributedString.Key(kCTFontAttributeName as String)] as? NSFont
        let styledFont = styledAttrs[NSAttributedString.Key(kCTFontAttributeName as String)] as? NSFont
        XCTAssertNotNil(normalFont)
        XCTAssertEqual(styledFont?.pointSize ?? 0, 20, accuracy: 0.01)
        XCTAssertTrue(NSFontManager.shared.traits(of: styledFont!).contains(.boldFontMask))
        XCTAssertEqual(styledAttrs[NSAttributedString.Key(kCTUnderlineStyleAttributeName as String)] as? Int,
                       NSUnderlineStyle.single.rawValue)
        XCTAssertEqual(styledAttrs[.strikethroughStyle] as? Int, NSUnderlineStyle.single.rawValue)
        XCTAssertEqual(styledAttrs[NSAttributedString.Key(kCTKernAttributeName as String)] as? CGFloat ?? 0, 2.0, accuracy: 0.01)

        let composition = PageComposition(page: page, book: book)
        let blocks = composition.storyBlocks(page: page, book: book)
        let titleBlock = blocks.first { $0.role == .title }
        let bodyBlock = blocks.first { $0.role == .body }
        XCTAssertEqual(titleBlock?.text.attribute(NSAttributedString.Key(kCTUnderlineStyleAttributeName as String), at: 1, effectiveRange: nil) as? Int,
                       NSUnderlineStyle.single.rawValue)
        let bodyStyledFont = bodyBlock?.text.attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 7, effectiveRange: nil) as? NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: bodyStyledFont!).contains(.boldFontMask))

        let coverGeo = BookCoverGeometry(book: book, front: true)
        let coverFont = coverGeo.title.attribute(NSAttributedString.Key(kCTFontAttributeName as String), at: 4, effectiveRange: nil) as? NSFont
        XCTAssertTrue(NSFontManager.shared.traits(of: coverFont!).contains(.italicFontMask))
    }

    func testRichTextRunsJSONCompatibilityAndCMYKConversion() throws {
        // Plain book omits run keys for clean backward compatibility.
        let plain = Book(title: "Plain", pages: [BookPage(layout: .text, text: "Hi", heading: "Head",
                                                          textBoxes: [PageTextBox(text: "Box", frame: PageRect(x: 0.1, y: 0.1, width: 0.4, height: 0.2))])],
                         cover: BookCover(title: "Cover"))
        let plainJSON = String(data: try JSONEncoder().encode(plain), encoding: .utf8)!
        XCTAssertFalse(plainJSON.contains("textRuns"))
        XCTAssertFalse(plainJSON.contains("headingRuns"))
        XCTAssertFalse(plainJSON.contains("storyRuns"))
        XCTAssertFalse(plainJSON.contains("frontTitleRuns"))

        // Styled book round-trips all run fields losslessly.
        let run = EditorialTextRun(location: 0, length: 2, style: EditorialInlineStyle(color: 0xD9381E, bold: true, tracking: 1.25))
        let styled = Book(
            title: "Styled",
            pages: [BookPage(layout: .text, text: "Hi there", heading: "Head",
                             textBoxes: [PageTextBox(text: "Box", frame: PageRect(x: 0.1, y: 0.1, width: 0.4, height: 0.2), textRuns: [run])],
                             headingRuns: [run], storyRuns: [run])],
            cover: BookCover(title: "Cover", frontTitleRuns: [run])
        )
        let decoded = try JSONDecoder().decode(Book.self, from: JSONEncoder().encode(styled))
        XCTAssertEqual(decoded.pages[0].textBoxes?[0].textRuns, [run])
        XCTAssertEqual(decoded.pages[0].headingRuns, [run])
        XCTAssertEqual(decoded.pages[0].storyRuns, [run])
        XCTAssertEqual(decoded.cover?.frontTitleRuns, [run])

        // Inline run colors convert to CMYK inside PrintColor.$converter.withValue without leaking sRGB.
        let iccURL = URL(fileURLWithPath: "/System/Library/ColorSync/Profiles/Generic CMYK Profile.icc")
        let converter = try PrintColor.converter(for: Data(contentsOf: iccURL))
        let cmykColor: Any? = PrintColor.$converter.withValue(converter) {
            let rendered = PageComposition.boxText(box: styled.pages[0].textBoxes![0], book: styled)
            return rendered.attribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), at: 0, effectiveRange: nil)
        }
        let cg = try XCTUnwrap(cmykColor) as! CGColor
        XCTAssertEqual(cg.colorSpace?.model, .cmyk)
    }

    @MainActor
    func testInlineTextEditUndoRestoresRunsAlongsideText() {
        let initialRun = [EditorialTextRun(location: 0, length: 4, style: EditorialInlineStyle(bold: true))]
        let editedRun = [EditorialTextRun(location: 0, length: 5, style: EditorialInlineStyle(italic: true))]
        let box = PageTextBox(text: "Bold", frame: PageRect(x: 0.1, y: 0.1, width: 0.5, height: 0.2), textRuns: initialRun)
        let page = BookPage(layout: .text, text: "Story", textBoxes: [box], storyRuns: initialRun)
        var book = Book(title: "Undo Runs", pages: [page])
        let binding = Binding(get: { book }, set: { book = $0 })
        let undo = UndoManager()
        let target = EditorUndo()

        book.pages[0].textBoxes?[0].text = "After"
        book.pages[0].textBoxes?[0].textRuns = editedRun
        target.registerTextEdit(undo, binding: binding, bookID: book.id,
                                target: .box(pageID: page.id, boxID: box.id),
                                previous: "Bold", previousRuns: initialRun, name: "Edit Text")
        undo.undo()
        XCTAssertEqual(book.pages[0].textBoxes?[0].text, "Bold")
        XCTAssertEqual(book.pages[0].textBoxes?[0].textRuns, initialRun)
        undo.redo()
        XCTAssertEqual(book.pages[0].textBoxes?[0].text, "After")
        XCTAssertEqual(book.pages[0].textBoxes?[0].textRuns, editedRun)
    }
}

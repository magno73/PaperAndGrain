import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension EditorView {
    func pageEditorialText(_ role: PageComposition.TextRole, on pageID: UUID) -> Binding<String> {
        Binding(
            get: {
                guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return "" }
                return role == .title ? leaf.heading ?? "" : leaf.text
            },
            set: { value in
                guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
                if role == .title { book.pages[index].heading = value.isEmpty ? nil : value }
                else { book.pages[index].text = value }
            }
        )
    }

    func movePageText(_ role: PageComposition.TextRole, on pageID: UUID, to frame: PageRect) {
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        let leaf = book.pages[index]
        let composition = pageComposition(leaf)
        let current = composition.storyBlocks(page: leaf, book: book)
        let backings = composition.storyBackgroundFrames(page: leaf, blocks: current)
        editPages(tr("Move or Resize Text")) { pages in
            pages[index].freezeStoryBackdrop(backings, in: composition.bounds)
            for block in current where !block.frame.isEmpty {
                let original = PageRect(block.frame, in: composition.bounds).clamped
                if block.role == .title && pages[index].titleFrame == nil { pages[index].titleFrame = original }
                if block.role == .body && pages[index].storyFrame == nil { pages[index].storyFrame = original }
            }
            if role == .title { pages[index].titleFrame = frame.clamped }
            else { pages[index].storyFrame = frame.clamped }
        }
    }

    func moveStoryGroup(on pageID: UUID, by translation: CGSize) {
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        let leaf = book.pages[index]
        let composition = pageComposition(leaf)
        let blocks = composition.storyBlocks(page: leaf, book: book)
        let backings = composition.storyBackgroundFrames(page: leaf, blocks: blocks)
        editPages(tr("Move Story Group", key: "canvas.move_story_group")) { pages in
            pages[index].moveStoryGroup(by: translation, blocks: blocks, backdrops: backings, in: composition.bounds)
        }
    }

    func applyPageArrangement(_ arrangement: PageArrangement?, to pageID: UUID) {
        finishCrop()
        endInlineTextEditing()
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        editPages(tr("Change Page Template")) { pages in
            let wasSpread = pages[index].effectiveLayout == .fullSpread
            pages[index].arrangement = arrangement
            // A map's settings belong to a map page; a saved text page with them would read back as a map.
            if arrangement?.isMap != true { pages[index].map = nil }
            if let arrangement {
                pages[index].layout = arrangement.layout
                pages[index].photoPlacements = Self.photoCrops(from: pages[index].photoPlacements)
            } else if wasSpread || pages[index].layout != .gallery {
                // Automatic now means the gallery; fixed layouts cover text and mixed pages.
                pages[index].layout = .gallery
            }
        }
        if let selection = canvasPhotoSelection, selection.pageID == pageID,
           !pageComposition(book.pages[index]).photos.contains(where: { $0.id == selection.photoID }) {
            canvasPhotoSelection = nil
            selectedPhoto = nil
        }
    }

    func insert(_ layout: PageLayout, at position: Int? = nil) {
        insert(arrangement: nil, layout: layout, at: position)
    }

    /// New pages carry a page template; nil is the automatic gallery.
    func insert(arrangement: PageArrangement?, layout: PageLayout = .gallery, at position: Int? = nil) {
        let previousSelection = selection
        var newPage = BookPage(layout: arrangement?.layout ?? layout)
        newPage.arrangement = arrangement
        let insertionIndex = position ?? index.map { $0 + 1 } ?? book.pages.endIndex
        editPages(tr("Insert Page")) { $0.insert(newPage, at: insertionIndex) }
        if let previousSelection, let undoManager {
            undoTarget.registerSelection(undoManager, binding: $selection, book: $book, bookID: book.id,
                                         restoring: previousSelection, then: newPage.id)
        }
        select(newPage)
        inspector = .page
    }

    func insertTitlePage() {
        let previousSelection = selection
        var titlePage = BookPage(layout: .text, heading: book.title)
        titlePage.arrangement = .textOnly
        editPages(tr("Insert Title Page")) { $0.insert(titlePage, at: 0) }
        if let previousSelection, let undoManager {
            undoTarget.registerSelection(undoManager, binding: $selection, book: $book, bookID: book.id,
                                         restoring: previousSelection, then: titlePage.id)
        }
        select(titlePage)
        inspector = .page
    }

    func insertPageHeading() {
        guard let leaf = page, let index else { return }
        let object = EditorialObject.page(leaf.id, .title)
        let composition = pageComposition(leaf)
        if !composition.storyBlocks(page: leaf, book: book).contains(where: { $0.role == .title }) {
            let safe = composition.story ?? composition.bounds.insetBy(dx: book.contentInsetPoints, dy: book.contentInsetPoints)
            let frame = CGRect(x: safe.minX, y: safe.minY, width: safe.width,
                               height: min(safe.height, max(44, composition.bounds.height * 0.16)))
            editPages(tr("Insert Heading")) { pages in
                pages[index].titleFrame = PageRect(frame, in: composition.bounds).clamped
            }
        }
        beginEditorialEditing(object, on: book.pages[index])
    }

    func insertTextBox() {
        guard let page else { return }
        let inset = book.contentInsetPoints
        let bounds = pageComposition(page).bounds
        let safe = bounds.insetBy(dx: inset, dy: inset)
        let width = min(safe.width, book.format.pageSize.width * 0.62)
        let height = min(safe.height, bounds.height * 0.19)
        let count = page.textBoxes?.count ?? 0
        let offset = CGFloat(count % 4) * 16
        let x = min(safe.maxX - width, safe.minX + offset)
        let y = max(safe.minY, safe.maxY - height - offset)
        let box = PageTextBox(frame: PageRect(CGRect(x: x, y: y, width: width, height: height), in: bounds))
        changeTextBoxes(on: page.id, name: tr("Insert Text Box")) { $0.append(box) }
        autoGrowingBoxes.insert(box.id)
        beginInlineBoxEditing(box.id, in: page)
    }

    func changeTextBoxes(on pageID: UUID, name: String, change: (inout [PageTextBox]) -> Void) {
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        editPages(name) { pages in
            var boxes = pages[index].textBoxes ?? []
            change(&boxes)
            pages[index].textBoxes = boxes.isEmpty ? nil : boxes
        }
    }

    func textInBox(_ id: UUID, on pageID: UUID) -> Binding<String> {
        Binding(
            get: { book.pages.first { $0.id == pageID }?.textBoxes?.first { $0.id == id }?.text ?? "" },
            set: { value in
                guard let index = book.pages.firstIndex(where: { $0.id == pageID }),
                      let boxIndex = book.pages[index].textBoxes?.firstIndex(where: { $0.id == id }) else { return }
                book.pages[index].textBoxes?[boxIndex].text = value
            }
        )
    }

    func updateTextBoxFrame(_ id: UUID, on pageID: UUID, to frame: PageRect, heightChanged: Bool = false) {
        if heightChanged { autoGrowingBoxes.remove(id) }
        changeTextBoxes(on: pageID, name: tr("Move or Resize Text Box")) { boxes in
            guard let index = boxes.firstIndex(where: { $0.id == id }) else { return }
            boxes[index].frame = frame.clamped
        }
    }

    /// Keynote-style vertical auto-grow while typing in a newly inserted box until manually resized.
    func autoGrowTextBox(_ id: UUID, on pageID: UUID, requiredContentHeight: CGFloat, bounds: CGRect) {
        guard autoGrowingBoxes.contains(id),
              let pageIndex = book.pages.firstIndex(where: { $0.id == pageID }),
              let boxIndex = book.pages[pageIndex].textBoxes?.firstIndex(where: { $0.id == id }),
              let box = book.pages[pageIndex].textBoxes?[boxIndex],
              bounds.height > 0 else { return }
        let current = box.frame.rect(in: bounds)
        let needed = requiredContentHeight + 2 * box.textInsetPoints + 4
        guard needed > current.height + 1 else { return }
        let maxHeight = max(current.height, bounds.maxY - current.minY)
        let nextHeight = min(maxHeight, needed)
        guard nextHeight > current.height + 0.5 else { return }
        let grown = CGRect(x: current.minX, y: current.minY, width: current.width, height: nextHeight)
        book.pages[pageIndex].textBoxes?[boxIndex].frame = PageRect(grown, in: bounds).clamped
    }

    /// Expands an overflowing text box vertically (up to the page bottom edge) in one undo step.
    func fitTextBoxToContent(_ id: UUID, on pageID: UUID) {
        guard let leaf = book.pages.first(where: { $0.id == pageID }),
              let box = leaf.textBoxes?.first(where: { $0.id == id }) else { return }
        let bounds = pageComposition(leaf).bounds
        let current = box.frame.rect(in: bounds)
        let innerWidth = max(1, current.width - 2 * box.textInsetPoints)
        let needed = EditorialTypesetter.requiredHeight(PageComposition.boxText(box: box, book: book), width: innerWidth)
            + 2 * box.textInsetPoints + 4
        let available = max(current.height, bounds.maxY - current.minY)
        let expanded = CGRect(x: current.minX, y: current.minY, width: current.width, height: min(available, max(current.height, needed)))
        guard expanded.height > current.height + 0.5 else { return }
        autoGrowingBoxes.remove(id)
        changeTextBoxes(on: pageID, name: tr("Fit Text Box")) { boxes in
            guard let index = boxes.firstIndex(where: { $0.id == id }) else { return }
            boxes[index].frame = PageRect(expanded, in: bounds).clamped
        }
    }

    func fitEditorialBlockToContent(_ role: PageComposition.TextRole, on pageID: UUID) {
        guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return }
        let composition = pageComposition(leaf)
        guard let block = composition.storyBlocks(page: leaf, book: book).first(where: { $0.role == role }) else { return }
        let needed = EditorialTypesetter.requiredHeight(block.text, width: max(1, block.frame.width)) + 4
        let available = max(block.frame.height, composition.bounds.maxY - block.frame.minY)
        let expanded = CGRect(x: block.frame.minX, y: block.frame.minY, width: block.frame.width,
                              height: min(available, max(block.frame.height, needed)))
        guard expanded.height > block.frame.height + 0.5 else { return }
        movePageText(role, on: pageID, to: PageRect(expanded, in: composition.bounds))
    }

    func fitCoverTextToContent(_ side: CoverSide) {
        let geometry = BookCoverGeometry(book: book, front: side == .front)
        guard let frame = geometry.titleFrame else { return }
        let needed = EditorialTypesetter.requiredHeight(geometry.title, width: max(1, frame.width)) + 4
        let available = max(frame.height, geometry.bounds.maxY - frame.minY)
        let expanded = CGRect(x: frame.minX, y: frame.minY, width: frame.width,
                              height: min(available, max(frame.height, needed)))
        guard expanded.height > frame.height + 0.5 else { return }
        moveCoverText(side, to: PageRect(expanded, in: geometry.bounds))
    }
}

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
                if role == .title {
                    let old = book.pages[index].heading ?? ""
                    book.pages[index].heading = value.isEmpty ? nil : value
                    book.pages[index].headingRuns = EditorialRichText.adjusted(book.pages[index].headingRuns, from: old, to: value)
                } else {
                    let old = book.pages[index].text
                    book.pages[index].text = value
                    book.pages[index].storyRuns = EditorialRichText.adjusted(book.pages[index].storyRuns, from: old, to: value)
                }
            }
        )
    }

    func pageEditorialRuns(_ role: PageComposition.TextRole, on pageID: UUID) -> Binding<[EditorialTextRun]?> {
        Binding(
            get: {
                guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return nil }
                return role == .title ? leaf.headingRuns : leaf.storyRuns
            },
            set: { value in
                guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
                if role == .title { book.pages[index].headingRuns = value }
                else { book.pages[index].storyRuns = value }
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

    func resizeStoryGroup(on pageID: UUID, from original: CGRect, to destination: CGRect) {
        guard let index = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
        let leaf = book.pages[index]
        let composition = pageComposition(leaf)
        let blocks = composition.storyBlocks(page: leaf, book: book)
        let backings = composition.storyBackgroundFrames(page: leaf, blocks: blocks)
        editPages(tr("Resize Story Box")) { pages in
            pages[index].resizeStoryGroup(from: original, to: destination, blocks: blocks, backdrops: backings,
                                          in: composition.bounds)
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
                let old = book.pages[index].textBoxes?[boxIndex].text ?? ""
                let existing = book.pages[index].textBoxes?[boxIndex].textRuns
                book.pages[index].textBoxes?[boxIndex].text = value
                book.pages[index].textBoxes?[boxIndex].textRuns = EditorialRichText.adjusted(existing, from: old, to: value)
            }
        )
    }

    func boxTextRuns(_ id: UUID, on pageID: UUID) -> Binding<[EditorialTextRun]?> {
        Binding(
            get: { book.pages.first { $0.id == pageID }?.textBoxes?.first { $0.id == id }?.textRuns },
            set: { value in
                guard let index = book.pages.firstIndex(where: { $0.id == pageID }),
                      let boxIndex = book.pages[index].textBoxes?.firstIndex(where: { $0.id == id }) else { return }
                book.pages[index].textBoxes?[boxIndex].textRuns = value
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

    // MARK: Rich text inline formatting

    /// Resolves base typography parameters for a text target so `EditorialRichText.inspect` matches rendering 1:1.
    private func baseTypography(for target: TextEditSession.Target) -> (
        font: String, size: Double, color: UInt32, style: EditorialTextStyle, tracking: Double
    )? {
        let editorial = book.editorialStyle
        switch target {
        case let .box(pageID, boxID):
            guard let box = book.pages.first(where: { $0.id == pageID })?.textBoxes?.first(where: { $0.id == boxID })
            else { return nil }
            let override = book.bodyStyle(for: box)
            let size = override.normalizedSize ?? editorial.bodySize
            let font = override.fontName.flatMap { NSFont(name: $0, size: size)?.fontName } ?? editorial.bodyFont
            return (font, size, override.color ?? editorial.ink, override, override.normalizedTracking ?? 0)
        case let .heading(pageID):
            guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return nil }
            let mixed = leaf.effectiveLayout == .mixed
            let overPhoto = leaf.arrangement == .textOverPhoto
            let override = book.titleStyle(for: leaf)
            let size = override.normalizedSize ?? (editorial.titleSize * (mixed ? editorial.mixedTitleScale : 1))
            let font = override.fontName.flatMap { NSFont(name: $0, size: size)?.fontName } ?? editorial.titleFont
            let defaultTracking = editorial.titleTracking * (mixed ? editorial.mixedTitleScale : 1)
            let defaultColor = overPhoto ? editorial.overlayTitleInk : editorial.titleInk
            return (font, size, override.color ?? defaultColor, override, override.normalizedTracking ?? defaultTracking)
        case let .story(pageID):
            guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return nil }
            let overPhoto = leaf.arrangement == .textOverPhoto
            let override = book.bodyStyle(for: leaf)
            let size = override.normalizedSize ?? editorial.bodySize
            let font = override.fontName.flatMap { NSFont(name: $0, size: size)?.fontName } ?? editorial.bodyFont
            let defaultColor = overPhoto ? editorial.overlayInk : editorial.ink
            return (font, size, override.color ?? defaultColor, override, override.normalizedTracking ?? 0)
        case let .cover(side):
            let front = side == .front
            let override = book.coverTextStyle(front: front)
            let style = front && book.template != nil ? editorial.coverStyle : editorial
            let defaultSize = front && book.template != nil ? style.titleSize : style.bodySize
            let defaultFont = front && book.template != nil ? style.titleFont : style.bodyFont
            let defaultColor = front && book.template != nil ? style.titleInk : style.ink
            let defaultTracking = front && book.template != nil ? style.titleTracking : 0
            let size = override.normalizedSize ?? defaultSize
            let font = override.fontName.flatMap { NSFont(name: $0, size: size)?.fontName } ?? defaultFont
            return (font, size, override.color ?? defaultColor, override, override.normalizedTracking ?? defaultTracking)
        case .caption:
            return nil
        }
    }

    func setRuns(_ runs: [EditorialTextRun]?, for target: TextEditSession.Target) {
        switch target {
        case let .box(pageID, boxID):
            guard let pageIndex = book.pages.firstIndex(where: { $0.id == pageID }),
                  let boxIndex = book.pages[pageIndex].textBoxes?.firstIndex(where: { $0.id == boxID }) else { return }
            book.pages[pageIndex].textBoxes?[boxIndex].textRuns = runs
        case let .heading(pageID):
            guard let pageIndex = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
            book.pages[pageIndex].headingRuns = runs
        case let .story(pageID):
            guard let pageIndex = book.pages.firstIndex(where: { $0.id == pageID }) else { return }
            book.pages[pageIndex].storyRuns = runs
        case let .cover(side):
            changeCover {
                if side == .front { $0.frontTitleRuns = runs } else { $0.backTextRuns = runs }
            }
        case .caption:
            break
        }
    }

    func selectionFormat(for target: TextEditSession.Target) -> EditorialRichText.SelectionFormat? {
        guard inlineTextState.isEditing(target),
              let content = currentTextAndRuns(for: target),
              let base = baseTypography(for: target) else { return nil }
        return EditorialRichText.inspect(
            range: inlineTextState.selectedRange,
            in: content.runs,
            textLength: (content.text as NSString).length,
            baseFont: base.font,
            baseSize: base.size,
            baseColor: base.color,
            baseBold: base.style.bold,
            baseItalic: base.style.italic,
            baseUnderline: base.style.underline,
            baseStrikethrough: base.style.strikethrough,
            baseTracking: base.tracking,
            typingStyle: inlineTextState.typingStyle
        )
    }

    /// Applies an inline character-style mutation to the selected range, or to the caret's typing attributes.
    func applyInlineStyle(for target: TextEditSession.Target, _ mutate: (inout EditorialInlineStyle) -> Void) {
        guard inlineTextState.isEditing(target),
              let content = currentTextAndRuns(for: target) else { return }
        let range = inlineTextState.selectedRange
        if range.length > 0 {
            let next = EditorialRichText.applying(mutate, to: range, in: content.runs,
                                                  textLength: (content.text as NSString).length)
            setRuns(next, for: target)
        } else {
            var style = inlineTextState.typingStyle ?? {
                let textLen = (content.text as NSString).length
                let runs = EditorialRichText.normalized(content.runs, textLength: textLen) ?? []
                if range.location > 0,
                   let prev = runs.first(where: { $0.location < range.location && $0.end >= range.location }) {
                    return prev.style
                }
                return EditorialInlineStyle()
            }()
            mutate(&style)
            inlineTextState.typingStyle = style
        }
    }

    func toggleInlineStyle(_ toggle: InlineStyleToggle, for target: TextEditSession.Target) {
        guard let format = selectionFormat(for: target) else { return }
        applyInlineStyle(for: target) { style in
            switch toggle {
            case .bold:
                style.bold = !(format.bold ?? false)
            case .italic:
                style.italic = !(format.italic ?? false)
            case .underline:
                style.underline = !(format.underline ?? false)
            case .strikethrough:
                style.strikethrough = !(format.strikethrough ?? false)
            }
        }
    }

    func inlineFormatAdapter(for target: TextEditSession.Target) -> InlineFormatAdapter? {
        guard inlineTextState.isEditing(target),
              let format = selectionFormat(for: target) else { return nil }
        return InlineFormatAdapter(
            hasSelection: inlineTextState.hasSelection,
            format: format,
            apply: { [self] mutation in
                applyInlineStyle(for: target, mutation)
            },
            resetSelection: { [self] in
                applyInlineStyle(for: target) { $0 = EditorialInlineStyle() }
            },
            restoreFocus: { [self] in
                inlineTextState.restoreFocus()
            }
        )
    }

    /// Clears matching inline run overrides when the user changes a block-level property on an unselected-text object.
    func clearInlineRuns(for target: TextEditSession.Target, _ mutate: (inout EditorialInlineStyle) -> Void) {
        guard let content = currentTextAndRuns(for: target), let runs = content.runs, !runs.isEmpty else { return }
        let next = EditorialRichText.updatingAll(runs, textLength: (content.text as NSString).length, mutate)
        guard next != runs else { return }
        setRuns(next, for: target)
        if textEditSession == nil, let undoManager {
            undoTarget.registerTextEdit(undoManager, binding: $book, bookID: book.id, target: target,
                                        previous: content.text, previousRuns: runs,
                                        name: tr("Change Typography"))
        }
    }

    /// Toggles Bold, Italic, or Underline via ⌘B/⌘I/⌘U when a text object is selected on the canvas (outside inline edit).
    func toggleSelectedTextStyle(_ toggle: InlineStyleToggle) -> Bool {
        guard let selection = selectedText else { return false }
        let binding: Binding<EditorialTextStyle?>
        let target: TextEditSession.Target
        switch selection {
        case let .box(pageID, boxID):
            binding = boxTextStyle(boxID, on: pageID)
            target = .box(pageID: pageID, boxID: boxID)
        case let .heading(pageID):
            binding = pageTextStyle(\.title, on: pageID)
            target = .heading(pageID: pageID)
        case let .story(pageID):
            binding = pageTextStyle(\.body, on: pageID)
            target = .story(pageID: pageID)
        case let .cover(side):
            binding = coverTextStyle(side == .front ? \.title : \.body)
            target = .cover(side)
        case .storyGroup:
            return false
        }
        guard let base = baseTypography(for: target) else { return false }
        var style = binding.wrappedValue ?? EditorialTextStyle()
        switch toggle {
        case .bold:
            let current = base.style.bold ?? EditorialRichText.fontTraits(of: base.font).bold
            style.bold = !current
            clearInlineRuns(for: target) { $0.bold = nil }
        case .italic:
            let current = base.style.italic ?? EditorialRichText.fontTraits(of: base.font).italic
            style.italic = !current
            clearInlineRuns(for: target) { $0.italic = nil }
        case .underline:
            let current = base.style.underline ?? false
            style.underline = current ? nil : true
            clearInlineRuns(for: target) { $0.underline = nil }
        case .strikethrough:
            let current = base.style.strikethrough ?? false
            style.strikethrough = current ? nil : true
            clearInlineRuns(for: target) { $0.strikethrough = nil }
        }
        binding.wrappedValue = style == EditorialTextStyle() ? nil : style
        return true
    }
}

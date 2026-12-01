import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension EditorView {
    func isCanvasControl(_ point: CGPoint) -> Bool {
        EditorDropTarget.canvasControls.contains { dropFrames[$0]?.contains(point) == true }
    }

    func selectObject(at point: CGPoint, modifiers: NSEvent.ModifierFlags = []) {
        guard browsingSpread == nil else { return }
        // Buttons floating over the page act on the selection; they must not clear it.
        guard !isCanvasControl(point) else { return }
        // While a map is framed, a click on it belongs to the framing; anywhere else ends it.
        if mapAdjust != nil {
            if isOnAdjustedMap(point) { return }
            endMapAdjust()
        }
        let insideCanvas = dropFrames[.canvasViewport]?.contains(point) == true
        guard insideCanvas else {
            if let leaf = navigatorPage(at: point) {
                selectNavigatorPage(leaf)
            } else if showsTray, let id = libraryHitFrames.frames.photo(at: point) {
                selectLibraryPhoto(id)
            }
            return
        }
        editorInput.target = .canvas
        if let coverSide {
            switch canvasTarget(at: point, on: .cover(front: coverSide == .front)) {
            case let .photo(id): selectCoverPhoto(id)
            case .coverText:
                if editingEditorial != .cover(coverSide) { selectEditorial(.cover(coverSide)) }
            case .crop: break
            default: clearCanvasSelection()
            }
            return
        }
        for surface in canvasHits.maps.keys {
            guard case let .canvasPage(id) = surface, let target = canvasTarget(at: point, on: surface),
                  let leaf = id == page?.id ? page : book.pages.first(where: { $0.id == id }) else { continue }
            // ⇧ or ⌘ adds an object to the selection or takes it out; on blank paper it changes nothing.
            // On the text being typed the click belongs to the text (⇧-click extends a text selection).
            if CanvasDeleteShortcut.extendsSelection(modifiers) {
                if isBeingTyped(target, on: id) { return }
                if layer(for: target) != nil {
                    endInlineTextEditing()
                    toggleSelection(target, on: leaf)
                }
                return
            }
            switch target {
            case let .photo(photoID): selectCanvasPhoto(photoID, in: leaf)
            case let .caption(photoID):
                // A caption selects its photo; a click inside the caption being typed keeps typing.
                if editingEditorial != .caption(page: id, photo: photoID) { selectCanvasPhoto(photoID, in: leaf) }
            case let .textBox(boxID):
                if inlineEditingBox != boxID { selectTextBox(boxID, in: leaf) }
            case let .story(role):
                let object = EditorialObject.page(id, role)
                if editingEditorial != object { selectEditorial(object, on: leaf) }
            case .storyGroup: selectEditorial(.storyGroup(id), on: leaf)
            case .paper:
                select(leaf)
                clearCanvasSelection()
            case .coverText, .crop: break
            }
            return
        }
        clearCanvasSelection()
    }

    func canvasTarget(at point: CGPoint, on surface: EditorDropTarget) -> CanvasHitMap.Target? {
        guard let frame = dropFrames[surface] else { return nil }
        return canvasHits.maps[surface]?.target(at: point, in: frame)
    }

    func resignTextFocus() {
        writing = false
        writingBox = false
        headingFocused = false
        searchingPhotos = false
        if let responder = NSApp.keyWindow?.firstResponder,
           responder is NSText || responder is NSTextField {
            NSApp.keyWindow?.makeFirstResponder(nil)
        }
    }

    func clearCanvasSelection() {
        if canvasGroup != CanvasGroupSelection() { canvasGroup = CanvasGroupSelection() }
        finishCrop()
        endInlineTextEditing()
        selectedPhoto = nil
        canvasPhotoSelection = nil
        selectedBox = nil
        selectedEditorial = nil
        resignTextFocus()
        filmScope = .book
    }

    func deselectCanvas() -> Bool {
        guard browsingSpread == nil else { return false }
        if mapAdjust != nil {
            endMapAdjust()
            return true
        }
        guard editorInput.target == .canvas else { return false }
        if cropSession != nil {
            cropSession = nil
            return true
        }
        if inlineEditingBox != nil || editingEditorial != nil {
            endInlineTextEditing()
            return true
        }
        guard selectedPhoto != nil || selectedBox != nil || selectedEditorial != nil || canvasGroup.isActive
        else { return false }
        clearCanvasSelection()
        return true
    }

    func activateCanvas(_ select: () -> Void) {
        editorInput.target = .canvas
        select()
    }

    func nudgeFromKeyboard(_ offset: CGSize, selecting: () -> Void) -> Bool {
        activateCanvas(selecting)
        return nudgeCanvasSelection(offset)
    }

    func nudgeCanvasSelection(_ offset: CGSize) -> Bool {
        guard editorInput.target == .canvas, cropSession == nil, inlineEditingBox == nil, editingEditorial == nil
        else { return false }
        if let side = coverSide, let selection = canvasPhotoSelection,
           selection.surface == .cover(front: side == .front),
           let map = canvasHits.maps[selection.surface],
           let frame = map.regions.last(where: { $0.target == .photo(selection.photoID) })?.frame {
            let limits = CanvasPhotoGeometry.movementBounds(for: frame.size, in: map.bounds)
            let moved = CanvasPhotoGeometry.moved(frame, by: offset, within: limits)
            if moved != frame {
                changeCoverPhotoPlacement(side, name: tr("Move Cover Photo")) {
                    $0.frame = PageRect(moved, in: map.bounds).photoClamped
                }
            }
            return true
        }
        if let coverSide, selectedEditorial == .cover(coverSide),
           let map = canvasHits.maps[.cover(front: coverSide == .front)],
           let frame = map.regions.last(where: { $0.target == .coverText })?.frame {
            let moved = CanvasPhotoGeometry.moved(frame, by: offset, within: map.bounds)
            if moved != frame { moveCoverText(coverSide, to: PageRect(moved, in: map.bounds)) }
            return true
        }
        guard let page, let map = canvasHits.maps[.canvasPage(page.id)] else { return false }
        if canvasGroup.isActive, canvasGroup.pageID == page.id {
            moveGroup(by: offset, on: page.id)
            return true
        }
        if selectedEditorial == .storyGroup(page.id) {
            moveStoryGroup(on: page.id, by: offset)
            return true
        }
        if let selectedBox, let frame = map.regions.last(where: { $0.target == .textBox(selectedBox) })?.frame {
            let moved = CanvasPhotoGeometry.moved(frame, by: offset, within: map.bounds)
            if moved != frame { updateTextBoxFrame(selectedBox, on: page.id, to: PageRect(moved, in: map.bounds)) }
            return true
        }
        if case let .page(id, role)? = selectedEditorial, id == page.id,
           let frame = map.regions.last(where: { $0.target == .story(role) })?.frame {
            let moved = CanvasPhotoGeometry.moved(frame, by: offset, within: map.bounds)
            if moved != frame { movePageText(role, on: page.id, to: PageRect(moved, in: map.bounds)) }
            return true
        }
        if let selection = canvasPhotoSelection, selection.pageID == page.id,
           let frame = map.regions.last(where: { $0.target == .photo(selection.photoID) })?.frame {
            let limits = CanvasPhotoGeometry.movementBounds(for: frame.size, in: map.bounds)
            let moved = CanvasPhotoGeometry.moved(frame, by: offset, within: limits)
            if moved != frame { updatePhotoFrame(selection.photoID, in: page, to: PageRect(moved, in: map.bounds)) }
            return true
        }
        return false
    }

    func selectCanvasPhoto(_ id: UUID, in leaf: BookPage) {
        if cropSession?.surface != .canvasPage(leaf.id) || cropSession?.photoID != id { finishCrop() }
        endInlineTextEditing()
        resignTextFocus()
        select(leaf)
        canvasGroup = CanvasGroupSelection()
        selectedBox = nil
        selectedEditorial = nil
        selectedPhoto = id
        canvasPhotoSelection = CanvasPhotoSelection(surface: .canvasPage(leaf.id), photoID: id)
        if inspector == .film {
            showsPhotoFilmSection = true
            inspector = .photo
        }
    }

    func selectTextBox(_ id: UUID, in leaf: BookPage) {
        finishCrop()
        if inlineEditingBox != id {
            endInlineTextEditing()
            resignTextFocus()
        }
        select(leaf)
        canvasGroup = CanvasGroupSelection()
        selectedBox = id
        selectedEditorial = nil
        canvasPhotoSelection = nil
        selectedPhoto = nil
        inspector = .text
    }

    func beginInlineBoxEditing(_ id: UUID, in leaf: BookPage, at point: CGPoint? = nil) {
        selectTextBox(id, in: leaf)
        writing = false
        writingBox = false
        let box = book.pages.first { $0.id == leaf.id }?.textBoxes?.first { $0.id == id }
        let target = TextEditSession.Target.box(pageID: leaf.id, boxID: id)
        textEditSession = TextEditSession(target: target, initialText: box?.text ?? "", initialRuns: box?.textRuns)
        inlineTextState.begin(target)
        inlineEditClickPoint = point
        inlineEditingBox = id
    }

    func beginEditorialEditing(_ object: EditorialObject, on leaf: BookPage? = nil, at point: CGPoint? = nil) {
        selectEditorial(object, on: leaf)
        let target: TextEditSession.Target
        switch object {
        case let .page(pageID, role):
            let current = book.pages.first { $0.id == pageID }
            target = role == .title ? .heading(pageID: pageID) : .story(pageID: pageID)
            let initial = role == .title ? (current?.heading ?? "") : (current?.text ?? "")
            let runs = role == .title ? current?.headingRuns : current?.storyRuns
            textEditSession = TextEditSession(target: target, initialText: initial, initialRuns: runs)
        case let .cover(side):
            target = .cover(side)
            let initial = side == .front ? (book.cover?.title ?? book.title) : (book.cover?.backText ?? "")
            let runs = side == .front ? book.cover?.frontTitleRuns : book.cover?.backTextRuns
            textEditSession = TextEditSession(target: target, initialText: initial, initialRuns: runs)
        case let .caption(_, photoID):
            target = .caption(photoID: photoID)
            textEditSession = TextEditSession(target: target,
                                              initialText: indexedPhoto(photoID)?.caption ?? "",
                                              initialRuns: nil)
        case .storyGroup:
            return
        }
        inlineTextState.begin(target)
        inlineEditClickPoint = point
        editingEditorial = object
    }

    func beginTextEditingFromKeyboard() -> Bool {
        guard editorInput.target == .canvas, cropSession == nil, browsingSpread == nil, mapAdjust == nil,
              !isTypingText else { return false }
        if let coverSide, selectedEditorial == .cover(coverSide) {
            beginEditorialEditing(.cover(coverSide))
            return true
        }
        guard let page else { return false }
        if let selectedBox, page.textBoxes?.contains(where: { $0.id == selectedBox }) == true {
            beginInlineBoxEditing(selectedBox, in: page)
            return true
        }
        switch selectedEditorial {
        case let .page(id, role)? where id == page.id:
            beginEditorialEditing(.page(id, role), on: page)
            return true
        case let .storyGroup(id)? where id == page.id:
            let blocks = pageComposition(page).storyBlocks(page: page, book: book)
            if let target = blocks.first(where: { $0.role == .body }) ?? blocks.first {
                beginEditorialEditing(.page(id, target.role), on: page)
                return true
            }
            return false
        default:
            return false
        }
    }

    func currentTextAndRuns(for target: TextEditSession.Target) -> (text: String, runs: [EditorialTextRun]?)? {
        switch target {
        case let .box(pageID, boxID):
            guard let box = book.pages.first(where: { $0.id == pageID })?.textBoxes?.first(where: { $0.id == boxID })
            else { return nil }
            return (box.text, box.textRuns)
        case let .heading(pageID):
            guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return nil }
            return (leaf.heading ?? "", leaf.headingRuns)
        case let .story(pageID):
            guard let leaf = book.pages.first(where: { $0.id == pageID }) else { return nil }
            return (leaf.text, leaf.storyRuns)
        case let .caption(photoID):
            guard let photo = indexedPhoto(photoID) else { return nil }
            return (photo.caption ?? "", nil)
        case let .cover(side):
            let text = side == .front ? (book.cover?.title ?? book.title) : (book.cover?.backText ?? "")
            let runs = side == .front ? book.cover?.frontTitleRuns : book.cover?.backTextRuns
            return (text, runs)
        }
    }

    func endInlineTextEditing() {
        if let session = textEditSession {
            textEditSession = nil
            if let current = currentTextAndRuns(for: session.target),
               (current.text != session.initialText || current.runs != session.initialRuns),
               let undoManager {
                undoTarget.registerTextEdit(undoManager, binding: $book, bookID: book.id,
                                            target: session.target, previous: session.initialText,
                                            previousRuns: session.initialRuns, name: tr("Edit Text"))
            }
        }
        inlineTextState.reset()
        inlineEditClickPoint = nil
        if inlineEditingBox != nil || inlineBoxFocus != nil {
            inlineEditingBox = nil
            inlineBoxFocus = nil
        }
        if editingEditorial != nil || editorialFocus != nil {
            editingEditorial = nil
            editorialFocus = nil
        }
        if let textView = NSApp.keyWindow?.firstResponder as? CanvasInlineTextView {
            textView.window?.makeFirstResponder(nil)
        }
    }

    func selectEditorial(_ object: EditorialObject, on leaf: BookPage? = nil) {
        finishCrop()
        if editingEditorial != object {
            endInlineTextEditing()
            resignTextFocus()
        }
        if let leaf { select(leaf) }
        canvasGroup = CanvasGroupSelection()
        selectedEditorial = object
        selectedBox = nil
        selectedPhoto = nil
        canvasPhotoSelection = nil
        inspector = .text
    }

    func deleteEditorSelection() -> Bool {
        guard browsingSpread == nil else { return false }
        switch editorInput.target.deletionTarget(selectedPageID: page?.id) {
        case .none: return false
        case .canvas: return deleteSelectedCanvasObject()
        case let .navigatorPage(id): return deleteNavigatorPage(id)
        case .navigatorCover: return false
        }
    }

    /// Arrow keys move the selection: objects on the canvas first, otherwise pages.
    /// In the navigator ← → step one page and ↑ ↓ one spread; on an empty canvas ← → turn the page.
    func handleArrowKey(_ offset: CGSize) -> Bool {
        guard browsingSpread == nil else { return false }
        if nudgeCanvasSelection(offset) { return true }
        guard cropSession == nil, inlineEditingBox == nil, editingEditorial == nil else { return false }
        let horizontal = offset.width != 0
        let forward = horizontal ? offset.width > 0 : offset.height > 0
        switch editorInput.target {
        case .navigatorPage, .navigatorCover:
            if horizontal { stepPage(forward ? 1 : -1) } else { stepSpread(forward ? 1 : -1) }
            editorInput.target = page.map { .navigatorPage($0.id) } ?? .navigatorCover
            return true
        case .canvas:
            guard horizontal, canvasPhotoSelection == nil, selectedBox == nil, selectedEditorial == nil,
                  !canvasGroup.isActive else { return false }
            turnCanvasPage(forward ? 1 : -1)
            editorInput.target = .canvas
            return true
        case .none:
            return false
        }
    }

    /// The canvas turns what it shows: a spread in two-page view, otherwise a page.
    func turnCanvasPage(_ direction: Int) {
        if showSpread && coverSide == nil { stepSpread(direction) } else { stepPage(direction) }
    }

    func stepSpread(_ direction: Int) {
        let spreads = groups
        if coverSide == .front {
            if direction > 0, let first = spreads.first?.first { select(first); clearCanvasSelection() }
            return
        }
        if coverSide == .back {
            if direction < 0, let last = spreads.last?.first { select(last); clearCanvasSelection() }
            return
        }
        guard let page, let current = spreads.firstIndex(where: { $0.contains { $0.id == page.id } }) else { return }
        let target = current + direction
        if target < 0 {
            selectCover(.front)
        } else if target >= spreads.count {
            selectCover(.back)
        } else if let first = spreads[target].first {
            select(first)
            clearCanvasSelection()
        }
    }

    /// Scrolling over the page turns it while the whole page fits; zoomed pages keep scrolling.
    func canTurnPages(at point: CGPoint) -> Bool {
        // Never under a selection being dragged or a selection rectangle being drawn.
        guard zoom == .fitPage, !groupDrag.isActive, dropFrames[.canvasViewport]?.contains(point) == true, cropSession == nil,
              inlineEditingBox == nil, editingEditorial == nil, browsingSpread == nil, dragging == nil else { return false }
        return !book.pages.isEmpty
    }

    func deleteSelectedCanvasObject() -> Bool {
        guard cropSession == nil, inlineEditingBox == nil, editingEditorial == nil
        else { return false }
        if canvasGroup.isActive { return removeGroupFromPage() }
        if let selectedBox, let page, page.textBoxes?.contains(where: { $0.id == selectedBox }) == true {
            changeTextBoxes(on: page.id, name: tr("Remove Box")) { boxes in
                boxes.removeAll { $0.id == selectedBox }
            }
            self.selectedBox = nil
            return true
        }
        guard let selection = canvasPhotoSelection, selectedPhoto == selection.photoID else { return false }
        switch selection.surface {
        case let .canvasPage(id) where id == page?.id:
            return deleteCanvasPhoto(selection.photoID, from: id)
        case let .cover(front) where coverSide == (front ? .front : .back):
            let side: CoverSide = front ? .front : .back
            guard coverPhotoID(side) == selection.photoID else { return false }
            setCoverPhoto(nil, side: side)
            return true
        default: return false
        }
    }
}

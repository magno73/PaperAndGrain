import AppKit
import SwiftUI

enum InlineStyleToggle: Equatable, Sendable {
    case bold, italic, underline, strikethrough
}

/// Live selection and cursor typing state of the active inline text editor, shared with the Text inspector.
@MainActor @Observable final class InlineTextEditingState {
    var target: TextEditSession.Target? = nil
    var selectedRange: NSRange = NSRange(location: 0, length: 0)
    /// Pending character overrides when the caret has zero-length selection (e.g. pressing ⌘B before typing).
    var typingStyle: EditorialInlineStyle? = nil
    weak var activeTextView: CanvasInlineTextView? = nil

    var hasSelection: Bool { target != nil && selectedRange.length > 0 }

    func isEditing(_ candidate: TextEditSession.Target) -> Bool {
        target == candidate
    }

    func begin(_ target: TextEditSession.Target) {
        self.target = target
        self.selectedRange = NSRange(location: 0, length: 0)
        self.typingStyle = nil
        self.activeTextView = nil
    }

    func reset() {
        target = nil
        selectedRange = NSRange(location: 0, length: 0)
        typingStyle = nil
        activeTextView = nil
    }

    /// Returns keyboard focus to the active canvas text view after a quick toolbar/inspector button click.
    func restoreFocus() {
        guard let textView = activeTextView, let window = textView.window, window.firstResponder !== textView else { return }
        window.makeFirstResponder(textView)
    }
}

/// Exact book-point typography shared between Core Text rendering (`EditorialTypesetter`) and live
/// WYSIWYG inline editing (`CanvasTextEditor`), so entering and leaving edit mode never shifts lines.
struct CanvasTextStyle: Equatable {
    var fontName: String
    var pointSize: CGFloat
    var color: UInt32
    var alignment: EditorialAlignment
    var tracking: CGFloat
    var lineSpacing: CGFloat
    var paragraphSpacing: CGFloat
    var lineHeightMultiple: CGFloat
    var bold: Bool? = nil
    var italic: Bool? = nil
    var underline: Bool? = nil
    var strikethrough: Bool? = nil
    var placeholder: String
    var placeholderColor: UInt32

    func attributes(scale: CGFloat, isPlaceholder: Bool = false, inline: EditorialInlineStyle? = nil) -> [NSAttributedString.Key: Any] {
        let effFontName = inline?.fontName ?? fontName
        let effPointSize = CGFloat(inline?.normalizedSize ?? Double(pointSize))
        let scaledSize = max(1, effPointSize * scale)
        let effBold = inline?.bold ?? bold
        let effItalic = inline?.italic ?? italic
        let resolved = EditorialRichText.resolveFont(name: effFontName, size: scaledSize,
                                                     bold: effBold, italic: effItalic)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment.paragraphAlignment
        paragraph.lineSpacing = lineSpacing * scale
        paragraph.paragraphSpacing = paragraphSpacing * scale
        if lineHeightMultiple > 0 { paragraph.lineHeightMultiple = lineHeightMultiple }
        let effColor = isPlaceholder ? placeholderColor : (inline?.color ?? color)
        let baseColor = NSColor(cgColor: EditorialStyle.color(effColor)) ?? .labelColor
        let effTracking = CGFloat(inline?.normalizedTracking ?? Double(tracking))
        var attrs: [NSAttributedString.Key: Any] = [
            .font: resolved.font,
            .foregroundColor: isPlaceholder ? baseColor.withAlphaComponent(0.55) : baseColor,
            .kern: effTracking * scale,
            .paragraphStyle: paragraph,
        ]
        if resolved.syntheticOblique {
            attrs[.obliqueness] = NSNumber(value: 0.18)
        }
        if !isPlaceholder, (inline?.underline ?? underline) == true {
            attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
        }
        if !isPlaceholder, (inline?.strikethrough ?? strikethrough) == true {
            attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
        return attrs
    }

    func attributedString(text: String, runs: [EditorialTextRun]?, scale: CGFloat) -> NSAttributedString {
        let attributed = NSMutableAttributedString(string: text, attributes: attributes(scale: scale))
        if let runs, !runs.isEmpty, !text.isEmpty {
            EditorialRichText.applyRuns(
                runs, to: attributed, offset: 0, textLength: (text as NSString).length,
                baseFont: fontName, baseSize: Double(pointSize), baseColor: color,
                baseBold: bold, baseItalic: italic, baseUnderline: underline,
                baseStrikethrough: strikethrough, baseTracking: Double(tracking),
                scale: scale, useCoreTextKeys: false
            )
        }
        return attributed
    }

    var cursorColor: NSColor {
        NSColor(cgColor: EditorialStyle.color(color)) ?? .controlAccentColor
    }

    static func textBox(_ box: PageTextBox, book: Book, placeholder: String) -> Self {
        let style = book.editorialStyle
        let override = book.bodyStyle(for: box)
        return body(style: style, override: override, overPhoto: false, placeholder: placeholder)
    }

    static func editorial(role: PageComposition.TextRole, page: BookPage, book: Book, width: CGFloat,
                          overPhoto: Bool, placeholder: String) -> Self {
        let style = book.editorialStyle
        let mixed = page.effectiveLayout == .mixed
        if role == .title {
            let override = style.fittedTitleStyle(page.heading, width: width, mixed: mixed,
                                                  override: book.titleStyle(for: page))
            return title(style: style, override: override, mixed: mixed, overPhoto: overPhoto, placeholder: placeholder)
        }
        return body(style: style, override: book.bodyStyle(for: page), overPhoto: overPhoto, placeholder: placeholder)
    }

    static func caption(book: Book, onPhoto: Bool, placeholder: String) -> Self {
        let style = book.editorialStyle
        let base = style.defaultCaptionStyle
        let override = book.captionStyle
        let pointSize = override.normalizedSize ?? base.pointSize ?? style.bodySize
        let font = resolvedFontName(override.fontName, fallback: base.fontName ?? style.bodyFont, size: pointSize)
        let color = override.color ?? (onPhoto ? style.overlayCaptionInk : style.captionInk)
        let defaultTracking: CGFloat = style.identity == .swissGrid || style.identity == .postcard ? 0.1 : 0
        return Self(fontName: font, pointSize: pointSize, color: color,
                    alignment: override.alignment ?? base.alignment ?? .left,
                    tracking: override.normalizedTracking.map { CGFloat($0) } ?? defaultTracking,
                    lineSpacing: 1, paragraphSpacing: 0,
                    lineHeightMultiple: override.normalizedLineSpacing ?? 0,
                    bold: override.bold, italic: override.italic,
                    underline: override.underline, strikethrough: override.strikethrough,
                    placeholder: placeholder, placeholderColor: style.accent)
    }

    static func cover(front: Bool, book: Book, geometry: BookCoverGeometry, text: String,
                      width: CGFloat, placeholder: String) -> Self {
        let override = book.coverTextStyle(front: front)
        if book.template == nil {
            return body(style: book.editorialStyle, override: override, overPhoto: false, placeholder: placeholder)
        }
        if front {
            let coverStyle = book.editorialStyle.coverStyle
            let manual = book.cover?.frontTitleFrame != nil
            let custom = !manual && override != EditorialTextStyle()
            let inset = book.contentInsetPoints
            let panelHeight = max(0, geometry.bounds.height - 2 * inset)
            let defaultHeight = panelHeight * (coverStyle.coverTitleBelow ? 0.28 : 0.25)
            let adapted = coverStyle.fittedTitleStyle(text, width: width, mixed: false, override: override)
            let large = coverStyle.typography("", heading: text, mixed: false, titleStyle: adapted,
                                              titleRuns: book.cover?.frontTitleRuns)
            if custom || EditorialTypesetter.requiredHeight(large, width: width) <= defaultHeight {
                return title(style: coverStyle, override: adapted, mixed: false, overPhoto: false, placeholder: placeholder)
            }
            let base = book.editorialStyle
            let fitted = base.fittedTitleStyle(text, width: width, mixed: false, override: override)
            return title(style: base, override: fitted, mixed: false, overPhoto: false, placeholder: placeholder)
        }
        return body(style: book.editorialStyle, override: override, overPhoto: false, placeholder: placeholder)
    }

    private static func title(style: EditorialStyle, override: EditorialTextStyle?, mixed: Bool,
                              overPhoto: Bool, placeholder: String) -> Self {
        let defaultSize = style.titleSize * (mixed ? style.mixedTitleScale : 1)
        let pointSize = override?.normalizedSize ?? defaultSize
        let font = resolvedFontName(override?.fontName, fallback: style.titleFont, size: pointSize)
        let spacing: CGFloat = switch style.identity {
        case .swissGrid: mixed ? 5 : 9
        case .berlinQuarter: mixed ? 6 : 12
        case .japaneseInterval, .monograph, .nocturne: mixed ? 9 : 22
        case .postcard, .roadLog: mixed ? 5 : 10
        default: mixed ? 7 : 17
        }
        let defaultTracking = style.titleTracking * (mixed ? style.mixedTitleScale : 1)
        return Self(fontName: font, pointSize: pointSize,
                    color: override?.color ?? (overPhoto ? style.overlayTitleInk : style.titleInk),
                    alignment: override?.alignment ?? .left,
                    tracking: override?.normalizedTracking.map { CGFloat($0) } ?? CGFloat(defaultTracking),
                    lineSpacing: 1, paragraphSpacing: spacing,
                    lineHeightMultiple: override?.normalizedLineSpacing ?? 0,
                    bold: override?.bold, italic: override?.italic,
                    underline: override?.underline, strikethrough: override?.strikethrough,
                    placeholder: placeholder, placeholderColor: style.accent)
    }

    private static func body(style: EditorialStyle, override: EditorialTextStyle?, overPhoto: Bool,
                             placeholder: String) -> Self {
        let pointSize = override?.normalizedSize ?? style.bodySize
        let font = resolvedFontName(override?.fontName, fallback: style.bodyFont, size: pointSize)
        let lineSpacing: CGFloat = style.insetFraction > 0 ? (style.bodyFont == "HelveticaNeue" ? 3.2 : 3.8) : 0
        let paragraphSpacing: CGFloat = style.insetFraction > 0 ? 6 : 0
        return Self(fontName: font, pointSize: pointSize,
                    color: override?.color ?? (overPhoto ? style.overlayInk : style.ink),
                    alignment: override?.alignment ?? .left,
                    tracking: override?.normalizedTracking.map { CGFloat($0) } ?? 0,
                    lineSpacing: lineSpacing, paragraphSpacing: paragraphSpacing,
                    lineHeightMultiple: override?.normalizedLineSpacing ?? 0,
                    bold: override?.bold, italic: override?.italic,
                    underline: override?.underline, strikethrough: override?.strikethrough,
                    placeholder: placeholder, placeholderColor: style.accent)
    }

    private static func resolvedFontName(_ requested: String?, fallback: String, size: Double) -> String {
        if let requested, let font = NSFont(name: requested, size: size) { return font.fontName }
        return fallback
    }
}

/// Keynote-style inline WYSIWYG rich text editor backed by AppKit TextKit 1 (`NSTextView`) with zero
/// padding, transparent background, per-range rich text runs, click-to-caret placement, native spell-check,
/// ⌘B/⌘I/⌘U shortcuts, Esc-to-select exit, and live content-height measurement.
struct CanvasTextEditor: NSViewRepresentable {
    @Binding var text: String
    var runs: Binding<[EditorialTextRun]?> = .constant(nil)
    let style: CanvasTextStyle
    let scale: CGFloat
    let accessibilityLabel: String
    var editingState: InlineTextEditingState? = nil
    var target: TextEditSession.Target? = nil
    var initialClickPoint: CGPoint? = nil
    var onToggleStyle: ((InlineStyleToggle) -> Void)? = nil
    var onContentHeightChange: ((CGFloat) -> Void)? = nil
    var onExit: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(containerSize: CGSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        container.heightTracksTextView = false
        layoutManager.addTextContainer(container)
        storage.addLayoutManager(layoutManager)

        let textView = CanvasInlineTextView(frame: .zero, textContainer: container)
        textView.delegate = context.coordinator
        textView.isRichText = true
        textView.importsGraphics = false
        textView.drawsBackground = false
        textView.allowsUndo = true
        textView.isEditable = true
        textView.isSelectable = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainerInset = .zero
        textView.isContinuousSpellCheckingEnabled = true
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.usesFindBar = false
        textView.setAccessibilityLabel(accessibilityLabel)
        textView.onExit = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onExit()
        }
        textView.onToggleStyle = { [weak coordinator = context.coordinator] toggle in
            coordinator?.parent.onToggleStyle?(toggle)
        }

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.contentView.drawsBackground = false

        context.coordinator.textView = textView
        if let editingState, let target {
            editingState.target = target
            editingState.activeTextView = textView
        }
        context.coordinator.syncFromModel(textView: textView, force: true)
        context.coordinator.scheduleInitialFocus(clickPoint: initialClickPoint)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.setAccessibilityLabel(accessibilityLabel)
        if let editingState, let target {
            if editingState.target != target { editingState.target = target }
            if editingState.activeTextView !== textView { editingState.activeTextView = textView }
        }
        context.coordinator.syncFromModel(textView: textView, force: false)
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.textView?.onExit = nil
        coordinator.textView?.onToggleStyle = nil
        if let textView = coordinator.textView {
            if coordinator.parent.editingState?.activeTextView === textView {
                coordinator.parent.editingState?.activeTextView = nil
            }
            if textView.window?.firstResponder === textView {
                textView.window?.makeFirstResponder(nil)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CanvasTextEditor
        weak var textView: CanvasInlineTextView?
        private var appliedStyle: CanvasTextStyle?
        private var appliedRuns: [EditorialTextRun]?
        private var appliedScale: CGFloat = 0
        private var appliedTypingStyle: EditorialInlineStyle?
        private var lastSyncedText: String = ""
        private var isUpdatingProgrammatically = false
        private var didFocus = false
        private var lastReportedHeight: CGFloat = -1

        init(parent: CanvasTextEditor) {
            self.parent = parent
        }

        func syncFromModel(textView: CanvasInlineTextView, force: Bool) {
            guard !textView.hasMarkedText() else { return }
            let currentRuns = parent.runs.wrappedValue
            let typingStyle = parent.editingState?.typingStyle
            let textChanged = textView.string != parent.text
            let styleChanged = force
                || appliedStyle != parent.style
                || appliedRuns != currentRuns
                || abs(appliedScale - parent.scale) > 0.0001
            let typingChanged = appliedTypingStyle != typingStyle

            guard textChanged || styleChanged || typingChanged else { return }

            isUpdatingProgrammatically = true
            defer { isUpdatingProgrammatically = false }

            appliedStyle = parent.style
            appliedRuns = currentRuns
            appliedScale = parent.scale
            appliedTypingStyle = typingStyle
            lastSyncedText = parent.text

            textView.insertionPointColor = parent.style.cursorColor
            textView.placeholderText = parent.style.placeholder
            textView.placeholderAttributes = parent.style.attributes(scale: parent.scale, isPlaceholder: true)

            if textChanged || styleChanged, let storage = textView.textStorage {
                let previousSelection = textView.selectedRange()
                let attributed = parent.style.attributedString(text: parent.text, runs: currentRuns, scale: parent.scale)
                storage.beginEditing()
                storage.setAttributedString(attributed)
                storage.endEditing()
                let length = storage.length
                let clampedLocation = min(previousSelection.location, length)
                let clampedLength = min(previousSelection.length, max(0, length - clampedLocation))
                let nextSelection = NSRange(location: clampedLocation, length: clampedLength)
                textView.setSelectedRange(nextSelection)
                parent.editingState?.selectedRange = nextSelection
                reportContentHeight()
            }

            updateTypingAttributes(for: textView)
            textView.needsDisplay = true
        }

        private func updateTypingAttributes(for textView: CanvasInlineTextView) {
            let selection = textView.selectedRange()
            let inline: EditorialInlineStyle?
            if selection.length == 0, let pending = parent.editingState?.typingStyle {
                inline = pending
            } else {
                let textLen = (textView.string as NSString).length
                let runs = EditorialRichText.normalized(parent.runs.wrappedValue, textLength: textLen) ?? []
                if selection.location > 0,
                   let prev = runs.first(where: { $0.location < selection.location && $0.end >= selection.location }) {
                    inline = prev.style
                } else if selection.location < textLen,
                          let at = runs.first(where: { $0.location <= selection.location && $0.end > selection.location }) {
                    inline = at.style
                } else {
                    inline = nil
                }
            }
            textView.typingAttributes = parent.style.attributes(scale: parent.scale, inline: inline)
        }

        func scheduleInitialFocus(clickPoint: CGPoint?) {
            guard !didFocus else { return }
            didFocus = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView, let window = textView.window, NSApp.isActive else { return }
                window.makeFirstResponder(textView)
                let nextSelection: NSRange
                if let clickPoint {
                    textView.layoutManager?.ensureLayout(for: textView.textContainer!)
                    let index = textView.characterIndexForInsertion(at: clickPoint)
                    nextSelection = NSRange(location: index, length: 0)
                } else {
                    let length = (textView.string as NSString).length
                    nextSelection = NSRange(location: length, length: 0)
                }
                textView.setSelectedRange(nextSelection)
                self.parent.editingState?.selectedRange = nextSelection
                self.updateTypingAttributes(for: textView)
                self.reportContentHeight()
            }
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            guard !isUpdatingProgrammatically, let textView else { return }
            let range = textView.selectedRange()
            if parent.editingState?.selectedRange != range {
                parent.editingState?.selectedRange = range
                parent.editingState?.typingStyle = nil
                appliedTypingStyle = nil
            }
            updateTypingAttributes(for: textView)
        }

        func textDidChange(_ notification: Notification) {
            guard !isUpdatingProgrammatically, let textView else { return }
            let newText = textView.string
            let oldText = lastSyncedText
            let pendingTyping = parent.editingState?.typingStyle

            let nextRuns = EditorialRichText.adjusted(
                parent.runs.wrappedValue, from: oldText, to: newText, insertedStyle: pendingTyping
            )
            lastSyncedText = newText

            if !textView.hasMarkedText(), let storage = textView.textStorage {
                isUpdatingProgrammatically = true
                let selection = textView.selectedRange()
                let attributed = parent.style.attributedString(text: newText, runs: nextRuns, scale: parent.scale)
                storage.beginEditing()
                storage.setAttributedString(attributed)
                storage.endEditing()
                let length = storage.length
                let clamped = NSRange(location: min(selection.location, length),
                                      length: min(selection.length, max(0, length - min(selection.location, length))))
                textView.setSelectedRange(clamped)
                parent.editingState?.selectedRange = clamped
                appliedRuns = nextRuns
                isUpdatingProgrammatically = false
                updateTypingAttributes(for: textView)
            }

            if parent.text != newText {
                parent.text = newText
            }
            if parent.runs.wrappedValue != nextRuns {
                parent.runs.wrappedValue = nextRuns
            }
            textView.needsDisplay = true
            reportContentHeight()
        }

        func reportContentHeight() {
            guard let callback = parent.onContentHeightChange,
                  let textView, let manager = textView.layoutManager, let container = textView.textContainer,
                  parent.scale > 0.01 else { return }
            manager.ensureLayout(for: container)
            let used = manager.usedRect(for: container).height / parent.scale
            guard abs(used - lastReportedHeight) > 0.5 else { return }
            lastReportedHeight = used
            callback(used)
        }
    }
}

final class CanvasInlineTextView: NSTextView {
    var onExit: (() -> Void)?
    var onToggleStyle: ((InlineStyleToggle) -> Void)?
    var placeholderText = ""
    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]

    override func cancelOperation(_ sender: Any?) {
        onExit?()
    }

    override func paste(_ sender: Any?) {
        pasteAsPlainText(sender)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            switch chars {
            case "b":
                onToggleStyle?(.bold)
                return true
            case "i":
                onToggleStyle?(.italic)
                return true
            case "u":
                onToggleStyle?(.underline)
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Keep selected text visibly highlighted while the user interacts with inspector controls.
        let sel = selectedRange()
        if window?.firstResponder !== self, sel.length > 0,
           let manager = layoutManager, let container = textContainer {
            let glyphRange = manager.glyphRange(forCharacterRange: sel, actualCharacterRange: nil)
            NSColor.selectedTextBackgroundColor.withAlphaComponent(0.55).setFill()
            manager.enumerateEnclosingRects(forGlyphRange: glyphRange, withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                            in: container) { rect, _ in
                let offset = rect.offsetBy(dx: self.textContainerOrigin.x, dy: self.textContainerOrigin.y)
                offset.fill()
            }
        }
        super.draw(dirtyRect)
        if string.isEmpty, !placeholderText.isEmpty {
            let attributed = NSAttributedString(string: placeholderText, attributes: placeholderAttributes)
            attributed.draw(in: bounds)
        }
    }
}

/// Keynote-style "+" overflow badge anchored on the bottom edge of a text frame; clicking expands to fit.
struct CanvasTextOverflowBadge: View {
    let helpText: String
    let onExpand: () -> Void

    var body: some View {
        Button(action: onExpand) {
            Image(systemName: "plus")
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 15, height: 15)
                .background(Theme.destructive, in: RoundedRectangle(cornerRadius: 3.5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                        .strokeBorder(.white, lineWidth: 1)
                }
        }
        .buttonStyle(.plain)
        .help(helpText)
        .accessibilityLabel(helpText)
    }
}

/// Wraps an active `CanvasTextEditor` inside its live frame so resize handles, border dragging and overflow
/// expansion remain usable during inline editing, matching Keynote's text box editing interaction.
struct CanvasEditableTextFrame<Content: View>: View {
    let frame: CGRect
    let bounds: CGRect
    let minimumSize: CGSize
    var alignmentTargets: [CGRect] = []
    var moveSpace: CoordinateSpace = .global
    var overflows = false
    var overflowHelp = ""
    var onExpandOverflow: (() -> Void)? = nil
    let onResize: (_ frame: CGRect, _ heightChanged: Bool) -> Void
    @ViewBuilder let content: (CGSize) -> Content

    @GestureState private var dragPreview: CanvasAlignment.Result?

    var body: some View {
        let visibleFrame = dragPreview?.frame ?? frame
        let reachable = visibleFrame.intersection(bounds).offsetBy(dx: -visibleFrame.minX, dy: -visibleFrame.minY)
        content(visibleFrame.size)
            .frame(width: visibleFrame.width, height: visibleFrame.height)
            .clipped()
            .overlay(alignment: .topLeading) {
                if !reachable.isEmpty {
                    ZStack {
                        // Draggable border strips let the author reposition the box without leaving edit mode.
                        borderDragStrip(width: max(0, reachable.width - 20), height: 7)
                            .position(x: reachable.width / 2, y: 0)
                        borderDragStrip(width: max(0, reachable.width - 20), height: 7)
                            .position(x: reachable.width / 2, y: reachable.height)
                        borderDragStrip(width: 7, height: max(0, reachable.height - 20))
                            .position(x: 0, y: reachable.height / 2)
                        borderDragStrip(width: 7, height: max(0, reachable.height - 20))
                            .position(x: reachable.width, y: reachable.height / 2)
                        Rectangle()
                            .strokeBorder(Theme.accent, lineWidth: 1.5)
                            .allowsHitTesting(false)
                        CanvasResizeHandles(size: reachable.size, showsWidthHandles: true,
                                            widthGesture: { resizeGesture($0, widthOnly: true) },
                                            gesture: { resizeGesture($0, widthOnly: false) })
                    }
                    .frame(width: reachable.width, height: reachable.height)
                    .offset(x: reachable.minX, y: reachable.minY)
                }
            }
            .overlay(alignment: .bottom) {
                if overflows, let onExpandOverflow {
                    CanvasTextOverflowBadge(helpText: overflowHelp, onExpand: onExpandOverflow)
                        .offset(y: 7.5)
                }
            }
            .position(x: visibleFrame.midX, y: visibleFrame.midY)
            .preference(key: CanvasGuidePreference.self, value: dragPreview?.guides ?? [])
    }

    private func borderDragStrip(width: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: height)
            .contentShape(Rectangle())
            .gesture(moveGesture())
    }

    private func moveGesture() -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: moveSpace)
            .updating($dragPreview) { value, preview, _ in
                preview = moveResult(translation: value.translation)
            }
            .onEnded { value in
                let final = moveResult(translation: value.translation).frame
                if final != frame {
                    onResize(final, false)
                }
            }
    }

    private func moveResult(translation: CGSize) -> CanvasAlignment.Result {
        let proposed = CanvasPhotoGeometry.moved(frame, by: translation, within: bounds)
        let targets = alignmentTargets.map { $0.intersection(bounds) }
        return CanvasAlignment.duringDrag(proposed, to: targets, edges: bounds, within: bounds)
    }

    private func resizeGesture(_ corner: CanvasCorner, widthOnly: Bool) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: moveSpace)
            .updating($dragPreview) { value, preview, _ in
                preview = result(for: corner, translation: value.translation, widthOnly: widthOnly)
            }
            .onEnded { value in
                let final = result(for: corner, translation: value.translation, widthOnly: widthOnly).frame
                if final != frame {
                    onResize(final, !widthOnly && abs(final.height - frame.height) > 0.5)
                }
            }
    }

    private func result(for corner: CanvasCorner, translation: CGSize, widthOnly: Bool) -> CanvasAlignment.Result {
        let delta = widthOnly ? CGSize(width: translation.width, height: 0) : translation
        return corner.resizeDuringDrag(frame, by: delta, in: bounds, minimumSize: minimumSize,
                                       preservesAspectRatio: false, allowsPhotoOverflow: false,
                                       alignmentTargets: [], snapsToEdges: false)
    }
}

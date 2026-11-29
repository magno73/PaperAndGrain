import AppKit
import SwiftUI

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
    var placeholder: String
    var placeholderColor: UInt32

    func attributes(scale: CGFloat, isPlaceholder: Bool = false) -> [NSAttributedString.Key: Any] {
        let scaledSize = max(1, pointSize * scale)
        let font = NSFont(name: fontName, size: scaledSize) ?? NSFont.systemFont(ofSize: scaledSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment.paragraphAlignment
        paragraph.lineSpacing = lineSpacing * scale
        paragraph.paragraphSpacing = paragraphSpacing * scale
        if lineHeightMultiple > 0 { paragraph.lineHeightMultiple = lineHeightMultiple }
        let baseColor = NSColor(cgColor: EditorialStyle.color(isPlaceholder ? placeholderColor : color)) ?? .labelColor
        return [
            .font: font,
            .foregroundColor: isPlaceholder ? baseColor.withAlphaComponent(0.55) : baseColor,
            .kern: tracking * scale,
            .paragraphStyle: paragraph,
        ]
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
        let tracking: CGFloat = style.identity == .swissGrid || style.identity == .postcard ? 0.1 : 0
        return Self(fontName: font, pointSize: pointSize, color: color,
                    alignment: override.alignment ?? base.alignment ?? .left,
                    tracking: tracking, lineSpacing: 1, paragraphSpacing: 0,
                    lineHeightMultiple: override.normalizedLineSpacing ?? 0,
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
            let large = coverStyle.typography("", heading: text, mixed: false, titleStyle: adapted)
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
        return Self(fontName: font, pointSize: pointSize,
                    color: override?.color ?? (overPhoto ? style.overlayTitleInk : style.titleInk),
                    alignment: override?.alignment ?? .left,
                    tracking: style.titleTracking * (mixed ? style.mixedTitleScale : 1),
                    lineSpacing: 1, paragraphSpacing: spacing,
                    lineHeightMultiple: override?.normalizedLineSpacing ?? 0,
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
                    tracking: 0, lineSpacing: lineSpacing, paragraphSpacing: paragraphSpacing,
                    lineHeightMultiple: override?.normalizedLineSpacing ?? 0,
                    placeholder: placeholder, placeholderColor: style.accent)
    }

    private static func resolvedFontName(_ requested: String?, fallback: String, size: Double) -> String {
        if let requested, let font = NSFont(name: requested, size: size) { return font.fontName }
        return fallback
    }
}

/// Keynote-style inline WYSIWYG text editor backed by AppKit TextKit 1 (`NSTextView`) with zero padding,
/// transparent background, exact `CanvasTextStyle` parity, click-to-caret placement, native spell-check,
/// Esc-to-select exit, and live content-height measurement.
struct CanvasTextEditor: NSViewRepresentable {
    @Binding var text: String
    let style: CanvasTextStyle
    let scale: CGFloat
    let accessibilityLabel: String
    var initialClickPoint: CGPoint? = nil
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
        textView.isRichText = false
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

        let scrollView = NSScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.contentView.drawsBackground = false

        context.coordinator.textView = textView
        textView.string = text
        applyStyle(to: textView, coordinator: context.coordinator, force: true)
        context.coordinator.scheduleInitialFocus(clickPoint: initialClickPoint)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let textView = context.coordinator.textView else { return }
        textView.setAccessibilityLabel(accessibilityLabel)
        let styleChanged = context.coordinator.appliedStyle != style || abs(context.coordinator.appliedScale - scale) > 0.0001
        if !textView.hasMarkedText(), textView.string != text {
            let previousSelection = textView.selectedRange()
            textView.string = text
            applyStyle(to: textView, coordinator: context.coordinator, force: true)
            let length = (text as NSString).length
            let clampedLocation = min(previousSelection.location, length)
            let clampedLength = min(previousSelection.length, max(0, length - clampedLocation))
            textView.setSelectedRange(NSRange(location: clampedLocation, length: clampedLength))
            context.coordinator.reportContentHeight()
        } else if styleChanged {
            applyStyle(to: textView, coordinator: context.coordinator, force: true)
            context.coordinator.reportContentHeight()
        }
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.textView?.onExit = nil
        if let textView = coordinator.textView, textView.window?.firstResponder === textView {
            textView.window?.makeFirstResponder(nil)
        }
    }

    private func applyStyle(to textView: CanvasInlineTextView, coordinator: Coordinator, force: Bool) {
        guard force || coordinator.appliedStyle != style || abs(coordinator.appliedScale - scale) > 0.0001 else { return }
        coordinator.appliedStyle = style
        coordinator.appliedScale = scale
        let attrs = style.attributes(scale: scale)
        textView.typingAttributes = attrs
        textView.insertionPointColor = style.cursorColor
        textView.placeholderText = style.placeholder
        textView.placeholderAttributes = style.attributes(scale: scale, isPlaceholder: true)
        if !textView.hasMarkedText(), let storage = textView.textStorage, storage.length > 0 {
            let selection = textView.selectedRange()
            storage.beginEditing()
            storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
            let length = storage.length
            let location = min(selection.location, length)
            textView.setSelectedRange(NSRange(location: location, length: min(selection.length, max(0, length - location))))
        }
        textView.needsDisplay = true
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CanvasTextEditor
        weak var textView: CanvasInlineTextView?
        var appliedStyle: CanvasTextStyle?
        var appliedScale: CGFloat = 0
        private var didFocus = false
        private var lastReportedHeight: CGFloat = -1

        init(parent: CanvasTextEditor) {
            self.parent = parent
        }

        func scheduleInitialFocus(clickPoint: CGPoint?) {
            guard !didFocus else { return }
            didFocus = true
            DispatchQueue.main.async { [weak self] in
                guard let self, let textView = self.textView, let window = textView.window, NSApp.isActive else { return }
                window.makeFirstResponder(textView)
                if let clickPoint {
                    textView.layoutManager?.ensureLayout(for: textView.textContainer!)
                    let index = textView.characterIndexForInsertion(at: clickPoint)
                    textView.setSelectedRange(NSRange(location: index, length: 0))
                } else {
                    let length = (textView.string as NSString).length
                    textView.setSelectedRange(NSRange(location: length, length: 0))
                }
                self.reportContentHeight()
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView else { return }
            // Keep attributes exact after paste or edits while respecting IME composition.
            if !textView.hasMarkedText(), let storage = textView.textStorage {
                let attrs = parent.style.attributes(scale: parent.scale)
                textView.typingAttributes = attrs
                if storage.length > 0 {
                    let selection = textView.selectedRange()
                    storage.beginEditing()
                    storage.setAttributes(attrs, range: NSRange(location: 0, length: storage.length))
                    storage.endEditing()
                    textView.setSelectedRange(selection)
                }
            }
            if parent.text != textView.string {
                parent.text = textView.string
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
    var placeholderText = ""
    var placeholderAttributes: [NSAttributedString.Key: Any] = [:]

    override func cancelOperation(_ sender: Any?) {
        onExit?()
    }

    override func draw(_ dirtyRect: NSRect) {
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

/// Wraps an active `CanvasTextEditor` inside its live frame so resize handles and overflow expansion
/// remain usable during inline editing, matching Keynote's text box editing interaction.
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

    @GestureState private var resizePreview: CanvasAlignment.Result?

    var body: some View {
        let visibleFrame = resizePreview?.frame ?? frame
        let reachable = visibleFrame.intersection(bounds).offsetBy(dx: -visibleFrame.minX, dy: -visibleFrame.minY)
        content(visibleFrame.size)
            .frame(width: visibleFrame.width, height: visibleFrame.height)
            .clipped()
            .overlay(alignment: .topLeading) {
                if !reachable.isEmpty {
                    Rectangle()
                        .strokeBorder(Theme.accent, lineWidth: 1.5)
                        .allowsHitTesting(false)
                        .frame(width: reachable.width, height: reachable.height)
                        .overlay {
                            CanvasResizeHandles(size: reachable.size, showsWidthHandles: true,
                                                widthGesture: { resizeGesture($0, widthOnly: true) },
                                                gesture: { resizeGesture($0, widthOnly: false) })
                        }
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
            .preference(key: CanvasGuidePreference.self, value: resizePreview?.guides ?? [])
    }

    private func resizeGesture(_ corner: CanvasCorner, widthOnly: Bool) -> some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: moveSpace)
            .updating($resizePreview) { value, preview, _ in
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

import AppKit
import SwiftUI

/// Bridges the Text inspector to the active inline text editor so Font, Size, B/I/U/S, Color and Tracking
/// edit only the selected range (or pending caret typing attributes) instead of overwriting the whole box.
struct InlineFormatAdapter {
    let hasSelection: Bool
    let format: EditorialRichText.SelectionFormat
    let apply: ((inout EditorialInlineStyle) -> Void) -> Void
    let resetSelection: () -> Void
    let restoreFocus: () -> Void
}

struct EditorialTypographyControls: View, Localizing {
    @Binding var style: EditorialTextStyle?
    let inherited: EditorialTextStyle
    let language: String
    var updatesSizeWhileTyping = false
    var sampleText = ""
    /// The template's ink for this text; enables the color, inline styles, line spacing and tracking rows when set.
    var defaultInk: UInt32? = nil
    /// Book colors offered as one-click swatches next to the system color picker.
    var palette: [UInt32] = []
    /// Non-nil while the user is actively editing this text inline on the canvas.
    var inlineAdapter: InlineFormatAdapter? = nil
    /// Invoked when a block-level character property changes (outside inline editing), so inline runs clear it.
    var onBlockAttributeCleared: (((inout EditorialInlineStyle) -> Void) -> Void)? = nil
    /// Invoked on Reset to Template Style so inline runs on the block are cleared too.
    var onBlockReset: (() -> Void)? = nil

    @State private var sizeDraft: String?
    @State private var lineDraft: Double?
    @State private var trackingDraft: Double?
    @State private var sizeBeforeEditing: Double?
    @State private var showingFonts = false
    @FocusState private var editingSize: Bool

    private let pine = Theme.accent

    var body: some View {
        if defaultInk == nil {
            VStack(alignment: .leading, spacing: 6) {
                fontControl
                HStack(spacing: 5) {
                    sizeControl
                    Spacer(minLength: 2)
                    alignmentControl
                    resetControl
                }
            }
            .controlSize(.small)
        } else {
            formatPanel
        }
    }

    /// The full Keynote-style Format › Text panel: scope badge, font, B/I/U/S + size, color, alignment, spacing.
    private var formatPanel: some View {
        VStack(alignment: .leading, spacing: 13) {
            if let inlineAdapter, inlineAdapter.hasSelection {
                HStack(spacing: 5) {
                    Image(systemName: "text.cursor")
                        .font(.system(size: 10, weight: .semibold))
                    Text(tr("Selected Text"))
                        .font(.system(size: 11, weight: .semibold))
                    Spacer(minLength: 4)
                    Button(tr("Clear", key: "typography.clear_selection")) {
                        inlineAdapter.resetSelection()
                        inlineAdapter.restoreFocus()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 10))
                    .help(tr("Reset the selected text to the block’s style"))
                }
                .foregroundStyle(pine)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(pine.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
            }

            VStack(alignment: .leading, spacing: 8) {
                rowTitle(tr("Font"))
                fontControl
                HStack(spacing: 6) {
                    inlineStyleButtons
                    Spacer(minLength: 4)
                    sizeControl
                }
                HStack(spacing: 8) {
                    rowTitle(tr("Color", key: "typography.color"))
                    Spacer(minLength: 4)
                    colorControl
                }
            }

            VStack(alignment: .leading, spacing: 7) {
                rowTitle(tr("Alignment"))
                alignmentSegments
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    rowTitle(tr("Line Spacing"))
                    Spacer()
                    Text(lineSpacingLabel)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { lineDraft ?? style?.normalizedLineSpacing ?? inherited.normalizedLineSpacing ?? 1 },
                    set: { lineDraft = ($0 * 20).rounded() / 20 }
                ), in: EditorialTextStyle.lineSpacingRange) { editing in
                    if !editing, let draft = lineDraft {
                        lineDraft = nil
                        setBlock(\.lineSpacing, to: abs(draft - 1) < 0.001 ? nil : draft)
                    }
                }
                .accessibilityLabel(tr("Line Spacing"))
                .accessibilityValue(lineSpacingLabel)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    rowTitle(tr("Character Spacing"))
                    Spacer()
                    Text(trackingLabel)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Slider(value: Binding(
                    get: { trackingDraft ?? effectiveTracking ?? 0 },
                    set: { trackingDraft = ($0 * 4).rounded() / 4 }
                ), in: EditorialTextStyle.trackingRange) { editing in
                    if !editing, let draft = trackingDraft {
                        trackingDraft = nil
                        let value: Double? = abs(draft) < 0.01 ? nil : draft
                        applyCharacterTracking(value)
                    }
                }
                .accessibilityLabel(tr("Character Spacing"))
                .accessibilityValue(trackingLabel)
            }

            HStack {
                Spacer()
                if let inlineAdapter, inlineAdapter.hasSelection {
                    Button(tr("Reset Selection Style")) {
                        sizeDraft = nil
                        trackingDraft = nil
                        editingSize = false
                        inlineAdapter.resetSelection()
                        inlineAdapter.restoreFocus()
                    }
                } else {
                    Button(tr("Reset to Template Style")) {
                        sizeDraft = nil
                        lineDraft = nil
                        trackingDraft = nil
                        editingSize = false
                        style = nil
                        onBlockReset?()
                    }
                    .disabled((style == nil || style == EditorialTextStyle()) && onBlockReset == nil)
                }
            }
        }
        .controlSize(.small)
    }

    // MARK: B / I / U / S toggles

    private var effectiveBold: Bool {
        if let inlineAdapter { return inlineAdapter.format.bold == true }
        if let explicit = style?.bold ?? inherited.bold { return explicit }
        return EditorialRichText.fontTraits(of: effectiveFontName ?? "Georgia").bold
    }

    private var effectiveItalic: Bool {
        if let inlineAdapter { return inlineAdapter.format.italic == true }
        if let explicit = style?.italic ?? inherited.italic { return explicit }
        return EditorialRichText.fontTraits(of: effectiveFontName ?? "Georgia").italic
    }

    private var effectiveUnderline: Bool {
        if let inlineAdapter { return inlineAdapter.format.underline == true }
        return style?.underline ?? inherited.underline ?? false
    }

    private var effectiveStrikethrough: Bool {
        if let inlineAdapter { return inlineAdapter.format.strikethrough == true }
        return style?.strikethrough ?? inherited.strikethrough ?? false
    }

    private var inlineStyleButtons: some View {
        HStack(spacing: 2) {
            styleToggleButton(
                symbol: "bold",
                label: tr("Bold"),
                active: effectiveBold,
                mixed: inlineAdapter?.format.boldMixed == true
            ) {
                let next = !effectiveBold
                if let inlineAdapter {
                    inlineAdapter.apply { $0.bold = next }
                    inlineAdapter.restoreFocus()
                } else {
                    setBlock(\.bold, to: next)
                    onBlockAttributeCleared? { $0.bold = nil }
                }
            }

            styleToggleButton(
                symbol: "italic",
                label: tr("Italic"),
                active: effectiveItalic,
                mixed: inlineAdapter?.format.italicMixed == true
            ) {
                let next = !effectiveItalic
                if let inlineAdapter {
                    inlineAdapter.apply { $0.italic = next }
                    inlineAdapter.restoreFocus()
                } else {
                    setBlock(\.italic, to: next)
                    onBlockAttributeCleared? { $0.italic = nil }
                }
            }

            styleToggleButton(
                symbol: "underline",
                label: tr("Underline"),
                active: effectiveUnderline,
                mixed: inlineAdapter?.format.underlineMixed == true
            ) {
                let next = !effectiveUnderline
                if let inlineAdapter {
                    inlineAdapter.apply { $0.underline = next ? true : false }
                    inlineAdapter.restoreFocus()
                } else {
                    setBlock(\.underline, to: next ? true : nil)
                    onBlockAttributeCleared? { $0.underline = nil }
                }
            }

            styleToggleButton(
                symbol: "strikethrough",
                label: tr("Strikethrough"),
                active: effectiveStrikethrough,
                mixed: inlineAdapter?.format.strikethroughMixed == true
            ) {
                let next = !effectiveStrikethrough
                if let inlineAdapter {
                    inlineAdapter.apply { $0.strikethrough = next ? true : false }
                    inlineAdapter.restoreFocus()
                } else {
                    setBlock(\.strikethrough, to: next ? true : nil)
                    onBlockAttributeCleared? { $0.strikethrough = nil }
                }
            }
        }
        .padding(2)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
    }

    private func styleToggleButton(symbol: String, label: String, active: Bool, mixed: Bool,
                                   action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: active ? .bold : .medium))
                .foregroundStyle(active ? .white : (mixed ? pine : Color.primary))
                .frame(width: 24, height: 21)
                .background(active ? pine : (mixed ? pine.opacity(0.14) : .clear),
                            in: RoundedRectangle(cornerRadius: 4.5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(active ? .isSelected : [])
        .help(label)
    }

    // MARK: Labels & colors

    private func rowTitle(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
    }

    private var lineSpacingLabel: String {
        let value = lineDraft ?? style?.normalizedLineSpacing ?? inherited.normalizedLineSpacing ?? 1
        return value.formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: language))) + "×"
    }

    private var effectiveTracking: Double? {
        if let inlineAdapter {
            return inlineAdapter.format.trackingMixed ? nil : inlineAdapter.format.tracking
        }
        return style?.normalizedTracking ?? inherited.normalizedTracking
    }

    private var trackingLabel: String {
        if trackingDraft == nil, inlineAdapter?.format.trackingMixed == true { return "—" }
        let value = trackingDraft ?? effectiveTracking ?? 0
        return value.formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: language))) + " pt"
    }

    private func applyCharacterTracking(_ value: Double?) {
        if let inlineAdapter {
            inlineAdapter.apply { $0.tracking = value }
            inlineAdapter.restoreFocus()
        } else {
            setBlock(\.tracking, to: value)
            onBlockAttributeCleared? { $0.tracking = nil }
        }
    }

    private var colorMixed: Bool { inlineAdapter?.format.colorMixed == true }

    private var resolvedInk: UInt32 {
        if let inlineAdapter, let c = inlineAdapter.format.color { return c }
        return style?.color ?? inherited.color ?? defaultInk ?? 0x222222
    }

    private var colorControl: some View {
        let colors = Array(NSOrderedSet(array: ([defaultInk].compactMap { $0 } + palette).map(NSNumber.init(value:))))
            .compactMap { ($0 as? NSNumber)?.uint32Value }
        return HStack(spacing: 5) {
            ForEach(colors, id: \.self) { value in
                let active = !colorMixed && value == resolvedInk
                Button {
                    applyColor(value)
                } label: {
                    Circle()
                        .fill(Color(cgColor: EditorialStyle.color(value)))
                        .overlay { Circle().strokeBorder(.black.opacity(0.18), lineWidth: 0.5) }
                        .padding(active ? 2.5 : 0)
                        .overlay { Circle().strokeBorder(active ? pine : .clear, lineWidth: 1.5) }
                        .frame(width: 18, height: 18)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: "#%06X", value))
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(value == defaultInk ? tr("Template color") : String(format: "#%06X", value))
            }
            ColorPicker(tr("Text Color"), selection: Binding(
                get: { Color(cgColor: EditorialStyle.color(resolvedInk)) },
                set: { color in
                    guard let value = ColorSwatches.rgb(color) else { return }
                    applyColor(value)
                }
            ), supportsOpacity: false)
            .labelsHidden()
            .help(tr("Text Color"))
        }
    }

    private func applyColor(_ value: UInt32) {
        if let inlineAdapter {
            inlineAdapter.apply { $0.color = value }
            inlineAdapter.restoreFocus()
        } else {
            setBlock(\.color, to: value == defaultInk ? nil : value)
            onBlockAttributeCleared? { $0.color = nil }
        }
    }

    // MARK: Alignment

    private var alignmentSegments: some View {
        Picker(tr("Alignment"), selection: Binding(
            get: { style?.alignment ?? inherited.alignment ?? .left },
            set: { setBlock(\.alignment, to: $0) }
        )) {
            ForEach(EditorialAlignment.allCases) { alignment in
                let info = alignmentInfo(alignment)
                Image(systemName: info.icon).accessibilityLabel(info.label).tag(alignment)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(maxWidth: .infinity)
    }

    // MARK: Font & Size

    private var effectiveFontName: String? {
        if let inlineAdapter { return inlineAdapter.format.fontName }
        return style?.fontName ?? inherited.fontName
    }

    private var fontControl: some View {
        let label = tr("Font")
        let mixed = inlineAdapter?.format.fontMixed == true
        let name = mixed ? tr("Mixed", key: "typography.mixed")
            : EditorialFontBrowser.displayName(effectiveFontName, language: language)
        return Button { showingFonts.toggle() } label: {
            HStack(spacing: 6) {
                if defaultInk == nil {
                    Text(label)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text(name)
                    .font(defaultInk == nil || mixed ? nil : .custom(effectiveFontName ?? "Georgia", size: 13))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
        .accessibilityValue(name)
        .help(name)
        .popover(isPresented: $showingFonts, arrowEdge: .bottom) {
            EditorialFontBrowser(selected: inlineAdapter != nil ? inlineAdapter?.format.fontName : style?.fontName,
                                 inherited: inherited.fontName,
                                 sampleText: sampleText, language: language,
                                 onPreview: { font in
                                     applyFont(font, restoreFocus: false)
                                 },
                                 onSelect: { font in
                                     showingFonts = false
                                     applyFont(font, restoreFocus: true)
                                 })
        }
    }

    private func applyFont(_ font: String?, restoreFocus: Bool) {
        if let inlineAdapter {
            inlineAdapter.apply {
                $0.fontName = font
                // Picking an explicit typeface clears conflicting bold/italic overrides on that span.
                $0.bold = nil
                $0.italic = nil
            }
            if restoreFocus { inlineAdapter.restoreFocus() }
        } else {
            var updated = style ?? EditorialTextStyle()
            updated.fontName = font
            updated.bold = nil
            updated.italic = nil
            let next: EditorialTextStyle? = updated == EditorialTextStyle() ? nil : updated
            if next != style { style = next }
            onBlockAttributeCleared? {
                $0.fontName = nil
                $0.bold = nil
                $0.italic = nil
            }
        }
    }

    private var sizeMixed: Bool { inlineAdapter?.format.sizeMixed == true }

    private var sizeControl: some View {
        let label = tr("Font Size")
        let reference = tr("6 to 120 points. Clear the value to use the inherited size.")
        return HStack(spacing: 2) {
            sizeButton("minus", tr("Decrease Font Size"), step: -1)
            TextField(label, text: Binding(get: { sizeDraft ?? (sizeMixed ? "—" : formattedSize) }, set: { draft in
                sizeDraft = draft
                if updatesSizeWhileTyping { applySize(draft) }
            }))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($editingSize)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 42)
                .onSubmit {
                    commitSize()
                    editingSize = false
                    inlineAdapter?.restoreFocus()
                }
                .onChange(of: editingSize) { wasEditing, isEditing in
                    if isEditing {
                        sizeBeforeEditing = inlineAdapter?.format.pointSize ?? style?.pointSize
                        if sizeMixed { sizeDraft = "" }
                    }
                    if wasEditing && !isEditing { commitSize() }
                }
                .onDisappear { commitSize() }
                .onExitCommand {
                    if updatesSizeWhileTyping { applyPointSize(sizeBeforeEditing, restoreFocus: false) }
                    sizeDraft = nil
                    editingSize = false
                }
                .help(reference)
                .accessibilityHint(reference)
            Text("pt")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            sizeButton("plus", tr("Increase Font Size"), step: 1)
        }
    }

    private func sizeButton(_ symbol: String, _ label: String, step: Double) -> some View {
        let range = EditorialTextStyle.pointSizeRange
        return Button {
            commitSize()
            editingSize = false
            let next = min(range.upperBound, max(range.lowerBound, effectiveSize + step))
            applyPointSize(next, restoreFocus: true)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 19, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!sizeMixed && sizeDraft == nil && (step < 0 ? effectiveSize <= range.lowerBound : effectiveSize >= range.upperBound))
        .accessibilityLabel(label)
        .help(label)
    }

    private var alignmentControl: some View {
        let resolved = style?.alignment ?? inherited.alignment ?? .left
        return HStack(spacing: 0) {
            ForEach(EditorialAlignment.allCases) { alignment in
                let info = alignmentInfo(alignment)
                let active = alignment == resolved
                Button { setBlock(\.alignment, to: alignment) } label: {
                    Image(systemName: info.icon)
                        .font(.system(size: 11, weight: active ? .semibold : .regular))
                        .foregroundStyle(active ? pine : Color.secondary)
                        .frame(width: 23, height: 22)
                        .background(active ? pine.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 4))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(info.label)
                .accessibilityAddTraits(active ? .isSelected : [])
                .help(info.label)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Alignment"))
        .contextMenu {
            Button(tr("Use Inherited Alignment")) { setBlock(\.alignment, to: nil) }
                .disabled(style?.alignment == nil)
        }
    }

    private var resetControl: some View {
        let label = tr("Reset to Inherited Settings")
        return Button {
            sizeDraft = nil
            editingSize = false
            style = nil
        } label: {
            Image(systemName: "arrow.counterclockwise")
                .font(.system(size: 11))
                .frame(width: 23, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(style == nil || style == EditorialTextStyle())
        .accessibilityLabel(label)
        .help(label)
    }

    private var effectiveSize: Double {
        if let inlineAdapter, let size = inlineAdapter.format.pointSize { return size }
        return style?.normalizedSize ?? inherited.normalizedSize ?? 12
    }

    private var formattedSize: String {
        effectiveSize.formatted(.number.grouping(.never).precision(.fractionLength(0...2))
            .locale(Locale(identifier: language)))
    }

    private func commitSize() {
        guard let draft = sizeDraft else { return }
        sizeDraft = nil
        applySize(draft)
    }

    private func applySize(_ draft: String) {
        let entry = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if entry == "—" { return }
        if entry.isEmpty {
            applyPointSize(nil, restoreFocus: false)
        } else if entry != formattedSize || sizeMixed {
            let separator = Locale(identifier: language).decimalSeparator ?? "."
            guard let number = Double(entry.replacingOccurrences(of: separator, with: ".")), number.isFinite else { return }
            let range = EditorialTextStyle.pointSizeRange
            let size = min(range.upperBound, max(range.lowerBound, number))
            if sizeMixed || style?.pointSize != nil || size != effectiveSize {
                applyPointSize(size, restoreFocus: false)
            }
        }
    }

    private func applyPointSize(_ size: Double?, restoreFocus: Bool) {
        if let inlineAdapter {
            inlineAdapter.apply { $0.pointSize = size }
            if restoreFocus { inlineAdapter.restoreFocus() }
        } else {
            setBlock(\.pointSize, to: size)
            onBlockAttributeCleared? { $0.pointSize = nil }
        }
    }

    private func setBlock<Value>(_ key: WritableKeyPath<EditorialTextStyle, Value?>, to value: Value?) {
        var updated = style ?? EditorialTextStyle()
        updated[keyPath: key] = value
        let next: EditorialTextStyle? = updated == EditorialTextStyle() ? nil : updated
        if next != style { style = next }
    }

    private func alignmentInfo(_ alignment: EditorialAlignment) -> (icon: String, label: String) {
        switch alignment {
        case .left: ("text.alignleft", tr("Align Left"))
        case .center: ("text.aligncenter", tr("Center"))
        case .right: ("text.alignright", tr("Align Right"))
        case .justified: ("text.justify", tr("Justify"))
        }
    }
}

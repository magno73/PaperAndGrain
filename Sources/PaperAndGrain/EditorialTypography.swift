import AppKit
import CoreText

enum EditorialAlignment: String, Codable, CaseIterable, Identifiable, Sendable {
    case left, center, right, justified
    var id: Self { self }

    var paragraphAlignment: NSTextAlignment {
        switch self {
        case .left: .left
        case .center: .center
        case .right: .right
        case .justified: .justified
        }
    }
}

struct EditorialTextStyle: Codable, Hashable, Sendable {
    static let pointSizeRange = 6.0...120.0
    static let lineSpacingRange = 0.8...2.0
    static let trackingRange = -2.0...10.0

    var fontName: String?
    var pointSize: Double?
    var alignment: EditorialAlignment?
    /// Text color as 0xRRGGBB; nil keeps the template's ink.
    var color: UInt32? = nil
    /// Line height multiple; nil keeps the template's leading.
    var lineSpacing: Double? = nil
    var bold: Bool? = nil
    var italic: Bool? = nil
    var underline: Bool? = nil
    var strikethrough: Bool? = nil
    /// Letter spacing (kerning) in points; nil keeps the template's tracking.
    var tracking: Double? = nil

    var normalizedLineSpacing: Double? {
        guard let lineSpacing, lineSpacing.isFinite else { return nil }
        return min(Self.lineSpacingRange.upperBound, max(Self.lineSpacingRange.lowerBound, lineSpacing))
    }

    var normalizedSize: Double? {
        guard let pointSize, pointSize.isFinite else { return nil }
        return min(Self.pointSizeRange.upperBound, max(Self.pointSizeRange.lowerBound, pointSize))
    }

    var normalizedTracking: Double? {
        guard let tracking, tracking.isFinite else { return nil }
        return min(Self.trackingRange.upperBound, max(Self.trackingRange.lowerBound, tracking))
    }

    func applying(_ overrides: Self?) -> Self {
        (overrides ?? Self()).inheriting(self)
    }

    func inheriting(_ base: Self?) -> Self {
        Self(fontName: fontName ?? base?.fontName,
             pointSize: normalizedSize ?? base?.normalizedSize,
             alignment: alignment ?? base?.alignment,
             color: color ?? base?.color,
             lineSpacing: normalizedLineSpacing ?? base?.normalizedLineSpacing,
             bold: bold ?? base?.bold,
             italic: italic ?? base?.italic,
             underline: underline ?? base?.underline,
             strikethrough: strikethrough ?? base?.strikethrough,
             tracking: normalizedTracking ?? base?.tracking)
    }
}

/// Character-level style overrides for a UTF-16 range inside a text string.
struct EditorialInlineStyle: Codable, Hashable, Sendable {
    var fontName: String? = nil
    var pointSize: Double? = nil
    var color: UInt32? = nil
    var bold: Bool? = nil
    var italic: Bool? = nil
    var underline: Bool? = nil
    var strikethrough: Bool? = nil
    var tracking: Double? = nil

    var isEmpty: Bool { self == Self() }

    var normalizedSize: Double? {
        guard let pointSize, pointSize.isFinite else { return nil }
        return min(EditorialTextStyle.pointSizeRange.upperBound, max(EditorialTextStyle.pointSizeRange.lowerBound, pointSize))
    }

    var normalizedTracking: Double? {
        guard let tracking, tracking.isFinite else { return nil }
        return min(EditorialTextStyle.trackingRange.upperBound, max(EditorialTextStyle.trackingRange.lowerBound, tracking))
    }

    func applying(_ overrides: Self) -> Self {
        Self(fontName: overrides.fontName ?? fontName,
             pointSize: overrides.pointSize ?? pointSize,
             color: overrides.color ?? color,
             bold: overrides.bold ?? bold,
             italic: overrides.italic ?? italic,
             underline: overrides.underline ?? underline,
             strikethrough: overrides.strikethrough ?? strikethrough,
             tracking: overrides.tracking ?? tracking)
    }
}

/// One styled span inside a text block, using UTF-16 offsets matching NSString / NSTextStorage / Core Text.
struct EditorialTextRun: Codable, Hashable, Sendable {
    var location: Int
    var length: Int
    var style: EditorialInlineStyle

    var end: Int { location + length }
    var nsRange: NSRange { NSRange(location: location, length: length) }
}

/// Pure operations on styled text runs, shared between Core Text/PDF rendering and live inline editing.
enum EditorialRichText {
    /// Summary of formatting across a selection range (or cursor typing state) for the Text inspector.
    struct SelectionFormat: Equatable, Sendable {
        var fontName: String?
        var fontMixed = false
        var pointSize: Double?
        var sizeMixed = false
        var color: UInt32?
        var colorMixed = false
        var bold: Bool?
        var boldMixed = false
        var italic: Bool?
        var italicMixed = false
        var underline: Bool?
        var underlineMixed = false
        var strikethrough: Bool?
        var strikethroughMixed = false
        var tracking: Double?
        var trackingMixed = false
    }

    /// Resolves a font name with optional bold/italic toggles via NSFontManager, falling back to
    /// synthetic obliqueness only when a family has no italic face.
    static func resolveFont(name: String, size: CGFloat, bold: Bool?, italic: Bool?) -> (font: NSFont, syntheticOblique: Bool) {
        let clampedSize = max(1, size)
        var font = NSFont(name: name, size: clampedSize) ?? NSFont.systemFont(ofSize: clampedSize)
        let manager = NSFontManager.shared
        var syntheticOblique = false

        if let bold {
            let hasBold = manager.traits(of: font).contains(.boldFontMask)
            if bold && !hasBold {
                let converted = manager.convert(font, toHaveTrait: .boldFontMask)
                font = converted
            } else if !bold && hasBold {
                let converted = manager.convert(font, toNotHaveTrait: .boldFontMask)
                font = converted
            }
        }
        if let italic {
            let hasItalic = manager.traits(of: font).contains(.italicFontMask)
            if italic && !hasItalic {
                let converted = manager.convert(font, toHaveTrait: .italicFontMask)
                if manager.traits(of: converted).contains(.italicFontMask) {
                    font = converted
                } else {
                    syntheticOblique = true
                }
            } else if !italic && hasItalic {
                let converted = manager.convert(font, toNotHaveTrait: .italicFontMask)
                font = converted
            }
        }
        return (font, syntheticOblique)
    }

    /// Whether a font's intrinsic face already carries bold or italic traits.
    static func fontTraits(of fontName: String) -> (bold: Bool, italic: Bool) {
        guard let font = NSFont(name: fontName, size: 12) else { return (false, false) }
        let traits = NSFontManager.shared.traits(of: font)
        return (traits.contains(.boldFontMask), traits.contains(.italicFontMask))
    }

    /// Clamps runs to `0..<textLength`, flattens overlaps (later runs win), drops empty styles and merges
    /// adjacent identical runs. Returns `nil` when no styled spans remain.
    static func normalized(_ runs: [EditorialTextRun]?, textLength: Int) -> [EditorialTextRun]? {
        guard let runs, !runs.isEmpty, textLength > 0 else { return nil }
        var clipped: [EditorialTextRun] = []
        var boundaries = Set<Int>()
        for run in runs where !run.style.isEmpty {
            let start = max(0, min(textLength, run.location))
            let end = max(start, min(textLength, run.location + run.length))
            guard end > start else { continue }
            clipped.append(EditorialTextRun(location: start, length: end - start, style: run.style))
            boundaries.insert(start)
            boundaries.insert(end)
        }
        guard !clipped.isEmpty else { return nil }
        let sorted = boundaries.sorted()
        var merged: [EditorialTextRun] = []
        for index in 0..<(sorted.count - 1) {
            let start = sorted[index]
            let end = sorted[index + 1]
            guard end > start else { continue }
            var combined = EditorialInlineStyle()
            for run in clipped where run.location <= start && run.end >= end {
                combined = combined.applying(run.style)
            }
            guard !combined.isEmpty else { continue }
            if let last = merged.last, last.end == start, last.style == combined {
                merged[merged.count - 1].length += end - start
            } else {
                merged.append(EditorialTextRun(location: start, length: end - start, style: combined))
            }
        }
        return merged.isEmpty ? nil : merged
    }

    /// Applies an inline style mutation to `range` while preserving all other styled spans.
    static func applying(_ mutate: (inout EditorialInlineStyle) -> Void, to range: NSRange,
                         in runs: [EditorialTextRun]?, textLength: Int) -> [EditorialTextRun]? {
        guard textLength > 0 else { return nil }
        let start = max(0, min(textLength, range.location))
        let end = max(start, min(textLength, range.location + range.length))
        guard end > start else { return normalized(runs, textLength: textLength) }

        let existing = normalized(runs, textLength: textLength) ?? []
        var boundaries = Set<Int>([start, end])
        for run in existing {
            boundaries.insert(run.location)
            boundaries.insert(run.end)
        }
        let sorted = boundaries.sorted()
        var result: [EditorialTextRun] = []
        for index in 0..<(sorted.count - 1) {
            let segStart = sorted[index]
            let segEnd = sorted[index + 1]
            guard segEnd > segStart else { continue }
            var style = existing.first(where: { $0.location <= segStart && $0.end >= segEnd })?.style ?? EditorialInlineStyle()
            if segStart >= start && segEnd <= end {
                mutate(&style)
            }
            if !style.isEmpty {
                result.append(EditorialTextRun(location: segStart, length: segEnd - segStart, style: style))
            }
        }
        return normalized(result, textLength: textLength)
    }

    /// Removes a specific attribute from all runs (used when applying a block-level change to the whole box).
    static func updatingAll(_ runs: [EditorialTextRun]?, textLength: Int,
                            _ mutate: (inout EditorialInlineStyle) -> Void) -> [EditorialTextRun]? {
        guard let runs, !runs.isEmpty else { return nil }
        let updated = runs.map { run -> EditorialTextRun in
            var copy = run
            mutate(&copy.style)
            return copy
        }
        return normalized(updated, textLength: textLength)
    }

    /// Adjusts UTF-16 run ranges after an edit from `oldText` to `newText`, using longest common prefix/suffix
    /// diffing. When `insertedStyle` is provided, newly inserted characters receive that style; otherwise they
    /// inherit the style of the character immediately preceding the insertion point.
    static func adjusted(_ runs: [EditorialTextRun]?, from oldText: String, to newText: String,
                         insertedStyle: EditorialInlineStyle? = nil) -> [EditorialTextRun]? {
        let oldNS = oldText as NSString
        let newNS = newText as NSString
        let oldLen = oldNS.length
        let newLen = newNS.length
        guard newLen > 0 else { return nil }
        guard oldText != newText else { return normalized(runs, textLength: newLen) }

        var prefix = 0
        let minLen = min(oldLen, newLen)
        while prefix < minLen && oldNS.character(at: prefix) == newNS.character(at: prefix) {
            prefix += 1
        }
        var suffix = 0
        while suffix < (minLen - prefix)
            && oldNS.character(at: oldLen - 1 - suffix) == newNS.character(at: newLen - 1 - suffix) {
            suffix += 1
        }

        let editStart = prefix
        let oldEditEnd = oldLen - suffix
        let newEditEnd = newLen - suffix
        let delta = newLen - oldLen
        let existing = normalized(runs, textLength: oldLen) ?? []

        var updated: [EditorialTextRun] = []
        for run in existing {
            // Segment strictly before edited region.
            if run.location < editStart {
                let beforeEnd = min(run.end, editStart)
                if beforeEnd > run.location {
                    updated.append(EditorialTextRun(location: run.location, length: beforeEnd - run.location, style: run.style))
                }
            }
            // Segment strictly after edited region, shifted by delta.
            if run.end > oldEditEnd {
                let afterStart = max(run.location, oldEditEnd)
                let shiftedStart = afterStart + delta
                let shiftedLength = run.end - afterStart
                if shiftedLength > 0 {
                    updated.append(EditorialTextRun(location: shiftedStart, length: shiftedLength, style: run.style))
                }
            }
        }

        if newEditEnd > editStart {
            let styleForInsert: EditorialInlineStyle
            if let insertedStyle {
                styleForInsert = insertedStyle
            } else if editStart > 0, let prev = existing.first(where: { $0.location < editStart && $0.end >= editStart }) {
                styleForInsert = prev.style
            } else if editStart < oldLen, let next = existing.first(where: { $0.location <= editStart && $0.end > editStart }) {
                styleForInsert = next.style
            } else {
                styleForInsert = EditorialInlineStyle()
            }
            if !styleForInsert.isEmpty {
                updated.append(EditorialTextRun(location: editStart, length: newEditEnd - editStart, style: styleForInsert))
            }
        }
        return normalized(updated, textLength: newLen)
    }

    /// Computes effective and mixed formatting state across `range` (or `typingStyle` when `range.length == 0`).
    static func inspect(range: NSRange, in runs: [EditorialTextRun]?, textLength: Int,
                        baseFont: String, baseSize: Double, baseColor: UInt32,
                        baseBold: Bool?, baseItalic: Bool?, baseUnderline: Bool?,
                        baseStrikethrough: Bool?, baseTracking: Double,
                        typingStyle: EditorialInlineStyle? = nil) -> SelectionFormat {
        func resolved(_ inline: EditorialInlineStyle) -> (font: String, size: Double, color: UInt32, bold: Bool, italic: Bool, underline: Bool, strike: Bool, tracking: Double) {
            let font = inline.fontName ?? baseFont
            let intrinsic = fontTraits(of: font)
            let effectiveBold = inline.bold ?? baseBold ?? intrinsic.bold
            let effectiveItalic = inline.italic ?? baseItalic ?? intrinsic.italic
            return (
                font: font,
                size: inline.normalizedSize ?? baseSize,
                color: inline.color ?? baseColor,
                bold: effectiveBold,
                italic: effectiveItalic,
                underline: inline.underline ?? baseUnderline ?? false,
                strike: inline.strikethrough ?? baseStrikethrough ?? false,
                tracking: inline.normalizedTracking ?? baseTracking
            )
        }

        let existing = normalized(runs, textLength: textLength) ?? []
        if range.length == 0 {
            let inline: EditorialInlineStyle
            if let typingStyle {
                inline = typingStyle
            } else if range.location > 0,
                      let prev = existing.first(where: { $0.location < range.location && $0.end >= range.location }) {
                inline = prev.style
            } else if range.location < textLength,
                      let at = existing.first(where: { $0.location <= range.location && $0.end > range.location }) {
                inline = at.style
            } else {
                inline = EditorialInlineStyle()
            }
            let r = resolved(inline)
            return SelectionFormat(fontName: r.font, pointSize: r.size, color: r.color,
                                   bold: r.bold, italic: r.italic, underline: r.underline,
                                   strikethrough: r.strike, tracking: r.tracking)
        }

        let start = max(0, min(textLength, range.location))
        let end = max(start, min(textLength, range.location + range.length))
        guard end > start else {
            return inspect(range: NSRange(location: start, length: 0), in: runs, textLength: textLength,
                           baseFont: baseFont, baseSize: baseSize, baseColor: baseColor,
                           baseBold: baseBold, baseItalic: baseItalic, baseUnderline: baseUnderline,
                           baseStrikethrough: baseStrikethrough, baseTracking: baseTracking,
                           typingStyle: typingStyle)
        }

        var boundaries = Set<Int>([start, end])
        for run in existing where run.end > start && run.location < end {
            boundaries.insert(max(start, run.location))
            boundaries.insert(min(end, run.end))
        }
        let sorted = boundaries.sorted()
        var samples: [(font: String, size: Double, color: UInt32, bold: Bool, italic: Bool, underline: Bool, strike: Bool, tracking: Double)] = []
        for index in 0..<(sorted.count - 1) {
            let segStart = sorted[index]
            let segEnd = sorted[index + 1]
            guard segEnd > segStart else { continue }
            let inline = existing.first(where: { $0.location <= segStart && $0.end >= segEnd })?.style ?? EditorialInlineStyle()
            samples.append(resolved(inline))
        }
        guard let first = samples.first else { return SelectionFormat() }
        var format = SelectionFormat(fontName: first.font, pointSize: first.size, color: first.color,
                                     bold: first.bold, italic: first.italic, underline: first.underline,
                                     strikethrough: first.strike, tracking: first.tracking)
        for sample in samples.dropFirst() {
            if sample.font != first.font { format.fontMixed = true; format.fontName = nil }
            if abs(sample.size - first.size) > 0.01 { format.sizeMixed = true; format.pointSize = nil }
            if sample.color != first.color { format.colorMixed = true; format.color = nil }
            if sample.bold != first.bold { format.boldMixed = true; format.bold = nil }
            if sample.italic != first.italic { format.italicMixed = true; format.italic = nil }
            if sample.underline != first.underline { format.underlineMixed = true; format.underline = nil }
            if sample.strike != first.strike { format.strikethroughMixed = true; format.strikethrough = nil }
            if abs(sample.tracking - first.tracking) > 0.01 { format.trackingMixed = true; format.tracking = nil }
        }
        return format
    }

    /// Applies inline runs onto `attributed` starting at UTF-16 `offset`, used identically by
    /// Core Text / PDF (`scale = 1`, `CGColor`) and `CanvasTextEditor` (`scale`, `NSColor`).
    static func applyRuns(_ runs: [EditorialTextRun]?, to attributed: NSMutableAttributedString,
                          offset: Int = 0, textLength: Int,
                          baseFont: String, baseSize: Double, baseColor: UInt32,
                          baseBold: Bool?, baseItalic: Bool?, baseUnderline: Bool?,
                          baseStrikethrough: Bool?, baseTracking: Double,
                          scale: CGFloat = 1, useCoreTextKeys: Bool = true) {
        guard let normalized = normalized(runs, textLength: textLength), !normalized.isEmpty else { return }
        for run in normalized {
            let targetRange = NSRange(location: offset + run.location, length: run.length)
            guard NSMaxRange(targetRange) <= attributed.length else { continue }
            let style = run.style
            let fontName = style.fontName ?? baseFont
            let pointSize = (style.normalizedSize ?? baseSize) * Double(scale)
            let resolved = resolveFont(name: fontName, size: CGFloat(pointSize),
                                       bold: style.bold ?? baseBold, italic: style.italic ?? baseItalic)
            let fontKey: NSAttributedString.Key = useCoreTextKeys
                ? NSAttributedString.Key(kCTFontAttributeName as String) : .font
            attributed.addAttribute(fontKey, value: resolved.font, range: targetRange)
            if resolved.syntheticOblique {
                attributed.addAttribute(.obliqueness, value: NSNumber(value: 0.18), range: targetRange)
            } else {
                attributed.removeAttribute(.obliqueness, range: targetRange)
            }
            if let rgb = style.color {
                let cgColor = EditorialStyle.color(rgb)
                if useCoreTextKeys {
                    attributed.addAttribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String),
                                            value: cgColor, range: targetRange)
                } else {
                    attributed.addAttribute(.foregroundColor, value: NSColor(cgColor: cgColor) ?? NSColor.labelColor,
                                            range: targetRange)
                }
            }
            if let underline = style.underline {
                if underline {
                    attributed.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: targetRange)
                } else {
                    attributed.removeAttribute(.underlineStyle, range: targetRange)
                }
            }
            if let strike = style.strikethrough {
                if strike {
                    attributed.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: targetRange)
                } else {
                    attributed.removeAttribute(.strikethroughStyle, range: targetRange)
                }
            }
            if let tracking = style.normalizedTracking {
                let kernKey: NSAttributedString.Key = useCoreTextKeys
                    ? NSAttributedString.Key(kCTKernAttributeName as String) : .kern
                attributed.addAttribute(kernKey, value: tracking * Double(scale), range: targetRange)
            }
        }
    }
}

struct EditorialTypography: Codable, Hashable, Sendable {
    var title: EditorialTextStyle?
    var body: EditorialTextStyle?
    /// The book's caption style (`Book.typography` only); absent in older books.
    var caption: EditorialTextStyle? = nil

    /// True when no style is set, so the book can store nil instead.
    var isEmpty: Bool { title == nil && body == nil && caption == nil }
}

extension Book {
    func titleStyle(for page: BookPage) -> EditorialTextStyle {
        (page.typography?.title ?? EditorialTextStyle()).inheriting(typography?.title)
    }

    func bodyStyle(for page: BookPage) -> EditorialTextStyle {
        (page.typography?.body ?? EditorialTextStyle()).inheriting(typography?.body)
    }

    func bodyStyle(for box: PageTextBox) -> EditorialTextStyle {
        (box.typography ?? EditorialTextStyle()).inheriting(typography?.body)
    }

    /// The book's changes to the template's caption style. Captions have one style per book.
    var captionStyle: EditorialTextStyle { typography?.caption ?? EditorialTextStyle() }

    func coverTextStyle(front: Bool) -> EditorialTextStyle {
        let face = front ? cover?.typography?.title : cover?.typography?.body
        return (face ?? EditorialTextStyle()).inheriting(front ? typography?.title : typography?.body)
    }
}

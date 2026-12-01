import Foundation
import CoreGraphics

struct PhotoLocation: Codable, Hashable, Sendable {
    let name: String?
    let latitude: Double?
    let longitude: Double?

    init(name: String? = nil, latitude: Double? = nil, longitude: Double? = nil) {
        let label = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = label?.isEmpty == false ? label : nil
        if let latitude, let longitude, (-90...90).contains(latitude), (-180...180).contains(longitude) {
            self.latitude = latitude
            self.longitude = longitude
        } else {
            self.latitude = nil
            self.longitude = nil
        }
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(name: values.decodeIfPresent(String.self, forKey: .name),
                      latitude: values.decodeIfPresent(Double.self, forKey: .latitude),
                      longitude: values.decodeIfPresent(Double.self, forKey: .longitude))
    }

    var hasMetadata: Bool { name != nil || latitude != nil }
}

struct BookPhoto: Identifiable, Codable, Hashable, Sendable {
    var id: UUID = UUID()
    var name: String
    var sourceID: String? = nil
    var capturedAt: Date? = nil
    var filename: String
    var pixelWidth: Int
    var pixelHeight: Int
    var analysis: PhotoAnalysis? = nil
    var film: FilmSettings? = nil
    var adjustments: PhotoAdjustments? = nil
    var location: PhotoLocation? = nil
    /// Text printed with the photo wherever it is placed; absent in older books.
    var caption: String? = nil

    /// The caption without surrounding blanks, or nil when there is nothing to print.
    var printedCaption: String? {
        let text = caption?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }
}

enum PageLayout: String, Codable, CaseIterable, Identifiable, Sendable {
    case gallery, text, mixed, fullPage, fullSpread
    var id: Self { self }
}

enum PageTextPlacement: String, Codable, Hashable, Sendable {
    case below, beside
}

struct BookPage: Identifiable, Hashable, Sendable {
    var id = UUID()
    var layout: PageLayout = .gallery
    var photoIDs: [UUID] = []
    var text = ""
    /// Normalized alignment along the axis cropped by a full-bleed photo.
    var framing: Double? = nil
    var textPlacement: PageTextPlacement? = nil
    var heading: String? = nil
    var photoPlacements: [UUID: PhotoPlacement]? = nil
    var textBoxes: [PageTextBox]? = nil
    var arrangement: PageArrangement? = nil
    var typography: EditorialTypography? = nil
    /// Back-to-front order chosen by the author; nil keeps photos under text.
    var layerOrder: [PageLayer]? = nil

    var titleFrame: PageRect? = nil
    var storyFrame: PageRect? = nil
    var storyBackdropFrames: [PageRect]? = nil
    /// Character-level inline formatting runs for heading and story; absent in older books.
    var headingRuns: [EditorialTextRun]? = nil
    var storyRuns: [EditorialTextRun]? = nil
    /// The settings of a map page (`PageArrangement.map`, `.mapAboveText`); absent in older books.
    var map: PageMap? = nil

    mutating func freezeStoryBackdrop(_ backdrops: [CGRect], in bounds: CGRect) {
        guard storyBackdropFrames == nil, !bounds.isEmpty else { return }
        let visible = backdrops.filter { !$0.isEmpty }
        if !visible.isEmpty { storyBackdropFrames = visible.map { PageRect($0, in: bounds) } }
    }

    mutating func moveStoryGroup(by translation: CGSize, blocks: [PageComposition.TextBlock],
                                 backdrops: [CGRect], in bounds: CGRect) {
        guard hasStoryText, !bounds.isEmpty, translation.width.isFinite, translation.height.isFinite,
              translation != .zero else { return }
        let parts = blocks.filter { $0.role != .combined && !$0.frame.isEmpty }
        guard !parts.isEmpty else { return }
        let backgrounds = backdrops.filter { !$0.isEmpty }
        let extent = (parts.map(\.frame) + backgrounds).reduce(CGRect.null) { $0.union($1) }
        func limit(_ delta: CGFloat, lower: CGFloat, upper: CGFloat) -> CGFloat {
            guard lower <= upper else { return 0 }
            return min(upper, max(lower, delta))
        }
        let dx = limit(translation.width, lower: bounds.minX - extent.minX, upper: bounds.maxX - extent.maxX)
        let dy = limit(translation.height, lower: bounds.minY - extent.minY, upper: bounds.maxY - extent.maxY)
        guard dx != 0 || dy != 0 else { return }
        func translated(_ frame: CGRect) -> PageRect { PageRect(frame.offsetBy(dx: dx, dy: dy), in: bounds) }
        for part in parts {
            switch part.role {
            case .title: titleFrame = translated(part.frame)
            case .body: storyFrame = translated(part.frame)
            case .combined: break
            }
        }
        if !backgrounds.isEmpty { storyBackdropFrames = backgrounds.map(translated) }
    }

    /// Resizes the story panel and its text blocks together inside `bounds`.
    /// When a single template backdrop contains the blocks, padding is preserved and text reflows to the new box.
    mutating func resizeStoryGroup(from original: CGRect, to destination: CGRect,
                                   blocks: [PageComposition.TextBlock], backdrops: [CGRect], in bounds: CGRect) {
        guard hasStoryText, !bounds.isEmpty, !original.isEmpty, original.width > 0, original.height > 0,
              destination.minX.isFinite, destination.minY.isFinite,
              destination.width.isFinite, destination.height.isFinite else { return }
        let target = destination.intersection(bounds)
        guard target.width >= 1, target.height >= 1 else { return }
        if abs(target.minX - original.minX) < 0.001, abs(target.minY - original.minY) < 0.001,
           abs(target.width - original.width) < 0.001, abs(target.height - original.height) < 0.001 { return }
        let parts = blocks.filter { $0.role != .combined && !$0.frame.isEmpty }
        guard !parts.isEmpty else { return }
        let backgrounds = backdrops.filter { !$0.isEmpty }

        if backgrounds.count == 1, let panel = backgrounds.first,
           abs(panel.minX - original.minX) <= 1, abs(panel.minY - original.minY) <= 1,
           abs(panel.maxX - original.maxX) <= 1, abs(panel.maxY - original.maxY) <= 1,
           parts.allSatisfy({ panel.insetBy(dx: -1, dy: -1).contains($0.frame) }) {
            let titlePart = parts.first { $0.role == .title }
            let bodyPart = parts.first { $0.role == .body }
            if titlePart == nil || bodyPart == nil || (titlePart!.frame.minY <= bodyPart!.frame.minY) {
                storyBackdropFrames = [PageRect(target, in: bounds).clamped]
                let oldLeft = parts.map { max(0, $0.frame.minX - panel.minX) }.min() ?? 0
                let oldRight = parts.map { max(0, panel.maxX - $0.frame.maxX) }.min() ?? 0
                let left = min(oldLeft, target.width * 0.25)
                let right = min(oldRight, target.width * 0.25)
                let innerX = target.minX + left
                let innerWidth = max(1, target.width - left - right)

                let topMost = parts.map(\.frame.minY).min() ?? panel.minY
                let bottomMost = parts.map(\.frame.maxY).max() ?? panel.maxY
                let oldTop = max(0, topMost - panel.minY)
                let oldBottom = max(0, panel.maxY - bottomMost)
                let top = min(oldTop, target.height * 0.25)
                let bottom = min(min(oldTop, oldBottom), target.height * 0.25)
                let availableHeight = max(1, target.height - top - bottom)

                if let titlePart, let bodyPart {
                    let rawGap = max(0, bodyPart.frame.minY - titlePart.frame.maxY)
                    let gap = min(rawGap, availableHeight * 0.15)
                    let desiredTitle = titlePart.text.length > 0
                        ? max(16, EditorialTypesetter.requiredHeight(titlePart.text, width: innerWidth))
                        : titlePart.frame.height
                    let minBody = min(22, availableHeight * 0.35)
                    let maxTitle = max(1, availableHeight - gap - minBody)
                    let titleHeight = min(desiredTitle, maxTitle)
                    let titleRect = CGRect(x: innerX, y: target.minY + top, width: innerWidth, height: titleHeight)
                    let bodyTop = min(target.maxY - bottom - 1, titleRect.maxY + gap)
                    let bodyHeight = max(1, target.maxY - bottom - bodyTop)
                    let bodyRect = CGRect(x: innerX, y: bodyTop, width: innerWidth, height: bodyHeight)
                    titleFrame = PageRect(titleRect, in: bounds).clamped
                    storyFrame = PageRect(bodyRect, in: bounds).clamped
                } else if titlePart != nil {
                    let rect = CGRect(x: innerX, y: target.minY + top, width: innerWidth, height: availableHeight)
                    titleFrame = PageRect(rect, in: bounds).clamped
                } else if bodyPart != nil {
                    let rect = CGRect(x: innerX, y: target.minY + top, width: innerWidth, height: availableHeight)
                    storyFrame = PageRect(rect, in: bounds).clamped
                }
                return
            }
        }

        let sx = target.width / original.width
        let sy = target.height / original.height
        func mapped(_ rect: CGRect) -> PageRect {
            let projected = CGRect(x: target.minX + (rect.minX - original.minX) * sx,
                                   y: target.minY + (rect.minY - original.minY) * sy,
                                   width: max(1, rect.width * sx),
                                   height: max(1, rect.height * sy))
            let clipped = projected.intersection(bounds)
            let safe = clipped.isEmpty ? projected : clipped
            return PageRect(safe, in: bounds).clamped
        }
        for part in parts {
            switch part.role {
            case .title: titleFrame = mapped(part.frame)
            case .body: storyFrame = mapped(part.frame)
            case .combined: break
            }
        }
        if !backgrounds.isEmpty { storyBackdropFrames = backgrounds.map(mapped) }
    }

    mutating func placePhotoAcrossSpread(_ id: UUID) {
        let previous = photoIDs.first
        photoIDs.removeAll { $0 == id }
        photoIDs.insert(id, at: 0)
        var placements = photoPlacements ?? [:]
        for photoID in Set([previous, id].compactMap { $0 }) {
            placements[photoID] = placements[photoID]?.withoutFrame
        }
        photoPlacements = placements.isEmpty ? nil : placements
    }

    var effectiveLayout: PageLayout { arrangement?.layout ?? layout }
    var hasStoryText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !(heading ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

struct BookFormat: Codable, Hashable, Sendable {
    var widthMM: Double
    var heightMM: Double
    static let square = Self(widthMM: 210, heightMM: 210)
    static let landscape = Self(widthMM: 300, heightMM: 200)
    static let portrait = Self(widthMM: 200, heightMM: 300)
}

struct Book: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var title: String
    var format: BookFormat = .square
    var photos: [BookPhoto] = []
    var pages: [BookPage] = []
    var schemaVersion = 1
    var film: FilmSettings? = nil
    var printSettings: PrintSettings? = nil
    var cover: BookCover? = nil
    var template: BookTemplate? = nil
    var typography: EditorialTypography? = nil
    var showPageNumbers: Bool? = nil
    /// Words the author told the spelling check to leave alone in this book (**Ignore in This Book**).
    var ignoredSpellings: [String]? = nil
    /// Manifest revision of the app that last wrote the book (`Workspace.writerVersion`); absent in older books.
    var writerVersion: Int? = nil

    var editorialStyle: EditorialStyle { template?.style ?? .classic }

    func photo(_ id: UUID) -> BookPhoto? { photos.first { $0.id == id } }

    func effectiveFilm(for photo: BookPhoto) -> FilmSettings {
        photo.film ?? film ?? FilmSettings()
    }

    var contentInsetPoints: Double {
        let scale = 72.0 / 25.4
        let shortestSide = min(format.widthMM, format.heightMM) * scale
        let printInset = printSettings.map { $0.safeMM * scale } ?? min(30, shortestSide * 0.11)
        let raw = max(printInset, shortestSide * editorialStyle.insetFraction)
        return raw.isFinite ? max(0, raw) : 0
    }

    mutating func autoLayout() {
        let ordered = photos.enumerated().sorted { lhs, rhs in
            let left = lhs.element.capturedAt ?? .distantFuture
            let right = rhs.element.capturedAt ?? .distantFuture
            return left == right ? lhs.offset < rhs.offset : left < right
        }
        var result: [BookPage] = []
        var batch: [UUID] = []
        var previousDay: Date?
        let calendar = Calendar.current
        for entry in ordered {
            let day = entry.element.capturedAt.map { calendar.startOfDay(for: $0) }
            if !batch.isEmpty && (batch.count == 4 || day != previousDay) {
                result.append(BookPage(photoIDs: batch))
                batch.removeAll(keepingCapacity: true)
            }
            batch.append(entry.element.id)
            previousDay = day
        }
        if !batch.isEmpty { result.append(BookPage(photoIDs: batch)) }
        pages = result
    }
}

enum BookLayoutGeometry {
    static func mixedArea(in rect: CGRect, placement: PageTextPlacement?, spacing: Double) -> (photo: CGRect, text: CGRect) {
        if placement == .beside {
            let boundary = rect.minX + rect.width * 0.60
            let gap = min(spacing, rect.width * 0.12)
            return (CGRect(x: rect.minX, y: rect.minY, width: boundary - rect.minX, height: rect.height),
                    CGRect(x: boundary + gap, y: rect.minY, width: rect.maxX - boundary - gap, height: rect.height))
        }
        let boundary = rect.minY + rect.height * 0.57
        let gap = min(spacing, rect.height * 0.12)
        return (CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: boundary - rect.minY),
                CGRect(x: rect.minX, y: boundary + gap, width: rect.width, height: rect.maxY - boundary - gap))
    }

    /// `captionBand` is kept free under each row, for captions below the photos; 0 lays out as before.
    static func rectangles(for ratios: [Double], in rect: CGRect, gap: Double, captionBand: Double = 0) -> [CGRect] {
        guard !ratios.isEmpty, rect.width > 0, rect.height > 0 else { return [] }
        let aspects = ratios.map { $0.isFinite && $0 > 0 ? min(100, max(0.01, $0)) : 1 }
        let count = aspects.count
        let spacing = min(max(0, gap), min(rect.width, rect.height) / Double(count))
        let meanAspect = aspects.reduce(0, +) / Double(count)
        let idealRows = sqrt(Double(count) * meanAspect * rect.height / rect.width)
        let rows = Int(min(Double(count), max(1, idealRows.rounded())))
        var rowSizes: [(Range<Int>, Double)] = []
        var start = 0
        for row in 0..<rows {
            let length = count / rows + (row < count % rows ? 1 : 0)
            let range = start..<(start + length)
            let width = rect.width - spacing * Double(length - 1)
            rowSizes.append((range, width / aspects[range].reduce(0, +)))
            start += length
        }
        let height = rowSizes.reduce(0) { $0 + $1.1 }
        let gutters = spacing * Double(rows - 1)
        let bands = captionBand * Double(rows)
        let scale = height > 0 ? max(0, min(1, (rect.height - gutters - bands) / height)) : 0
        var y = rect.midY - (height * scale + bands + gutters) / 2
        var frames: [CGRect] = []
        for (range, naturalHeight) in rowSizes {
            let h = naturalHeight * scale
            let rowWidth = aspects[range].reduce(0, +) * h + Double(range.count - 1) * spacing
            var x = rect.midX - rowWidth / 2
            for aspect in aspects[range] {
                let width = aspect * h
                frames.append(CGRect(x: x, y: y, width: width, height: h))
                x += width + spacing
            }
            y += h + captionBand + spacing
        }
        return frames
    }
}

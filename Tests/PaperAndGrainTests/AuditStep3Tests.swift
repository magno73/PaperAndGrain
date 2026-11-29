import CoreGraphics
import SwiftUI
import XCTest
@testable import PaperAndGrain

final class AuditStep3Tests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaperAndGrain-Step3-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
    }

    func testInstallICCProfileRepairsCorruptedExistingCopy() throws {
        let bundled = try XCTUnwrap(ICCProfileSources.bundled.first)
        let data = try XCTUnwrap(ICCProfileSources.bundledData(bundled))
        let reference = try BookStorage.iccProfileReference(data, named: bundled.filename, id: bundled.id)
        let destination = BookStorage.profileURL(filename: reference.filename, in: scratch)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("corrupted-bytes".utf8).write(to: destination)

        try BookStorage.installICCProfile(data, as: reference, in: scratch)
        let repaired = try Data(contentsOf: destination)
        XCTAssertEqual(ICCProfileInfo(repaired)?.sha256, reference.sha256)
    }

    func testColorSwatchesRGBClampsExtendedRangeValues() {
        let wide = Color(NSColor(colorSpace: .extendedSRGB, components: [1.35, -0.25, 0.5, 1.0], count: 4))
        XCTAssertEqual(ColorSwatches.rgb(wide), 0xFF0080)
    }

    func testLayoutRectanglesAndCompositionClampExtremeInsets() {
        let frames = BookLayoutGeometry.rectangles(for: [1.5, 1.5, 1.5], in: CGRect(x: 0, y: 0, width: 100, height: 20),
                                                   gap: 8, captionBand: 30)
        XCTAssertEqual(frames.count, 3)
        for frame in frames {
            XCTAssertGreaterThanOrEqual(frame.height, 0)
            XCTAssertGreaterThanOrEqual(frame.width, 0)
        }

        var book = Book(title: "Small", format: BookFormat(widthMM: 80, heightMM: 80))
        book.printSettings = PrintSettings(bleedMM: 3, safeMM: 50)
        let page = BookPage(layout: .text, text: "Hello")
        book.pages = [page]
        let composition = PageComposition(page: page, book: book)
        XCTAssertGreaterThan(composition.story?.width ?? 0, 0)
        XCTAssertGreaterThan(composition.story?.height ?? 0, 0)
    }

    func testCoverGeometryCapsTitleFrameInsidePanel() {
        for template in BookTemplate.allCases {
            var book = Book(title: "A Long Travel Photobook Title", template: template)
            book.cover = BookCover(title: book.title)
            let geometry = BookCoverGeometry(book: book, front: true)
            let inset = min(book.contentInsetPoints, max(0, min(geometry.bounds.width, geometry.bounds.height) / 2 - 1))
            let panel = geometry.bounds.insetBy(dx: inset, dy: inset)
            if let titleFrame = geometry.titleFrame {
                XCTAssertGreaterThanOrEqual(titleFrame.height, 0, "\(template)")
                XCTAssertLessThanOrEqual(titleFrame.maxY, panel.maxY + 0.5, "\(template)")
            }
        }
    }

    func testInsideCaptionStaysInsideMarginPhoto() throws {
        var photo = BookPhoto(name: "a.jpg", filename: "a.jpg", pixelWidth: 400, pixelHeight: 300)
        photo.caption = "Edge caption"
        var page = BookPage(layout: .gallery, photoIDs: [photo.id])
        // Place photo near the bottom edge, below the safe margin.
        page.photoPlacements = [photo.id: PhotoPlacement(
            frame: PageRect(x: 0.2, y: 0.90, width: 0.5, height: 0.09),
            captionPosition: .inside
        )]
        var book = Book(title: "T", photos: [photo], pages: [page])
        book.printSettings = PrintSettings(bleedMM: 3, safeMM: 15)
        let composition = PageComposition(page: page, book: book)
        let caption = try XCTUnwrap(composition.caption(for: photo.id))
        let photoFrame = try XCTUnwrap(composition.photos.first?.frame)
        XCTAssertGreaterThanOrEqual(caption.frame.minY, photoFrame.minY - 0.5)
        XCTAssertLessThanOrEqual(caption.frame.maxY, photoFrame.maxY + 0.5)
    }

    func testMapFixesZeroKeyOffscreenLabelsWaitingPhotosAndNonFiniteOffset() {
        XCTAssertEqual(MapLabel.key(for: MapCoordinate(longitude: -0.001, latitude: -0.001)), "0.00,0.00")

        let region = MapGeometry.region(for: [MapCoordinate(longitude: 12.5, latitude: 41.9)],
                                        aspect: 1.0, zoom: 2.0, offset: CGSize(width: CGFloat.nan, height: CGFloat.infinity))
        XCTAssertNotNil(region)
        XCTAssertTrue(region!.minX.isFinite && region!.maxY.isFinite)

        let placed = MapGeometry.placeLabels(
            dots: [CGPoint(x: -4, y: 50), CGPoint(x: 50, y: 50)],
            sizes: [CGSize(width: 30, height: 12), CGSize(width: 30, height: 12)],
            importance: [5, 1],
            frame: CGRect(x: 0, y: 0, width: 100, height: 100),
            dotRadius: 2.4, gap: 3
        )
        XCTAssertNil(placed[0], "off-screen dot must not project a floating label inside the map")
        XCTAssertNotNil(placed[1])

        var shown = BookPhoto(name: "a.jpg", filename: "a.jpg", pixelWidth: 100, pixelHeight: 100)
        shown.location = PhotoLocation(name: "Rome", latitude: 41.9, longitude: 12.5)
        var waiting = BookPhoto(name: "b.jpg", filename: "b.jpg", pixelWidth: 100, pixelHeight: 100)
        waiting.location = PhotoLocation(name: "Milan", latitude: 45.46, longitude: 9.19)
        let single = BookPage(layout: .fullPage, photoIDs: [shown.id, waiting.id], arrangement: .fullBleed)
        let book = Book(title: "Trip", photos: [shown, waiting], pages: [single])
        let located = MapComposition.locatedPhotos(book, settings: PageMap(photos: .placed))
        XCTAssertEqual(located.map { $0.photo.id }, [shown.id], "waiting photos are not placed on the page")
    }

    func testBookSpellingSkipsHiddenStoryAndHiddenCaptionAndFormatsPunctuationContext() {
        var photo = BookPhoto(name: "a.jpg", filename: "a.jpg", pixelWidth: 400, pixelHeight: 300)
        photo.caption = "Cielo sbagliatto"
        var page1 = BookPage(layout: .gallery, photoIDs: [photo.id], text: "Hidden gallery story", heading: "Hidden title")
        page1.photoPlacements = [photo.id: PhotoPlacement(captionPosition: .hidden)]
        let page2 = BookPage(layout: .gallery, photoIDs: [photo.id])
        let book = Book(title: "T", photos: [photo], pages: [page1, page2])

        let texts = BookSpelling.texts(of: book)
        XCTAssertFalse(texts.contains { $0.target == .story }, "unshown story on gallery page is skipped")
        let captions = texts.filter { $0.target == .caption(photo.id) }
        XCTAssertEqual(captions.count, 1)
        XCTAssertEqual(captions.first?.pageID, page2.id, "hidden caption on page 1 does not suppress visible caption on page 2")

        let text = "Siamo andati nell'sbagliatto, poi casa"
        let range = (text as NSString).range(of: "sbagliatto")
        XCTAssertEqual(BookSpelling.context(of: range, in: text), "Siamo andati nell'sbagliatto, poi casa")
        XCTAssertEqual(SystemSpellChecker.candidateLanguages(for: "Etosha Park"), ["it", "en"])
    }

    func testSpreadsLeavesStayEvenAndPrintProfileValidatesFilenames() throws {
        let pages = [BookPage(layout: .gallery), BookPage(layout: .gallery), BookPage(layout: .gallery)]
        let settings = PrintSettings(bleedMM: 3, safeMM: 10, targetPPI: 150, spreads: true, firstPageOnRight: true)
        var spreadBook = Book(title: "Spreads", pages: pages)
        spreadBook.printSettings = settings
        let spreadOut = scratch.appendingPathComponent("SpreadsOut", isDirectory: true)
        try BookPDF.writePrint(spreadBook, directory: scratch, to: spreadOut)
        XCTAssertTrue(FileManager.default.fileExists(atPath: spreadOut.appendingPathComponent("Interior.pdf").path))

        let pixart = try XCTUnwrap(PrintProfileCatalog.bundled.profiles.first)
        var bad = pixart
        bad.files.interior = "../escape.pdf"
        XCTAssertFalse(bad.problems.isEmpty)
        var duplicate = pixart
        duplicate.files.arrangement = .separate
        duplicate.files.interior = "book.pdf"
        duplicate.files.cover = "Book.pdf"
        XCTAssertFalse(duplicate.problems.isEmpty)

        var book = Book(title: "T")
        book.printSettings = PrintSettings(bleedMM: 3, safeMM: 1, targetPPI: 300)
        let plan = PrintPlan(profile: pixart, sizeID: pixart.sizes[0].id, paperID: nil)
        let resolved = plan.interiorSettings(for: book)
        XCTAssertGreaterThan(resolved.safeMM, 1)
    }

    func testLibraryHitFramesRespectExcludedBadge() {
        let id = UUID()
        var frames = LibraryPhotoFrames(viewport: CGRect(x: 0, y: 0, width: 200, height: 100),
                                        tiles: [id: CGRect(x: 10, y: 10, width: 80, height: 76)],
                                        excluded: [CGRect(x: 65, y: 12, width: 22, height: 16)])
        XCTAssertEqual(frames.photo(at: CGPoint(x: 30, y: 40)), id)
        XCTAssertNil(frames.photo(at: CGPoint(x: 75, y: 20)), "clicking inside stack badge must not hit tile")
        frames.excluded = []
        XCTAssertEqual(frames.photo(at: CGPoint(x: 75, y: 20)), id)
    }

    func testPhotoRelinkToleratesOneSecondCaptureDateDrift() {
        let base = Date(timeIntervalSince1970: 1_700_000_000.4)
        let photo = BookPhoto(name: "IMG_0001.JPG", capturedAt: base, filename: "p.jpg", pixelWidth: 4000, pixelHeight: 3000)
        let a = URL(fileURLWithPath: "/tmp/a/IMG_0001.JPG")
        let b = URL(fileURLWithPath: "/tmp/b/IMG_0001.JPG")
        let matching = PhotoRelink.match(missing: [photo], files: [a, b]) { url in
            if url == a { return (1000, 1000, base.addingTimeInterval(0.6)) }
            return (1000, 1000, base.addingTimeInterval(3600))
        }
        XCTAssertEqual(matching.matches[photo.id], a)
        XCTAssertTrue(matching.ambiguous.isEmpty)
    }

    func testCLIEditingValidationProtectsWriterVersionAndMapInvariants() throws {
        let package = scratch.appendingPathComponent("CLI.papergrain", isDirectory: true)
        var book = Book(title: "CLI", pages: [BookPage(layout: .gallery)])
        book.writerVersion = Workspace.writerVersion
        try BookStorage.write(book, to: package)

        func runPatch(_ json: String, name: String) throws {
            let patchURL = scratch.appendingPathComponent("\(name).json")
            try Data(json.utf8).write(to: patchURL)
            let out = scratch.appendingPathComponent("\(name).papergrain", isDirectory: true)
            _ = try BookCLIEditing.patch(source: package, patchURL: patchURL, output: out)
        }

        XCTAssertThrowsError(try runPatch(#"[{"op":"replace","path":"/writerVersion","value":99}]"#, name: "Out1"))
        XCTAssertThrowsError(try runPatch(#"[{"op":"add","path":"/pages/0/map","value":{"zoom":2}}]"#, name: "Out2"))
        XCTAssertThrowsError(try runPatch(
            #"[{"op":"add","path":"/pages/0/arrangement","value":"map"},{"op":"add","path":"/pages/0/map","value":{"centerOffset":{"x":9,"y":0}}}]"#,
            name: "Out3"
        ))
    }
}

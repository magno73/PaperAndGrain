import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import PaperAndGrain

final class AuditStep4Tests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaperAndGrain-Step4-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
    }

    private func writePNG(width: Int, height: Int, to url: URL) throws {
        let ctx = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: .sRGBSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        ctx.setFillColor(CGColor(colorSpace: .sRGBSpace, components: [0.35, 0.55, 0.75, 1.0])!)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        ctx.setFillColor(CGColor(colorSpace: .sRGBSpace, components: [0.85, 0.30, 0.20, 1.0])!)
        ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))
        let image = try XCTUnwrap(ctx.makeImage())
        let dest = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
    }

    func testParallelFilmRendererAndCubeBOMAndLatin1Fallback() throws {
        let photoURL = scratch.appendingPathComponent("large.png")
        try writePNG(width: 320, height: 256, to: photoURL) // 81,920 px >= 65,536 parallel threshold

        let lutURL = scratch.appendingPathComponent("latin1.cube")
        // ISO-Latin-1 comment ("café") + valid 2x2x2 identity cube
        var cubeBytes = Data([0xEF, 0xBB, 0xBF]) // UTF-8 BOM
        cubeBytes.append(Data("TITLE \"Identity\"\nLUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n".utf8))
        try cubeBytes.write(to: lutURL)
        try FilmRenderer.validateLUT(at: lutURL)

        let latin1URL = scratch.appendingPathComponent("iso.cube")
        let latin1Text = "# Comment caf\u{E9}\nLUT_3D_SIZE 2\n0 0 0\n1 0 0\n0 1 0\n1 1 0\n0 0 1\n1 0 1\n0 1 1\n1 1 1\n"
        try XCTUnwrap(latin1Text.data(using: .isoLatin1)).write(to: latin1URL)
        try FilmRenderer.validateLUT(at: latin1URL)

        var adj = PhotoAdjustments()
        adj.exposure = 0.25
        adj.vignette = 0.4
        adj.monochrome = 0.5
        adj.monochromeGrain = 0.3
        let settings = FilmSettings(preset: .custom, strength: 0.8, grain: 0.25, grainSize: 0.5, lutFilename: "latin1.cube")
        let rendered = try XCTUnwrap(FilmRenderer.image(from: photoURL, maxPixelSize: 320, settings: settings,
                                                        lutURL: lutURL, adjustments: adj))
        XCTAssertEqual(rendered.width, 320)
        XCTAssertEqual(rendered.height, 256)
    }

    func testSpatialAdjustmentsRespectPaddedBytesPerRow() throws {
        let width = 40, height = 30
        let paddedRowBytes = width * 4 + 32 // deliberate padding beyond width * 4
        let bitmap = try XCTUnwrap(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: paddedRowBytes,
            space: .sRGBSpace,
            bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        bitmap.setFillColor(CGColor(colorSpace: .sRGBSpace, components: [0.4, 0.5, 0.6, 1.0])!)
        bitmap.fill(CGRect(x: 0, y: 0, width: width, height: height))
        bitmap.setFillColor(CGColor(colorSpace: .sRGBSpace, components: [0.9, 0.8, 0.7, 1.0])!)
        bitmap.fill(CGRect(x: 10, y: 10, width: 20, height: 10))

        var adj = PhotoAdjustments()
        adj.noiseReduction = 0.5
        adj.definition = 0.6
        adj.sharpness = 0.7
        XCTAssertTrue(PhotoDevelopment.applySpatial(adj, to: bitmap))
        XCTAssertNotNil(bitmap.makeImage())
    }

    func testPreparedQueryMatchesLegacyBehaviorAndHandlesSabbiosa() {
        let analysis = PhotoAnalysis(
            labels: ["sand dune", "elephant"],
            concepts: ["sand", "wildlife"],
            revision: PhotoAnalysis.currentRevision,
            classifications: [
                PhotoClassification(label: "sand dune", confidence: 0.9),
                PhotoClassification(label: "Sand Dune", confidence: 0.4),
                PhotoClassification(label: "elephant", confidence: 0.85),
            ],
            detections: [],
            recognizedText: [PhotoText(text: "ETOSHA GATE", confidence: 0.95, box: PhotoBox(CGRect(x: 0, y: 0, width: 1, height: 1)))]
        )
        let story = "Una pista sabbiosa verso Etosha con un elefante"
        let direct = PhotoAnalyzer.matches(analysis, for: story)
        let prepared = PhotoAnalyzer.matches(analysis, for: PhotoAnalyzer.PreparedQuery(story))
        XCTAssertEqual(direct, prepared)
        XCTAssertTrue(direct.contains { $0.source == "subject" && $0.value == "elephant" })
        XCTAssertTrue(direct.contains { $0.source == "text" && $0.value == "etosha" })
        XCTAssertTrue(direct.contains { $0.source == "concept" && $0.value == "sand" })
    }

    func testPreviewLoaderReusesCachedSRGBForSoftProof() async throws {
        let photoURL = scratch.appendingPathComponent("proof.png")
        try writePNG(width: 64, height: 64, to: photoURL)
        let bundled = try XCTUnwrap(ICCProfileSources.bundled.first)
        let iccData = try XCTUnwrap(ICCProfileSources.bundledData(bundled))
        let ref = try BookStorage.importICCProfile(iccData, named: bundled.filename, id: bundled.id, in: scratch)

        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            var renders = 0
            var proofs = 0
            func incRender() { lock.lock(); renders += 1; lock.unlock() }
            func incProof() { lock.lock(); proofs += 1; lock.unlock() }
        }
        let counter = Counter()
        let loader = EditorPreviewLoader(render: { req in
            counter.incRender()
            return FilmRenderer.image(from: req.url, maxPixelSize: req.limit, settings: req.look, lutURL: req.lutURL)
        }, proofFromCachedBase: { base, proof in
            counter.incProof()
            return (try? BookStorage.converter(for: proof.reference, in: proof.directory))?.proof(base)
        })

        let baseReq = EditorPreviewRequest(url: photoURL, limit: 256, look: FilmSettings(), lutURL: nil, adjustments: nil)
        let srgb = await loader.load(baseReq)
        XCTAssertNotNil(srgb)
        XCTAssertEqual(counter.renders, 1)
        XCTAssertEqual(counter.proofs, 0)

        var proofReq = baseReq
        proofReq.proof = ProofProfile(reference: ref, directory: scratch)
        let proofed = await loader.load(proofReq)
        XCTAssertNotNil(proofed)
        XCTAssertEqual(counter.renders, 1, "soft proof must reuse cached sRGB render")
        XCTAssertEqual(counter.proofs, 1)
    }

    func testCLIFilmLooksAutoLayoutBuiltinLUTAndColorExport() async throws {
        let photoURL = scratch.appendingPathComponent("img.png")
        try writePNG(width: 120, height: 90, to: photoURL)

        let rawLooks = try await BookCLIMedia.run(command: "film-looks", arguments: [], currentDirectory: scratch)
        let looksData = try XCTUnwrap(rawLooks)
        let looksJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: looksData) as? [String: Any])
        let looks = try XCTUnwrap(looksJSON["builtIn"] as? [[String: Any]])
        let firstLookID = try XCTUnwrap(looks.first?["id"] as? String)

        let sourceBook = scratch.appendingPathComponent("Src.papergrain", isDirectory: true)
        var book = Book(title: "CLI Flow")
        try BookStorage.write(book, to: sourceBook)
        let stored = try LocalImages.storeFile(photoURL, name: "img.png", in: sourceBook)
        book.photos = [stored]
        try BookStorage.write(book, to: sourceBook)

        let laidOut = scratch.appendingPathComponent("LaidOut.papergrain", isDirectory: true)
        _ = try await BookCLI.executeExtended(["auto-layout", sourceBook.path, laidOut.path], currentDirectory: scratch)
        let laidBook = try BookStorage.read(from: laidOut)
        XCTAssertEqual(laidBook.pages.count, 1)
        XCTAssertEqual(laidBook.pages[0].photoIDs, [stored.id])

        let withLUT = scratch.appendingPathComponent("WithLUT.papergrain", isDirectory: true)
        _ = try await BookCLIMedia.run(command: "import-lut",
                                       arguments: [laidOut.path, "--builtin", firstLookID, "--output", withLUT.path],
                                       currentDirectory: scratch)
        let lutBook = try BookStorage.read(from: withLUT)
        XCTAssertEqual(lutBook.film?.preset, .custom)
        XCTAssertNotNil(lutBook.film?.lutFilename)

        let srgbDir = scratch.appendingPathComponent("print-srgb", isDirectory: true)
        _ = try await BookCLIMedia.run(command: "export-pdf",
                                       arguments: [withLUT.path, "--profile", "print", "--color", "srgb", "--output", srgbDir.path],
                                       currentDirectory: scratch)
        XCTAssertTrue(FileManager.default.fileExists(atPath: srgbDir.appendingPathComponent("Interior.pdf").path))

        let bundledICC = try XCTUnwrap(ICCProfileSources.bundled.first)
        let iccFile = scratch.appendingPathComponent("test.icc")
        try XCTUnwrap(ICCProfileSources.bundledData(bundledICC)).write(to: iccFile)
        let cmykDir = scratch.appendingPathComponent("print-cmyk", isDirectory: true)
        _ = try await BookCLIMedia.run(command: "export-pdf",
                                       arguments: [withLUT.path, "--profile", "print", "--color", "cmyk", "--icc", iccFile.path, "--output", cmykDir.path],
                                       currentDirectory: scratch)
        XCTAssertTrue(FileManager.default.fileExists(atPath: cmykDir.appendingPathComponent("Interior.pdf").path))
    }
}

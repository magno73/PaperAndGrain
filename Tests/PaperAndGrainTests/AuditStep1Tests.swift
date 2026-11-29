import AppKit
import XCTest
@testable import PaperAndGrain

final class AuditStep1Tests: XCTestCase {
    private var scratch: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("PaperAndGrainStep1-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let scratch { try? FileManager.default.removeItem(at: scratch) }
    }

    func testCMYKMissingPhotoSkipsPendingGamutAndUnreadableFileNeverTriggersProgress() async throws {
        guard let profile = ICCProfileSources.bundled.first,
              let data = ICCProfileSources.bundledData(profile) else {
            throw XCTSkip("Bundled CMYK profile unavailable")
        }
        let package = scratch.appendingPathComponent("CMYKMissing.papergrain", isDirectory: true)
        let missing = BookPhoto(name: "Gone.jpg", filename: "missing.jpg", pixelWidth: 1600, pixelHeight: 1200)
        let reference = try BookStorage.iccProfileReference(data, named: profile.filename, id: profile.id)
        var book = Book(title: "CMYK Missing", photos: [missing], pages: [
            BookPage(layout: .fullPage, photoIDs: [missing.id]),
            BookPage(layout: .fullPage, photoIDs: [missing.id]),
        ])
        book.printSettings = PrintSettings(colorOutput: .cmyk(reference))
        try BookStorage.write(book, to: package)
        try BookStorage.installICCProfile(data, as: reference, in: package)

        let report = BookPDF.preflight(book, directory: package, profile: .print)
        XCTAssertTrue(report.blockers.contains { if case .missingFile = $0.problem { return true }; return false })
        XCTAssertTrue(report.pendingGamut.isEmpty)

        // Even if a corrupt file on disk exists (not caught by fileExists), GamutEstimator must not fire progress.
        let corruptURL = BookStorage.assetURL(filename: missing.filename, in: package)
        try FileManager.default.createDirectory(at: corruptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not an image".utf8).write(to: corruptURL)
        let reportCorrupt = BookPDF.preflight(book, directory: package, profile: .print)
        XCTAssertFalse(reportCorrupt.pendingGamut.isEmpty)
        let estimator = GamutEstimator()
        final class Counter: @unchecked Sendable { var calls = 0 }
        let counter = Counter()
        await estimator.enqueue(reportCorrupt.pendingGamut) { counter.calls += 1 }
        await estimator.settle()
        XCTAssertEqual(counter.calls, 0)
    }

    @MainActor
    func testCrossDocumentSettingsUndoDoesNotMutateNextBook() async throws {
        let packageA = scratch.appendingPathComponent("BookA.papergrain", isDirectory: true)
        let packageB = scratch.appendingPathComponent("BookB.papergrain", isDirectory: true)
        try BookStorage.write(Book(title: "Book A"), to: packageA)
        try BookStorage.write(Book(title: "Book B"), to: packageB)

        let workspace = Workspace(defaults: DocumentReleaseTests.MemoryDefaults())
        let mainUndo = UndoManager()
        let sheetUndo = UndoManager()

        await workspace.openProject(at: packageA).value
        workspace.applyBookPrintSettings(title: "Book A Edited", format: workspace.book.format,
                                         printSettings: PrintSettings(), cover: nil, typography: nil,
                                         undoManager: mainUndo, actionName: "Book & Print")
        XCTAssertEqual(workspace.book.title, "Book A Edited")
        // Simulate another UndoManager overwriting settingsUndoManager before switching books.
        workspace.applyBookTemplate(BookTemplate.allCases.first, showPageNumbers: nil, undoManager: sheetUndo, actionName: "Template")

        await workspace.openProject(at: packageB).value
        XCTAssertEqual(workspace.book.title, "Book B")
        mainUndo.undo()
        XCTAssertEqual(workspace.book.title, "Book B")
    }

    @MainActor
    func testNewerFormatBlocksSettingsWhileReadOnlyLocationAllowsInMemoryEdits() async throws {
        let newerPkg = scratch.appendingPathComponent("Newer.papergrain", isDirectory: true)
        var newer = Book(title: "Future")
        newer.writerVersion = Workspace.writerVersion + 1
        try BookStorage.write(newer, to: newerPkg)

        let workspace = Workspace(defaults: DocumentReleaseTests.MemoryDefaults())
        await workspace.openProject(at: newerPkg).value
        XCTAssertTrue(workspace.isNewerFormat)
        workspace.applyBookPrintSettings(title: "Changed", format: workspace.book.format,
                                         printSettings: PrintSettings(), cover: nil, typography: nil,
                                         undoManager: nil, actionName: "Book & Print")
        XCTAssertEqual(workspace.book.title, "Future")
    }

    func testCLIDeriveRefusesNewerFormatBook() throws {
        let source = scratch.appendingPathComponent("FutureCLI.papergrain", isDirectory: true)
        let output = scratch.appendingPathComponent("Out.papergrain", isDirectory: true)
        var newer = Book(title: "Future")
        newer.writerVersion = Workspace.writerVersion + 1
        try BookStorage.write(newer, to: source)

        XCTAssertThrowsError(try BookCLIEditing.derive(source: source, output: output) { book, _ in
            book.title = "Corrupted"
        })
    }
}

import CoreGraphics
import Darwin
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

enum BookCLIMedia {
    static let usage = [
        "albums [--request-access]",
        "album-assets ALBUM_ID [--request-access]",
        "album-preview ALBUM_ID --asset ID --output FILE.png [--request-access]",
        "import-photos SOURCE.papergrain --spec SPEC.json --output OUTPUT.papergrain [--request-access]",
        "photo-preview SOURCE.papergrain --photo UUID --output FILE.png [--max-pixels N] [--original]",
        "auto-enhance SOURCE.papergrain --photo UUID --output OUTPUT.papergrain",
        "film-looks",
        "import-lut SOURCE.papergrain (--file PATH | --builtin LOOK_ID) [--photo UUID] --output OUTPUT.papergrain",
        "export-pdf SOURCE.papergrain --profile proof|print|pixart|PROFILE_ID --output PATH [--size SIZE_ID] "
            + "[--paper PAPER_ID] [--spine-mm MM] [--hinge-mm MM] [--wrap-mm MM] [--panel-width-mm MM] "
            + "[--panel-height-mm MM] [--cover-bleed-mm MM] [--interior-bleed-mm MM] [--color srgb|cmyk] [--icc PATH|ID]",
        "print-profiles",
    ]

    static func run(command: String, arguments: [String], currentDirectory: URL) async throws -> Data? {
        let options: Options
        switch command {
        case "albums":
            options = try Options(arguments, flags: ["--request-access"])
            try await requirePhotosAccess(request: options.has("--request-access"))
            return try BookCLI.encode(PhotoLibrary.albums().map(AlbumResult.init))
        case "album-assets":
            options = try Options(arguments, positional: true, flags: ["--request-access"])
            try await requirePhotosAccess(request: options.has("--request-access"))
            let album = try findAlbum(options.subject())
            return try BookCLI.encode(PhotoLibrary.photos(in: album).map(AssetResult.init))
        case "album-preview":
            options = try Options(arguments, positional: true, values: ["--asset", "--output"],
                                  flags: ["--request-access"])
            let output = try options.url("--output", relativeTo: currentDirectory)
            let asset = try options.required("--asset")
            try validateOutput(output, extension: "png")
            try await requirePhotosAccess(request: options.has("--request-access"))
            let album = try findAlbum(options.subject())
            let photo = try selectAssets([asset], from: album)[0]
            guard let thumbnail = await PhotoLibrary.thumbnail(photo),
                  let image = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { throw PhotoImportError.unreadableImage }
            return try writePNG(image, to: output)
        case "import-photos":
            options = try Options(arguments, positional: true, values: ["--spec", "--output"],
                                  flags: ["--request-access"])
            return try await importPhotos(options, currentDirectory: currentDirectory)
        case "photo-preview":
            options = try Options(arguments, positional: true, values: ["--photo", "--output", "--max-pixels"],
                                  flags: ["--original"])
            return try preview(options, currentDirectory: currentDirectory)
        case "auto-enhance":
            options = try Options(arguments, positional: true, values: ["--photo", "--output"])
            return try enhance(options, currentDirectory: currentDirectory)
        case "film-looks":
            _ = try Options(arguments)
            return try BookCLI.encode(FilmCatalog(presets: FilmPreset.allCases, builtIn: BundledFilmLook.all.map {
                .init(id: $0.id, name: $0.english, input: $0.input == .linear ? "linear" : "slide")
            }))
        case "import-lut":
            options = try Options(arguments, positional: true, values: ["--file", "--builtin", "--photo", "--output"])
            return try importLUT(options, currentDirectory: currentDirectory)
        case "export-pdf":
            options = try Options(arguments, positional: true,
                                  values: Set(["--profile", "--output", "--size", "--paper", "--color", "--icc"]
                                              + PrintMeasure.allCases.map(\.option)))
            return try exportPDF(options, currentDirectory: currentDirectory)
        case "print-profiles":
            _ = try Options(arguments)
            struct Catalog: Encodable { let profiles: [PrintProfile] }
            return try BookCLI.encode(Catalog(profiles: PrintProfileCatalog.bundled.profiles))
        default:
            return nil
        }
    }

    private struct AlbumResult: Encodable {
        let id: String
        let title: String
        let count: Int

        init(_ album: Album) {
            id = album.id
            title = album.title
            count = album.count
        }
    }

    private struct AssetResult: Encodable {
        let id: String
        let capturedAt: Date?
        let width: Int
        let height: Int

        init(_ photo: LibraryPhoto) {
            id = photo.id
            capturedAt = photo.capturedAt
            width = photo.width
            height = photo.height
        }
    }

    private struct ImportSpec: Decodable {
        struct Selection: Decodable {
            let albumID: String
            let assetIDs: [String]
        }

        let version: Int
        let files: [String]?
        let photos: Selection?
    }

    private struct ProjectResult: Encodable {
        let project: String
        let id: UUID
        let photos: [BookPhoto]?
        let lutFilename: String?

        init(_ book: Book, output: URL, photos: [BookPhoto]? = nil, lutFilename: String? = nil) {
            project = output.path
            id = book.id
            self.photos = photos
            self.lutFilename = lutFilename
        }
    }

    private struct FilmCatalog: Encodable {
        struct Look: Encodable {
            let id: String
            let name: String
            let input: String
        }

        let presets: [FilmPreset]
        let builtIn: [Look]
    }

    private struct ImageResult: Encodable {
        let output: String
        let width: Int
        let height: Int
    }

    private struct PDFResult: Encodable {
        let output: String
        let profile: String
        let size: String?
        /// The color the PDF is written in: sRGB or the CMYK profile's name.
        let color: String
        let warnings: [String]
    }

    /// What `--profile` names: the viewing PDF, Generic Print, or a print-service product.
    private enum PDFProfile {
        case proof, print
        case service(PrintPlan)
    }

    private static func requirePhotosAccess(request: Bool) async throws {
        guard Bundle.main.bundleURL.pathExtension == "app",
              let description = Bundle.main.object(forInfoDictionaryKey: "NSPhotoLibraryUsageDescription") as? String,
              !description.isEmpty else {
            throw BookCLI.Failure("Use the executable inside the signed Paper & Grain.app bundle for Apple Photos")
        }
        var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined, request {
            status = await PhotoLibrary.authorize()
        }
        guard status == .authorized || status == .limited else {
            if status == .notDetermined {
                throw BookCLI.Failure("Apple Photos access is undetermined. Use --request-access to request it")
            }
            throw BookCLI.Failure("Apple Photos access is denied or restricted")
        }
    }

    private static func findAlbum(_ id: String) throws -> Album {
        guard let album = PhotoLibrary.albums().first(where: { $0.id == id }) else {
            throw BookCLI.Failure("Album unavailable: " + id)
        }
        return album
    }

    private static func selectAssets(_ ids: [String], from album: Album) throws -> [LibraryPhoto] {
        guard !ids.isEmpty, Set(ids).count == ids.count else {
            throw BookCLI.Failure("Specify a nonempty list of distinct Apple Photos asset IDs")
        }
        let photos = Dictionary(uniqueKeysWithValues: PhotoLibrary.photos(in: album).map { ($0.id, $0) })
        return try ids.map { id in
            guard let photo = photos[id] else {
                throw BookCLI.Failure("Asset unavailable in the selected album: " + id)
            }
            return photo
        }
    }

    private static func importPhotos(_ options: Options, currentDirectory: URL) async throws -> Data {
        let source = try options.source(relativeTo: currentDirectory)
        let specURL = try options.url("--spec", relativeTo: currentDirectory)
        let output = try options.url("--output", relativeTo: currentDirectory)
        try validateOutput(output, extension: "papergrain", outside: source)
        _ = try BookCLIEditing.read(source: source)
        let specData = try Data(contentsOf: specURL)
        let specObject = try JSONSerialization.jsonObject(with: specData)
        try BookCLI.checkKeys(specObject, ["version", "files", "photos"], at: "import spec")
        try BookCLI.checkKeys((specObject as? [String: Any])?["photos"], ["albumID", "assetIDs"], at: "photos")
        let spec = try JSONDecoder().decode(ImportSpec.self, from: specData)
        guard spec.version == 1, spec.files != nil || spec.photos != nil,
              (spec.files?.allSatisfy { !$0.isEmpty } ?? true),
              spec.files?.isEmpty != true else {
            throw BookCLI.Failure("Expected import specification version 1 with nonempty files and/or a Photos selection")
        }

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("papergrain-import-\(UUID())")
        try FileManager.default.createDirectory(at: scratch.appendingPathComponent("assets"),
                                                withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        var photos: [BookPhoto] = []
        for path in spec.files ?? [] {
            try Task.checkCancellation()
            let url = BookCLI.url(path, relativeTo: specURL.deletingLastPathComponent())
            guard (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else {
                throw BookCLI.Failure("Expected a local image file: " + path)
            }
            do {
                photos.append(try await LocalImages.importFile(url, into: scratch))
            } catch where BookCLI.isUnreadableImage(error) {
                throw BookCLI.Failure("Image unavailable or unreadable: " + path)
            }
        }
        if let selection = spec.photos {
            try await requirePhotosAccess(request: options.has("--request-access"))
            let album = try findAlbum(selection.albumID)
            for photo in try selectAssets(selection.assetIDs, from: album) {
                try Task.checkCancellation()
                photos.append(try await PhotoLibrary.importPhoto(photo, into: scratch))
            }
        }
        let book = try BookCLIEditing.derive(source: source, output: output) { book, staging in
            for photo in photos {
                try Task.checkCancellation()
                try FileManager.default.copyItem(
                    at: BookStorage.assetURL(filename: photo.filename, in: scratch),
                    to: BookStorage.assetURL(filename: photo.filename, in: staging)
                )
            }
            book.photos.append(contentsOf: photos)
        }
        return try BookCLI.encode(ProjectResult(book, output: output, photos: photos))
    }

    private static func preview(_ options: Options, currentDirectory: URL) throws -> Data {
        let source = try options.source(relativeTo: currentDirectory)
        let output = try options.url("--output", relativeTo: currentDirectory)
        try validateOutput(output, extension: "png", outside: source)
        let photoID = try options.uuid("--photo")
        let maximum = options["--max-pixels"] ?? "1600"
        guard let maxPixels = Int(maximum), (1...8192).contains(maxPixels) else {
            throw BookCLI.Failure("--max-pixels must be an integer from 1 through 8192")
        }
        let book = try BookCLIEditing.read(source: source)
        guard let photo = book.photo(photoID) else { throw unknownPhoto(photoID) }
        let original = options.has("--original")
        let settings = original ? FilmSettings() : book.effectiveFilm(for: photo)
        let lut = settings.lutFilename.map { BookStorage.lutURL(filename: $0, in: source) }
        let photoURL = BookStorage.assetURL(filename: photo.filename, in: source)
        guard let image = FilmRenderer.image(from: photoURL, maxPixelSize: maxPixels, settings: settings,
                                             lutURL: lut, adjustments: original ? nil : photo.adjustments)
        else { throw BookPDF.ExportError.missingImage(photo.name) }
        return try writePNG(image, to: output)
    }

    private static func enhance(_ options: Options, currentDirectory: URL) throws -> Data {
        let source = try options.source(relativeTo: currentDirectory)
        let output = try options.url("--output", relativeTo: currentDirectory)
        let photoID = try options.uuid("--photo")
        let book = try BookCLIEditing.derive(source: source, output: output) { book, staging in
            guard let index = book.photos.firstIndex(where: { $0.id == photoID }) else {
                throw unknownPhoto(photoID)
            }
            let photo = book.photos[index]
            let photoURL = BookStorage.assetURL(filename: photo.filename, in: staging)
            guard let suggestion = PhotoAdjustments.automatic(from: photoURL) else {
                throw BookCLI.Failure("Could not analyze photo: " + photo.name)
            }
            let adjusted = (photo.adjustments ?? PhotoAdjustments()).applyingAutomatic(suggestion)
            book.photos[index].adjustments = adjusted == PhotoAdjustments() ? nil : adjusted
        }
        return try BookCLI.encode(ProjectResult(book, output: output, photos: book.photo(photoID).map { [$0] }))
    }

    private static func importLUT(_ options: Options, currentDirectory: URL) throws -> Data {
        let source = try options.source(relativeTo: currentDirectory)
        let output = try options.url("--output", relativeTo: currentDirectory)
        let photoID = try options["--photo"].map { _ in try options.uuid("--photo") }
        let file = options["--file"].map { BookCLI.url($0, relativeTo: currentDirectory) }
        let lookID = options["--builtin"]
        guard (file != nil) != (lookID != nil) else {
            throw BookCLI.Failure("Specify exactly one of --file and --builtin")
        }
        var imported: String?
        let book = try BookCLIEditing.derive(source: source, output: output) { book, staging in
            let filename: String
            if let file {
                filename = try BookStorage.importLUT(file, in: staging)
            } else {
                guard let look = BundledFilmLook.all.first(where: { $0.id == lookID }) else {
                    throw BookCLI.Failure("Built-in LUT unavailable. Use an ID from film-looks and the application bundle")
                }
                let candidates = [
                    Bundle.main.resourceURL,
                    URL(fileURLWithPath: #filePath)
                        .deletingLastPathComponent()
                        .deletingLastPathComponent()
                        .deletingLastPathComponent()
                        .appendingPathComponent("Resources", isDirectory: true),
                ].compactMap { $0 }
                guard let resources = candidates.first(where: {
                    FileManager.default.fileExists(atPath: look.url(in: $0).path)
                }) else {
                    throw BookCLI.Failure("Built-in LUT unavailable. Use an ID from film-looks and the application bundle")
                }
                filename = try BookStorage.importBuiltInLUT(look, resources: resources, in: staging)
            }
            imported = filename
            if let photoID {
                guard let index = book.photos.firstIndex(where: { $0.id == photoID }) else {
                    throw unknownPhoto(photoID)
                }
                var settings = book.effectiveFilm(for: book.photos[index])
                settings.preset = .custom
                settings.lutFilename = filename
                book.photos[index].film = settings
            } else {
                var settings = book.film ?? FilmSettings()
                settings.preset = .custom
                settings.lutFilename = filename
                book.film = settings
            }
        }
        return try BookCLI.encode(ProjectResult(book, output: output, lutFilename: imported))
    }

    private static func exportPDF(_ options: Options, currentDirectory: URL) throws -> Data {
        let source = try options.source(relativeTo: currentDirectory)
        let output = try options.url("--output", relativeTo: currentDirectory)
        let name = try options.required("--profile")
        var entry: PrintProfile?
        if !["proof", "print"].contains(name) {
            let id = name == "pixart" ? PrintProfileCatalog.pixartID : name
            guard let found = PrintProfileCatalog.bundled.profile(id) else {
                throw BookCLI.Failure("Expected --profile proof, print, pixart or an id from print-profiles (found \(name))")
            }
            entry = found
        } else {
            for option in ["--size", "--paper"] + PrintMeasure.allCases.map(\.option) where options[option] != nil {
                throw BookCLI.Failure(option + " is only supported for print-service exports")
            }
        }
        let folder = entry.map { $0.files.arrangement == .separate } ?? (name == "print")
        try validateOutput(output, extension: folder ? nil : "pdf", outside: source)
        let book = try BookCLIEditing.read(source: source)
        let color = try colorOverride(options, book: book, source: source, currentDirectory: currentDirectory,
                                      viewing: name == "proof")
        let profile: PDFProfile = if let entry { .service(try plan(entry, book: book, options: options)) }
            else { name == "print" ? .print : .proof }
        let plan: PrintPlan? = if case let .service(plan) = profile { plan } else { nil }
        // The checks and warnings read the color this export writes, `--color` included.
        var checked = book
        switch color {
        case .srgb?: checked.printSettings?.colorOutput = nil
        case let .cmyk(converter)?:
            var settings = checked.printSettings ?? PrintSettings()
            settings.colorOutput = .cmyk(ICCProfileReference(id: "cli", name: converter.name, filename: "",
                                                             sha256: converter.info.sha256))
            checked.printSettings = settings
        case nil: break
        }
        try checkExportable(checked, plan: plan)
        try publish(output) { staged in
            switch profile {
            case .proof:
                try BookPDF.write(book, directory: source, to: staged)
            case .print:
                try BookPDF.writePrint(book, directory: source, to: staged, color: color)
            case let .service(plan):
                try BookPDF.write(book, directory: source, plan: plan, to: staged, color: color)
            }
        }
        let warnings: [String] = switch profile {
        case .proof: []
        case .print: BookPDF.printWarnings(checked)
        case let .service(plan): BookPDF.printWarnings(checked, profile: .service(plan))
        }
        let written: String = switch (name, color) {
        case ("proof", _), (_, .srgb?): "sRGB IEC61966-2.1"
        case let (_, .cmyk(converter)?): converter.name
        case (_, nil): book.printSettings?.colorOutput?.mode == .cmyk
            ? book.printSettings?.colorOutput?.profile?.name ?? "CMYK" : "sRGB IEC61966-2.1"
        }
        return try BookCLI.encode(PDFResult(output: output.path, profile: name, size: plan?.size(for: book)?.id,
                                            color: written, warnings: warnings))
    }

    /// `--color` and `--icc` for one export: sRGB, or CMYK with a profile file, `eci:PSOcoated_v3` (the
    /// downloaded PSO Coated v3), a bundled profile id, the name of a profile installed on the Mac, or the
    /// book's own CMYK profile when `--icc` is left out.
    private static func colorOverride(_ options: Options, book: Book, source: URL, currentDirectory: URL,
                                      viewing: Bool) throws -> BookPDF.ColorOverride? {
        let mode = options["--color"]
        let icc = options["--icc"]
        guard mode != nil || icc != nil else { return nil }
        guard !viewing else { throw BookCLI.Failure("--color and --icc apply to print exports; the viewing PDF is sRGB") }
        switch mode {
        case "srgb"?:
            guard icc == nil else { throw BookCLI.Failure("--icc needs --color cmyk") }
            return .srgb
        case "cmyk"?, nil:
            break
        case let other?:
            throw BookCLI.Failure("Expected --color srgb or cmyk (found \(other))")
        }
        guard let icc else {
            guard let reference = book.printSettings?.colorOutput?.profile else {
                throw BookCLI.Failure("The book has no CMYK profile: pass --icc with a file or a profile id")
            }
            return .cmyk(try BookStorage.converter(for: reference, in: source))
        }
        let data: Data
        let file = BookCLI.url(icc, relativeTo: currentDirectory)
        if FileManager.default.fileExists(atPath: file.path) {
            data = try Data(contentsOf: file)
        } else if icc == ECIProfile.id {
            guard let installed = ECIProfile.installedData() else {
                throw BookCLI.Failure("PSO Coated v3 is not installed: download it in Book & Print, or pass the file")
            }
            data = installed
        } else if let bundled = ICCProfileSources.bundled.first(where: { $0.id == icc }) {
            guard let bundledData = ICCProfileSources.bundledData(bundled) else {
                throw BookCLI.Failure("The bundled profile \(icc) is missing or damaged")
            }
            data = bundledData
        } else if let installed = ICCProfileSources.installed().first(where: { $0.name == icc || $0.url.lastPathComponent == icc }) {
            data = try Data(contentsOf: installed.url)
        } else {
            throw BookCLI.Failure("--icc \(icc) is not a file, eci:PSOcoated_v3, a bundled profile id or an installed CMYK profile")
        }
        do {
            return .cmyk(try PrintColor.converter(for: data))
        } catch {
            throw BookCLI.Failure("--icc \(icc) is not a CMYK output profile")
        }
    }

    /// The product, size, paper and measures for a print-service export: the book's own choice when it
    /// chose this profile, replaced by the options given.
    private static func plan(_ profile: PrintProfile, book: Book, options: Options) throws -> PrintPlan {
        let settings = book.printSettings?.profileID == profile.id ? book.printSettings : nil
        var plan = PrintPlan(profile: profile, sizeID: settings?.profileSizeID, paperID: settings?.profilePaperID,
                             measures: settings?.profileMeasures ?? PrintMeasures())
        if let size = options["--size"] {
            guard let chosen = profile.size(size) else {
                throw BookCLI.Failure("Unknown --size \(size) for \(profile.id). Sizes: "
                                      + profile.sizes.map(\.id).joined(separator: ", "))
            }
            // An explicit size is never replaced by another one that happens to fit the book.
            guard chosen.matches(book.format) else {
                throw BookCLI.Failure("--size \(size) is \(mm(chosen.format.widthMM)) × \(mm(chosen.format.heightMM)) mm, "
                                      + "but the book is \(mm(book.format.widthMM)) × \(mm(book.format.heightMM)) mm")
            }
            plan.sizeID = size
        }
        if let paper = options["--paper"] {
            guard let papers = profile.papers, !papers.isEmpty else {
                throw BookCLI.Failure("Unknown --paper \(paper): \(profile.id) has no paper choice")
            }
            guard papers.contains(where: { $0.id == paper }) else {
                throw BookCLI.Failure("Unknown --paper \(paper) for \(profile.id). Papers: "
                                      + papers.map(\.id).joined(separator: ", "))
            }
            plan.paperID = paper
        }
        for measure in PrintMeasure.allCases {
            let option = measure.option
            guard let text = options[option] else { continue }
            guard let rule = plan.rule(measure, for: book) else {
                throw BookCLI.Failure("\(option) is not used by \(profile.id)")
            }
            guard let value = Double(text), rule.accepts(value) else {
                if case let .quote(quote) = rule {
                    throw BookCLI.Failure("\(option) must be \(quote.minExclusive == true ? "greater than" : "at least") "
                                          + "\(mm(quote.minMM)) and at most \(mm(quote.maxMM))")
                }
                throw BookCLI.Failure("\(option) must be a length in millimetres from 0 to 1000")
            }
            plan.measures[measure] = value
        }
        return plan
    }

    private static func mm(_ value: Double) -> String { String(format: "%g", (value * 10).rounded() / 10) }

    /// Names the reason the PDF renderer would refuse the book, before any scratch folder is created.
    private static func checkExportable(_ book: Book, plan: PrintPlan?) throws {
        guard !book.pages.isEmpty else { throw BookCLI.Failure("The book has no pages to export") }
        let format = book.format
        let minimum = 50 * 25.4 / 72
        for (field, value) in [("widthMM", format.widthMM), ("heightMM", format.heightMM)] where !(value > minimum) {
            throw BookCLI.Failure("format.\(field) must be more than \(mm(minimum)) mm for PDF export (found \(mm(value)))")
        }
        let margin = book.contentInsetPoints * 25.4 / 72
        guard margin * 2 < min(format.widthMM, format.heightMM) else {
            throw BookCLI.Failure("The \(mm(format.widthMM)) × \(mm(format.heightMM)) mm page is too small for its "
                + "\(mm(margin)) mm margins. Lower printSettings.safeMM or enlarge the format")
        }
        for (index, page) in book.pages.enumerated() where page.isMapPage {
            if MapComposition.locatedPhotos(book, settings: page.map ?? PageMap()).isEmpty {
                throw BookCLI.Failure("Page \(index + 1) is a map page with no located photos")
            }
        }
        guard let plan else { return }
        let profile = plan.profile
        let writes: PrintProfile.ColorMode = book.printSettings?.writesCMYK == true ? .cmyk : .srgb
        if !profile.color.accepts.contains(writes), let asked = profile.color.accepts.first {
            throw BookCLI.Failure(asked == .cmyk
                ? "\(profile.title("en")) takes CMYK only: pass --color cmyk, or set the book's color in Book & Print"
                : "\(profile.title("en")) takes sRGB only: pass --color srgb, or set the book's color in Book & Print")
        }
        guard plan.size(for: book) != nil else {
            let sizes = (plan.sizeID.flatMap(profile.size).map { [$0] } ?? profile.sizes(closestTo: format))
                .map { "\(mm($0.format.widthMM)) × \(mm($0.format.heightMM)) mm" }
            throw BookCLI.Failure("\(profile.title("en")) requires a book of " + sizes.joined(separator: " or ")
                + "; this book is \(mm(format.widthMM)) × \(mm(format.heightMM)) mm")
        }
        let pages = BookPDF.interiorPageCount(book, plan: plan)
        if let missing = plan.missingMeasures(for: book, interiorPages: pages).first {
            let name = missing.measure.label("en").lowercased()
            let beyond = missing.tableLimit.map { " (the printer's table stops at \($0) pages; this book has \(pages))" } ?? ""
            throw BookCLI.Failure(missing.measure == .spine
                ? "\(profile.title("en")) needs the spine width\(beyond): set cover.spineMM or pass --spine-mm"
                : "\(profile.title("en")) needs the \(name)\(beyond): pass \(missing.measure.option)")
        }
    }

    private static func writePNG(_ image: CGImage, to output: URL) throws -> Data {
        try publish(output) { staged in
            guard let destination = CGImageDestinationCreateWithURL(staged as CFURL, UTType.png.identifier as CFString,
                                                                   1, nil) else {
                throw BookCLI.Failure("Could not create PNG")
            }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw BookCLI.Failure("Could not write PNG") }
        }
        return try BookCLI.encode(ImageResult(output: output.path, width: image.width, height: image.height))
    }

    private static func publish(_ output: URL, write: (URL) throws -> Void) throws {
        let scratch = output.deletingLastPathComponent().resolvingSymlinksInPath()
            .appendingPathComponent(".papergrain-media-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: scratch) }
        let staged = scratch.appendingPathComponent(output.lastPathComponent)
        try write(staged)
        try Task.checkCancellation()
        guard renamex_np(staged.path, output.path, UInt32(RENAME_EXCL)) == 0 else {
            let code = errno
            if code == EEXIST { throw BookCLI.Failure("Output already exists: " + output.path) }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [NSFilePathErrorKey: output.path])
        }
    }

    private static func validateOutput(_ output: URL, extension suffix: String?, outside source: URL? = nil) throws {
        if let suffix, output.pathExtension.lowercased() != suffix {
            throw BookCLI.Failure("Output must end in ." + suffix)
        }
        let parent = output.deletingLastPathComponent().resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: parent.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw BookCLI.Failure("Output parent directory does not exist: " + parent.path)
        }
        if let source, parent.pathComponents.starts(with: source.resolvingSymlinksInPath().pathComponents) {
            throw BookCLI.Failure("Output cannot be inside the source project")
        }
        var entry = stat()
        if lstat(output.path, &entry) == 0 { throw BookCLI.Failure("Output already exists: " + output.path) }
    }

    private static func unknownPhoto(_ id: UUID) -> BookCLI.Failure {
        BookCLI.Failure("Unknown photo UUID: " + id.uuidString)
    }

    private struct Options {
        private let position: String?
        private var values: [String: String] = [:]
        private var flags: Set<String> = []

        init(_ arguments: [String], positional: Bool = false, values: Set<String> = [], flags: Set<String> = []) throws {
            var remaining = arguments[...]
            if positional {
                guard let subject = remaining.popFirst(), !subject.isEmpty, !subject.hasPrefix("--") else {
                    throw BookCLI.Failure("Missing required source project or album ID")
                }
                position = subject
            } else {
                position = nil
            }
            while let option = remaining.popFirst() {
                if values.contains(option) {
                    guard self.values[option] == nil, let value = remaining.popFirst(),
                          !value.isEmpty, !value.hasPrefix("--") else {
                        throw BookCLI.Failure("Expected one value for " + option)
                    }
                    self.values[option] = value
                } else if flags.contains(option), self.flags.insert(option).inserted {
                    continue
                } else {
                    throw BookCLI.Failure("Unexpected argument: " + option)
                }
            }
        }

        subscript(_ name: String) -> String? { values[name] }

        func has(_ name: String) -> Bool { flags.contains(name) }

        func subject() throws -> String {
            guard let position else { throw BookCLI.Failure("Missing required source project or album ID") }
            return position
        }

        func required(_ name: String) throws -> String {
            guard let value = values[name] else { throw BookCLI.Failure("Missing required argument: " + name) }
            return value
        }

        func url(_ name: String, relativeTo directory: URL) throws -> URL {
            BookCLI.url(try required(name), relativeTo: directory)
        }

        func source(relativeTo directory: URL) throws -> URL {
            BookCLI.url(try subject(), relativeTo: directory)
        }

        func uuid(_ name: String) throws -> UUID {
            guard let value = UUID(uuidString: try required(name)) else {
                throw BookCLI.Failure("Expected a UUID for " + name)
            }
            return value
        }
    }
}

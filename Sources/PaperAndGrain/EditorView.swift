import AppKit
import Observation
import UniformTypeIdentifiers
import SwiftUI

struct EditorView: View, Localizing {
    @Binding var book: Book

    let directory: URL

    let language: String

    let analysisStatus: String

    let isAnalyzing: Bool

    let onAnalyze: () -> Void

    let onDropPhotos: ([NSItemProvider], @escaping (UUID) -> Void) -> Bool

    let onDropPhotoPromises: ([NSFilePromiseReceiver], @escaping (UUID) -> Void) -> Bool

    let onExport: () -> Void

    let actions: EditorAppActions

    @Binding var pendingIssue: BookPDF.PreflightIssue?

    @Environment(\.undoManager) var undoManager

    @FocusState var writing: Bool

    @FocusState var writingBox: Bool

    @FocusState var inlineBoxFocus: UUID?

    @FocusState var editorialFocus: EditorialObject?

    @FocusState var searchingPhotos: Bool

    @FocusState var headingFocused: Bool

    @State var selection: UUID?

    @State var selectedPhoto: UUID?

    @State var canvasPhotoSelection: CanvasPhotoSelection?

    @State var photoIndices: [UUID: Int] = [:]

    @State var selectedBox: UUID?

    @State var inlineEditingBox: UUID?

    @State var selectedEditorial: EditorialObject?

    @State var editingEditorial: EditorialObject?

    /// Active inline editing session, used to register one undo step when editing ends.
    @State var textEditSession: TextEditSession?

    /// Live selection and cursor typing attributes for Keynote-style per-range formatting.
    @State var inlineTextState = InlineTextEditingState()

    /// Click point inside the text frame that started inline editing, for caret placement.
    @State var inlineEditClickPoint: CGPoint?

    /// Newly inserted text boxes auto-grow vertically while typing until manually resized in height.
    @State var autoGrowingBoxes: Set<UUID> = []

    @State var coverSide: CoverSide?


    @State var zoom: CanvasZoom = .fitPage

    @State var dropFrameStorage = DropFrameStorage()

    var dropFrames: [EditorDropTarget: CGRect] { dropFrameStorage.frames }

    final class DropFrameStorage {
        var frames: [EditorDropTarget: CGRect] = [:]
    }

    @State var canvasHits = CanvasHitStorage()

    @State var editorInput = EditorInput()

    @AppStorage("editorShowsPages") var showsNavigator = true

    @AppStorage("editorShowsInspector") var showsInspector = true

    @AppStorage("editorShowsTray") var showsTray = true

    @AppStorage("editorNavigatorWidth") var navigatorWidth = 212.0

    @State var showLayoutPopover = false

    @State var browsingSpread: Int?

    @State var hoveredGap: NavigatorPageGap?

    @State var trayFilter: TrayFilter = .all

    @State var libraryHitFrames = LibraryHitFrames()

    @State var hoveringPhotoDrop = false

    @State var hoveringPhotoPromise = false

    @State var importedPhotoToReveal: UUID?

    /// Photos whose file is not in the package, found off the main thread.
    @State var missingFileIDs: Set<UUID> = []

    @State var missingFileTask: Task<Void, Never>?

    /// Stack Similar in the Photo Library; kept between launches.
    @AppStorage("libraryStacksSimilar") var stacksSimilar = false

    @State var similarGroups: [[UUID]] = []

    /// Opened stacks, by the first member of their group.
    @State var expandedStacks: Set<UUID> = []

    @State var comparison: SimilarComparison?

    /// When the count badge was last clicked, so its double click does not also reach the tile.
    @State var stackBadgeClickedAt: Date?

    @GestureState var dragging: EditorDragPreview?

    @State var showSpread = true

    @State var gutterGuide = false

    /// Print guides on the canvas; kept between launches.
    @AppStorage("editorShowsPrintGuides") var printGuides = false
    /// **View › Proof Colors**: a view setting, never saved in the book.
    @State var proofColors = false

    @State var showDelete = false

    @State var inspectorNavigation = InspectorNavigation()

    @State var filmScope: FilmScope = .book

    @State var showsAdjustSection = false

    @State var showsPhotoFilmSection = false

    @State var canvasNotice: String?

    /// Off by default: with a photo selected, the film look changes only that photo.
    @State var filmAppliesToBook = false

    @AppStorage("inspectorShowsAnalysis") var showsAnalysisSection = false

    @State var filmEdit = FilmEdit()

    @State var filmPreviewTask: Task<Void, Never>?

    @State var compareOriginal = false

    @State var comparePhotoOriginal: UUID?

    @State var enhancingPhotos: [UUID: UUID] = [:]

    @State var adjustmentErrors: [UUID: String] = [:]

    @State var adjustmentEdit: AdjustmentEdit?

    @State var adjustmentPreviewTask: Task<Void, Never>?

    @State var lutImportError: String?

    @State var concept: String?

    @State var search = ""

    @State var photoLibraryCache = InspectorPhotoLibraryCache()

    @State var photoUsageIndex = PhotoUsageIndex()

    @AppStorage("libraryPhotoOrder") var photoOrder: PhotoLibraryOrder = .date

    @State var libraryOrdering = PhotoLibraryOrdering()

    @State var placesRead: [UUID: PhotoLocation] = [:]

    @State var scannedPlaceAssets: Set<PlaceAsset> = []

    @State var suggestedPhotos: [PhotoSuggestion] = []

    @State var undoTarget = EditorUndo()

    @State var cropSession: CropSession?
    /// Two or more objects selected on one page; the single selection above is empty meanwhile.
    @State var canvasGroup = CanvasGroupSelection()
    /// The selection's drag and selection rectangle, read only by the views that show them.
    @State var groupDrag = CanvasGroupDrag()
    /// The bundled map data is in memory; read once, off the main thread, when the book has a map page.
    @State var mapDataReady = false
    /// A map page being framed on the canvas.
    @State var mapAdjust: MapAdjustSession?

    @State var issues = IssueMonitor(extra: EditorView.liveSpelling)

    /// Whether the issues list checks spelling (Settings); on unless switched off.
    @AppStorage("checkSpellingInIssues") var checksSpellingInIssues = true

    @State var showsIssues = false

    /// The popover opened from the menu, anchored to the canvas so it shows even when the toolbar
    /// has no Issues item (removed with Customize Toolbar, or a layout saved by 0.10).
    @State var showsIssuesFromMenu = false

    enum Inspector: String, CaseIterable {
        case page, text, photo, film
    }

    enum TrayFilter: Hashable {
        case all, unused, onPage
    }

    @Observable final class InspectorNavigation {
        var tab: Inspector = .page
    }

    final class EditorInput {
        var target: EditorKeyboardTarget = .none
    }

    final class LibraryHitFrames {
        var frames = LibraryPhotoFrames()
    }

    var inspector: Inspector {
        get { inspectorNavigation.tab }
        nonmutating set { inspectorNavigation.tab = newValue }
    }

    struct InspectorHost<Content: View>: View {
        @Bindable var navigation: InspectorNavigation
        let title: String
        let tabs: [InspectorTab]
        let finishAdjustment: () -> Void
        let finishFilm: () -> Void
        @ViewBuilder let content: (Inspector) -> Content

        var body: some View {
            VStack(spacing: 0) {
                Picker(title, selection: $navigation.tab) {
                    ForEach(tabs) { tab in
                        Text(tab.title).tag(tab.id)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 8)
                content(navigation.tab)
            }
            .onChange(of: navigation.tab) { _, tab in
                if tab != .photo { finishAdjustment() }
                finishFilm()
            }
        }
    }

    struct InspectorTab: Identifiable {
        let id: Inspector
        let title: String
    }

    struct CanvasPhotoSelection {
        let surface: EditorDropTarget
        let photoID: UUID

        var pageID: UUID? {
            if case let .canvasPage(id) = surface { return id }
            return nil
        }
    }

    struct AdjustmentEdit {
        let photoID: UUID
        var draft: PhotoAdjustments
        var preview: PhotoAdjustments
    }

    struct PlaceAsset: Hashable, Sendable {
        let id: UUID
        let filename: String
        let sourceID: String?
    }

    struct PhotoSuggestion: Identifiable, Sendable {
        let id: UUID
        let score: Double
        let evidence: PhotoMatchEvidence
    }

    struct PhotoSuggestionQuery: Equatable, Sendable {
        let story: String
        let assigned: Set<UUID>
        let photos: [BookPhoto]

        func findMatches() -> [PhotoSuggestion] {
            let prepared = PhotoAnalyzer.PreparedQuery(story)
            guard !prepared.isEmpty else { return [] }
            var matches: [PhotoSuggestion] = []
            for photo in photos {
                guard !Task.isCancelled else { return [] }
                guard let analysis = photo.analysis, !assigned.contains(photo.id) else { continue }
                let evidence = PhotoAnalyzer.matches(analysis, for: prepared)
                guard let mostSpecific = evidence.first(where: { $0.source != "concept" }) ?? evidence.first else { continue }
                matches.append(PhotoSuggestion(id: photo.id, score: evidence.reduce(0) { $0 + $1.score },
                                               evidence: mostSpecific))
            }
            return Array(matches.sorted { $0.score > $1.score }.prefix(4))
        }
    }

    struct NavigatorSpread: Identifiable {
        let id: UUID
        let pages: [BookPage]
        let blankLeft: Bool

        var paired: Bool { blankLeft || pages.count == 2 }
    }

    enum FilmScope: Hashable {
        case book, photo
    }

    enum CoverSide: Hashable {
        case front, back
    }

    enum EditorialObject: Hashable {
        case page(UUID, PageComposition.TextRole)
        case storyGroup(UUID)
        case cover(CoverSide)
        /// The caption of a photo on a page, while it is typed in place.
        case caption(page: UUID, photo: UUID)

        var pageID: UUID? {
            switch self {
            case let .page(id, _), let .storyGroup(id), let .caption(id, _): id
            case .cover: nil
            }
        }
    }

    enum AlignmentElement: Equatable {
        case photo(UUID), textBox(UUID), editorial(PageComposition.TextRole)
    }

    enum IncomingPhotoPlacement {
        case position(CanvasAlignment.Result)
        case swap(CanvasPhotoSwap.Target)
        case replace(CanvasPhotoSwap.Target)
    }

    /// What dropping a dragged photo at a point of a page will do.
    enum PhotoDropAction {
        /// Two photos of the page trade places.
        case swap(CanvasPhotoSwap.Target)
        /// A photo from the library takes the place and frame of the one under the pointer.
        case replace(CanvasPhotoSwap.Target)
        /// The photo fills an empty slot of the page layout; the frame is in page view coordinates.
        case fillSlot(index: Int, frame: CGRect)
        /// The first photo of an automatic page joins its layout.
        case join
        /// A free frame where the pointer is.
        case free
    }

    struct CropSession {
        let surface: EditorDropTarget
        let photoID: UUID
        let initialFrame: PageRect
        let initialCrop: PhotoCrop
        var frame: PageRect
        var crop: PhotoCrop
    }

    enum CanvasZoom: Hashable {
        case fitPage, fitWidth, percent(Int)

        static let all: [Self] = [.fitPage, .fitWidth, .percent(25), .percent(50), .percent(75),
                                  .percent(100), .percent(150), .percent(200)]

        func scale(viewport: CGSize, artboard: CGSize) -> CGFloat {
            let width = max(1, viewport.width - 40) / artboard.width
            let height = max(1, viewport.height - 48) / artboard.height
            switch self {
            case .fitPage: return min(width, height)
            case .fitWidth: return width
            case let .percent(value): return CGFloat(value) / 100
            }
        }
    }

    let ink = Theme.ink

    let pine = Theme.accent

    let muted = Theme.muted

    let paper = Theme.field

    let panel = Theme.panel

    let edge = Theme.edge

    var page: BookPage? {
        guard coverSide == nil else { return nil }
        return book.pages.first { $0.id == selection } ?? book.pages.first
    }

    var index: Int? {
        guard let page else { return nil }
        return book.pages.firstIndex { $0.id == page.id }
    }

    var text: Binding<String> {
        Binding(
            get: { page?.text ?? "" },
            set: { value in
                guard let index else { return }
                let old = book.pages[index].text
                book.pages[index].text = value
                book.pages[index].storyRuns = EditorialRichText.adjusted(book.pages[index].storyRuns, from: old, to: value)
            }
        )
    }

    var groups: [[BookPage]] {
        var spreads: [[BookPage]] = []
        var partner: BookPage?
        for (index, page) in book.pages.enumerated() {
            if page.effectiveLayout == .fullSpread {
                if let previous = partner { spreads.append([previous]) }
                partner = nil
                spreads.append([page])
            } else if index == 0 && book.printSettings?.firstPageOnRight == true {
                spreads.append([page])
            } else if let previous = partner {
                spreads.append([previous, page])
                partner = nil
            } else {
                partner = page
            }
        }
        if let partner { spreads.append([partner]) }
        return spreads
    }

    var navigatorSpreads: [NavigatorSpread] {
        groups.compactMap { row in
            guard let first = row.first else { return nil }
            let blankLeft = row.count == 1 && first.effectiveLayout != .fullSpread
                && first.id == book.pages.first?.id && book.printSettings?.firstPageOnRight == true
            return NavigatorSpread(id: first.id, pages: row, blankLeft: blankLeft)
        }
    }

    var body: some View {
        editorContent
            .inspector(isPresented: $showsInspector) {
                sidePanel
                    .inspectorColumnWidth(min: 270, ideal: 300, max: 420)
            }
            // The window can't shrink below the panes it shows, so the inspector never gets clipped.
            .frame(minWidth: (showsNavigator ? navigatorWidth : 0) + 640 + (showsInspector ? 280 : 0))
            .toolbar(id: "editor") { editorToolbar }
            .navigationTitle(book.title.isEmpty ? tr("Untitled") : book.title)
            .navigationSubtitle(toolbarSubtitle)
            .toolbarTitleMenu { bookTitleMenu }
            .focusedSceneValue(\.editorCommands, editorCommands)
            .onChange(of: showsInspector) { _, visible in
                if !visible {
                    finishPhotoAdjustmentEdit()
                    finishFilmEdit()
                }
            }
            .sheet(item: $comparison) { comparisonSheet($0) }
            .alert(tr("Delete the page?"), isPresented: $showDelete) {
                Button(tr("Cancel"), role: .cancel) {}
                Button(tr("Delete"), role: .destructive, action: deletePage)
            } message: {
                Text(tr("The page’s photos will remain available in the book."))
            }
            .overlay {
                if let browsing = browsingSpread {
                    bookBrowser(start: browsing)
                }
            }
    }

    var editorContent: some View {
        editorWithBookObservers
            .onChange(of: inlineBoxFocus) { previous, current in
                if previous != nil && current == nil && inlineEditingBox == previous { inlineEditingBox = nil }
            }
            .onChange(of: editorialFocus) { previous, current in
                if let previous, current == nil, editingEditorial == previous { editingEditorial = nil }
            }
            .onChange(of: selectedText) { previous, current in
                if current != nil, previous == nil, inspector == .page { inspector = .text }
                if current == nil, inspector == .text { inspector = .page }
            }
            .onChange(of: selectedPhoto) { previous, id in
                if canvasPhotoSelection?.photoID != id { canvasPhotoSelection = nil }
                if comparePhotoOriginal != id { comparePhotoOriginal = nil }
                if previous != id { filmAppliesToBook = false }
                if let adjustmentEdit, adjustmentEdit.photoID != id { finishPhotoAdjustmentEdit() }
                if case let .photo(target)? = filmEdit.target, target != id { finishFilmEdit() }
                followSelectionInInspector(previous: previous, current: id)
            }
            .onChange(of: filmScope) { _, _ in finishFilmEdit() }
            .onChange(of: pendingIssue) { _, issue in
                guard let issue else { return }
                pendingIssue = nil
                revealIssue(issue)
            }
            .onDisappear {
                issues.stop()
                adjustmentPreviewTask?.cancel()
                filmPreviewTask?.cancel()
                undoManager?.removeAllActions(withTarget: undoTarget)
            }
            .overlay(alignment: .topLeading) {
                dragPreview.allowsHitTesting(false).accessibilityHidden(true)
            }
            .animation(.snappy(duration: 0.22), value: showsNavigator)
            .animation(.snappy(duration: 0.22), value: showsTray)
    }

    private var editorPanes: some View {
        HStack(spacing: 0) {
            if showsNavigator {
                // Selecting a photo or text must not rebuild every thumbnail of a long book.
                Memoized(key: navigatorKey) { navigatorPane }
                    .equatable()
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack(spacing: 0) {
                canvas.frame(maxWidth: .infinity, maxHeight: .infinity)
                if showsTray {
                    photoTray
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .background { Theme.table.ignoresSafeArea() }
        .background(alignment: .topLeading) {
            canvasEventMonitor
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .topTrailing) {
            Color.clear.frame(width: 1, height: 1)
                .popover(isPresented: $showsIssuesFromMenu, arrowEdge: .bottom) { issuesPopover }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .foregroundStyle(ink)
        .tint(pine)
        .coordinateSpace(name: EditorDropTarget.coordinateSpace)
        .onPreferenceChange(EditorDropFrames.self) { dropFrameStorage.frames = $0 }
        .onPreferenceChange(CanvasHitMaps.self) { canvasHits.maps = $0 }
    }

    private var editorWithBookObservers: some View {
        editorPanes
            .task { recheckIssues(immediately: true) }
            .task(id: book.pages.contains { $0.isMapPage }) {
                if !mapDataReady, book.pages.contains(where: \.isMapPage) { mapDataReady = await MapDataStore.shared.prepare() }
            }
            .task(id: mapLocationsToRead) { await readMapLocations() }
            .onChange(of: book) {
                recheckIssues()
                pruneGroupSelection()
                pruneCropSession()
            }
            .onChange(of: proofProfileUsable) { _, usable in
                if !usable { proofColors = false }
            }
            .onChange(of: canvasGroup) { groupDrag.resetAll() }
            .onChange(of: selection) { selectionChanged() }
            // A single selection anywhere (a library photo, the cover) ends a selection of several.
            .onChange(of: selectedPhoto != nil || selectedBox != nil || selectedEditorial != nil || coverSide != nil) { _, single in
                if single, canvasGroup.isActive { canvasGroup = CanvasGroupSelection() }
            }
            // A package renamed or moved in Finder changes where the photo files are looked up.
            .onChange(of: directory) { recheckIssues(immediately: true) }
            .onChange(of: checksSpellingInIssues) { recheckIssues(immediately: true) }
            .onChange(of: book.photos.map(\.filename), initial: true) { refreshMissingFiles() }
            // A file that disappears (or comes back) while the book is open shows up in the live check.
            .onChange(of: issues.report) { _, report in
                let found = report?.blockers.filter { if case .missingFile = $0.problem { true } else { false } }.count ?? 0
                if found != missingFileIDs.count { refreshMissingFiles() }
            }
            .onChange(of: directory) { refreshMissingFiles() }
            .onChange(of: book.photos.map(\.id), initial: true) { _, ids in
                photoIndices = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
            }
    }

    /// Observes clicks, keys and scrolls in the window for the canvas (`CanvasDeleteShortcut`).
    var canvasEventMonitor: CanvasDeleteShortcut {
        CanvasDeleteShortcut(onDelete: deleteEditorSelection, onDeselect: deselectCanvas,
                                 onNudge: handleArrowKey, onClick: { selectObject(at: $0, modifiers: $1) },
                                 onPointerDown: { point in
                guard browsingSpread == nil else { return }
                groupDrag.resetAll()
                if dropFrames[.canvasViewport]?.contains(point) == true {
                    editorInput.target = .canvas
                } else if !isNavigatorPoint(point) {
                    editorInput.target = .none
                }
            }, onKeyboardTraversal: { editorInput.target = .none },
                                 onContextMenu: canvasMenu(at:), canTurnPages: canTurnPages(at:),
                                 onTurnPage: turnCanvasPage, onSelectAll: selectAllObjects,
                                 onBeginTextEditing: beginTextEditingFromKeyboard,
                                 onToggleTextStyle: toggleSelectedTextStyle,
                                 canBeginMarquee: canBeginMarquee(at:),
                                 onMarquee: { updateMarquee(from: $0, to: $1, ended: $2) },
                                 onDoubleClick: doubleClickCanvas(at:), onScroll: scrollCanvas(at:delta:),
                                 edit: canvasEditCommands)
    }

    /// A new page ends what belonged to the previous one: a drag in progress and the framing of its map.
    func selectionChanged() {
        groupDrag.resetAll()
        if let session = mapAdjust, session.pageID != selection { endMapAdjust() }
    }

    func pruneCropSession() {
        guard let session = cropSession else { return }
        switch session.surface {
        case let .cover(front):
            let side: CoverSide = front ? .front : .back
            if coverPhotoID(side) != session.photoID { cropSession = nil }
        case let .canvasPage(pageID):
            if book.pages.first(where: { $0.id == pageID })?.photoIDs.contains(session.photoID) != true {
                cropSession = nil
            }
        default:
            cropSession = nil
        }
    }

    /// `proof: false` keeps sRGB where the soft proof does not belong, such as the Compare sheet.
    func preview(_ photo: BookPhoto, small: Bool = false, crop: PhotoCrop = PhotoCrop(),
                         fills: Bool = true, settings: FilmSettings? = nil, proof: Bool = true) -> some View {
        let url = BookStorage.assetURL(filename: photo.filename, in: directory)
        let original = settings == nil && (compareOriginal || comparePhotoOriginal == photo.id)
        let look = settings ?? (original ? FilmSettings() : book.effectiveFilm(for: photo))
        let lutURL = look.lutFilename.map { BookStorage.lutURL(filename: $0, in: directory) }
        let draft = adjustmentEdit?.photoID == photo.id && !small && settings == nil && !original
            ? adjustmentEdit?.preview : nil
        let isLive = draft.map { $0 != (photo.adjustments ?? PhotoAdjustments()) } ?? false
        let limit = small ? 180 : (isLive ? 640 : 1440)
        let corrections = isLive ? draft : photo.adjustments
        var request = EditorPreviewRequest(url: url, limit: limit, look: look, lutURL: lutURL,
                                           adjustments: original ? nil : corrections,
                                           isFilmSwatch: settings != nil)
        // The soft proof is for the canvas only: thumbnails and film swatches stay sRGB.
        if proof, !small, settings == nil, proofColors, let reference = proofProfile {
            request.proof = ProofProfile(reference: reference, directory: directory)
        }
        return EditorPreview(request: request, crop: crop, fills: fills,
                             filmEdit: !small && settings == nil && !original ? filmEdit : nil,
                             photoID: photo.id, inheritsBookFilm: photo.film == nil,
                             fileIsMissing: missingFileIDs.contains(photo.id), missingLabel: tr("Photo file missing")) {
            placeholder
        }
    }

    var dimensions: String {
        let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
            .locale(Locale(identifier: language))
        return "\((book.format.widthMM / 10).formatted(style)) × \((book.format.heightMM / 10).formatted(style)) cm"
    }

    var aspect: CGFloat {
        CGFloat(max(0.1, min(10, book.format.widthMM / max(1, book.format.heightMM))))
    }

    var physicalPageCount: Int {
        book.pages.reduce(0) { $0 + ($1.effectiveLayout == .fullSpread ? 2 : 1) }
    }

    func number(of leaf: BookPage) -> Int {
        book.pageNumber(of: leaf)
    }

    func spreadNumber(_ spread: [BookPage]) -> String {
        guard let first = spread.first, let last = spread.last else { return "" }
        let start = number(of: first)
        let end = number(of: last) + (last.effectiveLayout == .fullSpread ? 1 : 0)
        return start == end ? String(start) : "\(start)–\(end)"
    }

    func caption(_ value: String) -> some View {
        Text(value)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(ink)
            .accessibilityAddTraits(.isHeader)
    }

    func intro(_ value: String) -> some View {
        Text(value).font(.caption).foregroundStyle(muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    func action(_ symbol: String, _ label: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    func conceptName(_ value: String) -> String {
        PhotoAnalyzer.displayName(for: value, language: language)
    }

    func photos(on page: BookPage) -> [BookPhoto] {
        page.photoIDs.compactMap(indexedPhoto)
    }

    func photoIndex(_ id: UUID) -> Int? {
        if let index = photoIndices[id], book.photos.indices.contains(index), book.photos[index].id == id {
            return index
        }
        return book.photos.firstIndex { $0.id == id }
    }

    func indexedPhoto(_ id: UUID) -> BookPhoto? {
        photoIndex(id).map { book.photos[$0] }
    }

    func pageComposition(_ page: BookPage) -> PageComposition {
        PageComposition(page: page, book: book, photoForID: indexedPhoto)
    }

    func coverName(_ side: CoverSide) -> String {
        side == .front ? tr("Front Cover") : tr("Back Cover")
    }

    func coverPhotoID(_ side: CoverSide) -> UUID? {
        side == .front ? book.cover?.frontPhotoID : book.cover?.backPhotoID
    }

    func editPages(_ name: String, restoringStoryOnPageID: UUID? = nil, change: (inout [BookPage]) -> Void) {
        let previous = book.pages
        change(&book.pages)
        registerUndo(previous, name: name, restoringStoryOnPageID: restoringStoryOnPageID)
    }

    func registerUndo(_ previous: [BookPage], name: String, restoringStoryOnPageID: UUID? = nil) {
        guard previous != book.pages, let undoManager else { return }
        undoTarget.register(undoManager, binding: $book, bookID: book.id, pages: previous, name: name,
                            restoringStoryOnPageID: restoringStoryOnPageID)
    }
}

struct NavigatorPreview<Content: View>: View, Equatable {
    let target: EditorDropTarget
    let book: Book
    let directory: URL
    let original: Bool
    let originalPhoto: UUID?
    var mapReady = false
    @ViewBuilder let content: () -> Content

    var body: some View { content() }

    nonisolated static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.target == rhs.target && lhs.book == rhs.book && lhs.directory == rhs.directory
            && lhs.original == rhs.original && lhs.originalPhoto == rhs.originalPhoto && lhs.mapReady == rhs.mapReady
    }
}

struct TextEditSession: Equatable {
    enum Target: Equatable {
        case box(pageID: UUID, boxID: UUID)
        case heading(pageID: UUID)
        case story(pageID: UUID)
        case caption(photoID: UUID)
        case cover(EditorView.CoverSide)
    }
    let target: Target
    let initialText: String
    let initialRuns: [EditorialTextRun]?
}

struct CoverImage {
    let id: UUID?
    let placement: PhotoPlacement?
}

@MainActor
final class EditorUndo {
    func registerCoverImage(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                            idKey: WritableKeyPath<BookCover, UUID?>,
                            placementKey: WritableKeyPath<BookCover, PhotoPlacement?>,
                            previous: CoverImage, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID, var cover = binding.wrappedValue.cover else { return }
            let current = CoverImage(id: cover[keyPath: idKey], placement: cover[keyPath: placementKey])
            cover[keyPath: idKey] = previous.id
            cover[keyPath: placementKey] = previous.placement
            binding.wrappedValue.cover = cover
            target.registerCoverImage(manager, binding: binding, bookID: bookID, idKey: idKey,
                                      placementKey: placementKey, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    func registerCoverValue<Value>(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                                   key: WritableKeyPath<BookCover, Value>, previous: Value, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID, var cover = binding.wrappedValue.cover else { return }
            let current = cover[keyPath: key]
            cover[keyPath: key] = previous
            binding.wrappedValue.cover = cover
            target.registerCoverValue(manager, binding: binding, bookID: bookID, key: key, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    func register(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID, pages: [BookPage], name: String,
                  restoringStoryOnPageID: UUID? = nil) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            let current = binding.wrappedValue.pages
            let currentByID = Dictionary(current.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            binding.wrappedValue.pages = pages.map { page in
                guard let latest = currentByID[page.id] else { return page }
                var restored = page
                if page.id != restoringStoryOnPageID {
                    restored.text = latest.text
                    restored.heading = latest.heading
                    restored.storyRuns = latest.storyRuns
                    restored.headingRuns = latest.headingRuns
                }
                restored.textBoxes = page.textBoxes?.map { box in
                    var restoredBox = box
                    if let latestBox = latest.textBoxes?.first(where: { $0.id == box.id }) {
                        restoredBox.text = latestBox.text
                        restoredBox.textRuns = latestBox.textRuns
                    }
                    return restoredBox
                }
                return restored
            }
            target.register(manager, binding: binding, bookID: bookID, pages: current, name: name,
                            restoringStoryOnPageID: restoringStoryOnPageID)
        }
        manager.setActionName(name)
    }

    func registerTextEdit(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                          target editTarget: TextEditSession.Target,
                          previous: String, previousRuns: [EditorialTextRun]? = nil, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            let current: String
            let currentRuns: [EditorialTextRun]?
            switch editTarget {
            case let .box(pageID, boxID):
                guard let pageIndex = binding.wrappedValue.pages.firstIndex(where: { $0.id == pageID }),
                      let boxIndex = binding.wrappedValue.pages[pageIndex].textBoxes?.firstIndex(where: { $0.id == boxID })
                else { return }
                current = binding.wrappedValue.pages[pageIndex].textBoxes?[boxIndex].text ?? ""
                currentRuns = binding.wrappedValue.pages[pageIndex].textBoxes?[boxIndex].textRuns
                binding.wrappedValue.pages[pageIndex].textBoxes?[boxIndex].text = previous
                binding.wrappedValue.pages[pageIndex].textBoxes?[boxIndex].textRuns = previousRuns
            case let .heading(pageID):
                guard let pageIndex = binding.wrappedValue.pages.firstIndex(where: { $0.id == pageID }) else { return }
                current = binding.wrappedValue.pages[pageIndex].heading ?? ""
                currentRuns = binding.wrappedValue.pages[pageIndex].headingRuns
                binding.wrappedValue.pages[pageIndex].heading = previous.isEmpty ? nil : previous
                binding.wrappedValue.pages[pageIndex].headingRuns = previousRuns
            case let .story(pageID):
                guard let pageIndex = binding.wrappedValue.pages.firstIndex(where: { $0.id == pageID }) else { return }
                current = binding.wrappedValue.pages[pageIndex].text
                currentRuns = binding.wrappedValue.pages[pageIndex].storyRuns
                binding.wrappedValue.pages[pageIndex].text = previous
                binding.wrappedValue.pages[pageIndex].storyRuns = previousRuns
            case let .caption(photoID):
                guard let photoIndex = binding.wrappedValue.photos.firstIndex(where: { $0.id == photoID }) else { return }
                current = binding.wrappedValue.photos[photoIndex].caption ?? ""
                currentRuns = nil
                binding.wrappedValue.photos[photoIndex].caption = previous.isEmpty ? nil : previous
            case let .cover(side):
                var cover = binding.wrappedValue.cover ?? BookCover(title: binding.wrappedValue.title)
                current = side == .front ? cover.title : (cover.backText ?? "")
                currentRuns = side == .front ? cover.frontTitleRuns : cover.backTextRuns
                if side == .front {
                    cover.title = previous
                    cover.frontTitleRuns = previousRuns
                } else {
                    cover.backText = previous.isEmpty ? nil : previous
                    cover.backTextRuns = previousRuns
                }
                binding.wrappedValue.cover = cover
            }
            target.registerTextEdit(manager, binding: binding, bookID: bookID, target: editTarget,
                                    previous: current, previousRuns: currentRuns, name: name)
        }
        manager.setActionName(name)
    }

    /// Makes undo and redo of a page insertion or deletion also move the page selection.
    func registerSelection(_ manager: UndoManager, binding: Binding<UUID?>, book: Binding<Book>, bookID: UUID, restoring: UUID?, then next: UUID?) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, book.wrappedValue.id == bookID else { return }
            binding.wrappedValue = restoring
            target.registerSelection(manager, binding: binding, book: book, bookID: bookID, restoring: next, then: restoring)
        }
    }

    func registerIgnoredSpellings(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                                  previous: [String]?, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            let current = binding.wrappedValue.ignoredSpellings
            binding.wrappedValue.ignoredSpellings = previous
            target.registerIgnoredSpellings(manager, binding: binding, bookID: bookID, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    func registerPrintSettings(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                               previous: PrintSettings?, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            let current = binding.wrappedValue.printSettings
            binding.wrappedValue.printSettings = previous
            target.registerPrintSettings(manager, binding: binding, bookID: bookID, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    func registerBookFilm(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                          previous: FilmSettings?, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            let current = binding.wrappedValue.film
            binding.wrappedValue.film = previous
            target.registerBookFilm(manager, binding: binding, bookID: bookID, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    /// Captions of several photos as one step, for **Caption Photos on This Page**.
    func registerCaptions(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                          previous: [UUID: String?], name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID else { return }
            var current: [UUID: String?] = [:]
            for index in binding.wrappedValue.photos.indices {
                let id = binding.wrappedValue.photos[index].id
                guard let caption = previous[id] else { continue }
                current[id] = binding.wrappedValue.photos[index].caption
                binding.wrappedValue.photos[index].caption = caption
            }
            target.registerCaptions(manager, binding: binding, bookID: bookID, previous: current, name: name)
        }
        manager.setActionName(name)
    }

    func registerPhotoValue<Value>(_ manager: UndoManager, binding: Binding<Book>, bookID: UUID,
                                   photoID: UUID, key: WritableKeyPath<BookPhoto, Value>, previous: Value, name: String) {
        manager.registerUndo(withTarget: self) { [weak manager] target in
            guard let manager, binding.wrappedValue.id == bookID,
                  let index = binding.wrappedValue.photos.firstIndex(where: { $0.id == photoID }) else { return }
            let current = binding.wrappedValue.photos[index][keyPath: key]
            binding.wrappedValue.photos[index][keyPath: key] = previous
            target.registerPhotoValue(manager, binding: binding, bookID: bookID, photoID: photoID, key: key,
                                      previous: current, name: name)
        }
        manager.setActionName(name)
    }
}

enum FilmTarget: Equatable {
    case book, photo(UUID)
}

@Observable final class FilmEdit {
    private(set) var bookID: UUID?
    private(set) var target: FilmTarget?
    private(set) var initial: FilmSettings?
    var draft: FilmSettings?
    var preview: FilmSettings?

    func start(bookID: UUID, target: FilmTarget, settings: FilmSettings) {
        self.bookID = bookID
        self.target = target
        initial = settings
        draft = settings
        preview = nil
    }

    func clear() {
        target = nil
        bookID = nil
        initial = nil
        draft = nil
        preview = nil
    }
}

struct FilmSlider: View {
    let label: String
    let value: WritableKeyPath<FilmSettings, Double>
    let target: FilmTarget?
    let committed: FilmSettings
    let edit: FilmEdit
    let change: (Double) -> Void
    let editingChanged: (Bool) -> Void

    var amount: Double {
        (edit.target == target ? edit.draft ?? committed : committed)[keyPath: value]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.system(size: 11))
                Spacer()
                Text(amount.formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .accessibilityHidden(true)
            // Quantized in the setter: a stepped Slider draws a tick mark per step on macOS.
            Slider(value: Binding(get: { amount }, set: { change(PhotoAdjustmentsPanel.quantized($0, step: 0.02, in: 0...1)) }),
                   in: 0...1, onEditingChanged: editingChanged)
                .accessibilityLabel(label)
        }
    }
}

/// Reloads a preview when its request changes or when the editor learns that the file is back (or gone).
private struct PreviewTaskKey: Hashable {
    let request: EditorPreviewRequest
    let fileIsMissing: Bool
}

struct EditorPreview<Placeholder: View>: View {
    let request: EditorPreviewRequest
    let crop: PhotoCrop
    let fills: Bool
    let filmEdit: FilmEdit?
    let photoID: UUID
    let inheritsBookFilm: Bool
    /// The editor's belief that the file is gone; when it flips back a missing mark is cleared and the file is read again.
    var fileIsMissing = false
    var missingLabel = ""
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: NSImage?
    @State private var displayedURL: URL?
    /// The file this view found missing, so a photo whose file is gone shows a placeholder, not a spinner.
    @State private var missingURL: URL?

    var liveRequest: EditorPreviewRequest {
        guard let filmEdit, let target = filmEdit.target,
              target == .photo(photoID) || (target == .book && inheritsBookFilm),
              let look = filmEdit.preview, look != request.look else { return request }
        // Slider drafts keep the committed preset and its LUT. Smaller renders use a separate queue.
        var live = EditorPreviewRequest(url: request.url, limit: 640, look: look, lutURL: request.lutURL,
                                        adjustments: request.adjustments, isInteractive: true)
        live.proof = request.proof
        return live
    }

    @Environment(\.displayScale) private var displayScale

    /// Renders no larger than the frame needs, in steps so small resizes reuse the cache.
    static func sized(_ request: EditorPreviewRequest, frame: CGSize, zoom: Double, scale: CGFloat) -> EditorPreviewRequest {
        guard request.limit > 180, !request.isInteractive, frame.width > 0, frame.height > 0 else { return request }
        let needed = Double(max(frame.width, frame.height) * max(1, scale)) * max(1, zoom)
        let step = [480, 720, 1080, 1440, 2048].first { Double($0) >= needed * 1.1 } ?? 2048
        guard step < request.limit else { return request }
        var sized = EditorPreviewRequest(url: request.url, limit: step, look: request.look, lutURL: request.lutURL,
                                         adjustments: request.adjustments)
        sized.isFilmSwatch = request.isFilmSwatch
        sized.proof = request.proof
        return sized
    }

    var body: some View {
        let live = liveRequest
        GeometryReader { geometry in
            let request = Self.sized(live, frame: geometry.size, zoom: crop.zoom, scale: displayScale)
            Group {
                if fileIsMissing || missingURL == request.url {
                    MissingPhotoPlaceholder(label: missingLabel)
                } else if let image, displayedURL == request.url {
                    let frame = crop.imageRect(for: image.size, in: CGRect(origin: .zero, size: geometry.size), fills: fills)
                    Image(nsImage: image)
                        .resizable()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else {
                    placeholder()
                }
            }
            .task(id: PreviewTaskKey(request: request, fileIsMissing: fileIsMissing)) {
                // Show the navigator's thumbnail at once while the sharp render is on its way.
                if displayedURL != request.url, request.limit > 180 {
                    let thumbnail = EditorPreviewRequest(url: request.url, limit: 180, look: request.look,
                                                         lutURL: request.lutURL, adjustments: request.adjustments)
                    if let quick = await EditorPreviewLoader.cachedImage(for: thumbnail), !Task.isCancelled {
                        image = NSImage(cgImage: quick, size: NSSize(width: quick.width, height: quick.height))
                        displayedURL = request.url
                    }
                }
                let pixels = await EditorPreviewLoader.image(for: request)
                if pixels == nil, !Task.isCancelled, !FileManager.default.fileExists(atPath: request.url.path) {
                    missingURL = request.url
                    return
                }
                guard !Task.isCancelled, let pixels else { return }
                missingURL = nil
                image = NSImage(cgImage: pixels, size: NSSize(width: pixels.width, height: pixels.height))
                displayedURL = request.url
            }
        }
        .clipped()
    }
}

/// Drawn where a photo's file is gone: a neutral frame at the photo's proportions with an icon, and a
/// short label when there is room. It sits in the canvas, thumbnails and the Photo Library alike.
struct MissingPhotoPlaceholder: View {
    let label: String

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                Rectangle().fill(Color.secondary.opacity(0.16))
                VStack(spacing: 4) {
                    Image(systemName: "photo.badge.exclamationmark")
                        .font(.system(size: max(10, min(36, side * 0.3))))
                    if side > 90 {
                        Text(label)
                            .font(.caption)
                    }
                }
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }
}

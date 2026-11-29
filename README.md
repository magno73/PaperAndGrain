# Paper & Grain

[![CI](https://github.com/magno73/PaperAndGrain/actions/workflows/ci.yml/badge.svg)](https://github.com/magno73/PaperAndGrain/actions/workflows/ci.yml)

Paper & Grain is a native Mac app that turns a travel album into a printed photobook. It mixes photos and stories, film looks and editorial page templates. It also exports print-ready PDFs.

It is written in SwiftUI. Photo access uses PhotoKit, photo analysis uses Vision and the PDF output uses Core Graphics and Core Text. Everything runs on your Mac: photos are copied into the book and analysed locally, and nothing is uploaded. The app itself contacts one server, eci.org, and only when you click **Download PSO Coated v3 from ECI…**, to fetch that color profile, which belongs to ECI. When you import from Photos, PhotoKit may download originals from iCloud, as Photos does. The interface is available in English and Italian; choose the language in **Settings** (⌘,).

> **Status:** a working prototype that is used to build real books. It has been run on macOS 27; macOS 14, 15 and 26 are supported but not yet tested. Expect rough edges, and check every PDF with your print shop before ordering.

## Features

- **Start from an album.** Pick an album in Photos, or files in Finder. Choose a book size from 21 common photobook formats or a custom one. A first draft is laid out in shooting order.
- **Twelve book templates in three families.** **Classics**, **Studio** and **Photobook**, the last drawn from award-winning photobooks. A template sets paper, type, margins, page rhythm, cover and spine.
- **Page layouts.** An automatic gallery, fixed layouts with margins or full bleed, full spreads and text-over-photo pages. Photos, text boxes and stories can be moved, resized, cropped, aligned with guides and stacked in front of or behind each other.
- **Captions.** Each photo can carry a caption, set in the book's caption style, below, above or on the photo; place and date can fill it.
- **Stories.** Write next to your photos. **Suggested photos** finds pictures that match the text, using on-device labels in English and Italian.
- **Photo editing.** Auto enhance, light, color, black & white, detail, curves, levels and selective color. Film looks: built-in presets, 14 film-emulation LUTs and your own `.cube` or HaldCLUT files, for the whole book or a single photo.
- **Print output.** A proof PDF, a generic print PDF with bleed (`Interior.pdf` and `Cover.pdf` with spine) and print-service profiles that follow a printer's product: Pixartprinting's 21 × 21 cm hardcover, Saal Digital's hardcover photo book, Peecho's hardcover, layflat and softcover books, WhiteWall's Coffee Table Book, Lulu's hardcover casewrap and paperback, Mixam's hardcover, and Blurb's ImageWrap hardcover and softcover (see [Print services](docs/print-services.md)). A preflight check flags photos below the target resolution and, for a print service, sizes and page counts the product does not take.
- **Maps.** A map page draws the trip from the photos' locations, as vectors, from public-domain data bundled with the app.
- **Checks while you work.** **Issues** runs the print preflight as you edit: text that overflows, photos below the print resolution, missing files (with **Relink…**), text and photos near the trim, captions that do not fit, a printer's page-count and size rules, colors the printer cannot reach and possible misspellings. Print guides draw the safe margin and the bleed on the canvas.
- **Working with many photos.** Select several objects to align and distribute them, cut, copy, paste and duplicate objects, duplicate a page, and stack near-duplicate photos in the Photo Library.
- **Color output.** Print PDFs in sRGB or in CMYK with the printer's profile, and a proof view of the canvas in the profile's colors.
- **Command line.** A CLI to build, analyse, edit and export books from JSON, so scripts and AI agents can work on a book.

![Three spreads exported from Paper & Grain with the Monograph, Postcard and Slide templates](docs/images/sample-spreads.jpg)

*Spreads exported by the app with the Monograph, Postcard and Slide templates, using the sample photo and synthetic images.*

## Download

Download `Paper-and-Grain-<version>.zip` from [Releases](https://github.com/magno73/PaperAndGrain/releases), unzip it and move **Paper & Grain** to Applications. The beta is built for Apple silicon and Intel Macs with macOS 14 or later. The release notes list the tested systems and signing status.

For the public beta, macOS may show a warning on the first launch because the build is signed locally and has no Apple notarization ticket. If you trust the download, attempt to open the app once, then choose **System Settings › Privacy & Security › Open Anyway** for Paper & Grain. [Apple’s instructions](https://support.apple.com/en-us/102445)

Download the matching `.sha256` file next to the zip and run `shasum -a 256 -c Paper-and-Grain-<version>.zip.sha256` in that folder to verify the download.

Start with **Open the Sample Book**. Try selecting and cropping a photo, inserting a page, and exporting a viewing PDF. [Report an issue](https://github.com/magno73/PaperAndGrain/issues/new) with your macOS version, Mac chip and reproduction steps. Use the sample book or synthetic images in attachments.

## Requirements

- **To run:** macOS 14 Sonoma or later, Apple silicon or Intel. On macOS 26 and later the panels use Liquid Glass.
- **To build from `main`:** Xcode 26.6 or later. Use Xcode 27.2 to build the `v0.11.0` tag.

## Build and run

From the repository root:

```sh
./scripts/build-app.sh            # optimized universal build (Apple silicon and Intel)
./scripts/build-app.sh debug      # faster build for development
open ~/Applications/"Paper & Grain.app"
```

The script builds the executable, bundles resources and translations, signs the app locally and copies it to **`~/Applications/Paper & Grain.app`**. Every build replaces that copy, so the latest one is always in the same place. A versioned copy also stays in `dist/<version>/`. Set `PAPERGRAIN_INSTALL_DIR` to install somewhere else. `scripts/package-release.sh` makes the release zip.

The bundle identifier is `me.magno.paperandgrain`; drafts live in `~/Library/Application Support/PaperAndGrain`. Use the bundle, not `swift run`, when you test access to Photos: macOS grants that permission to the signed app.

Run the tests with:

```sh
swift test
```

See the [release guide](docs/releasing.md) for packaging, signing and publishing a beta.

## Make your first book

1. Choose **New Book from a Photos Album** and allow access when macOS asks. Pick **Recents**, **Favorites** or one of your albums, select the pictures, set the size and press **Auto-Layout**. **New Book from Finder Files** works without Photos. **Open the Sample Book** needs no permissions at all.
2. A new book opens on the **Book Templates** chooser. **Apply** sets paper, type and margins. **Cancel** keeps the basic style. You can change the template later from **Style** in the toolbar.
3. Arrange the pages. Drag photos from the **Photo Library** tray at the bottom onto a page, drag thumbnails in the **Pages** sidebar to reorder pages, and pick a layout with **Layout** in the toolbar.
4. Select a heading, story or text box to write and format it. Select a photo to adjust it or give it a film look.
5. Choose **Save Project** to keep a `.papergrain` package, then **Export PDF** or **Export for Print**.

## The window

| Area | What it does |
|---|---|
| **Pages** (left, ⌃⌘S) | Spread thumbnails. Drag to reorder; hover between pages for **+**; right-click to insert, duplicate, move or delete. After clicking a thumbnail, ← → step one page and ↑ ↓ one spread. Drag the edge to make thumbnails larger. |
| **Toolbar** | **Insert**, **Style** (book template), **Layout** (page layout), **Film**, **Issues**, **Export**, **Photo Library** and **Inspector**. Click the book title for **Book & Print**, templates, saving and exporting. |
| **Canvas** | One page or a spread (⌘1, ⌘2), zoom (⌘+, ⌘−, ⌘0). When the whole page fits, scroll or swipe to turn pages. **Browse the Book** (⌥⌘↩) shows the book full screen. |
| **Photo Library** (bottom, ⌥⌘L) | Thumbnails in each photo's own proportions. Filters **All**, **Unused** and **On Page**, sorting by date, place or subject, a theme filter and search. Drop files from Finder or Photos here, or choose **Import Files…** from its menu, to add them to the open book. |
| **Inspector** (right, ⌥⌘I) | Tabs follow the selection. **Page** or **Cover**. **Text** for a heading, story, box or cover text. **Photo** for a selected photo, cover photo included. **Film** for the book look when no photo is selected. |

The app frame follows the Mac's light or dark appearance. Pages always keep their template colors.

## Laying out pages

- **Select and move.** A click selects the topmost object. Click blank paper, or press Esc or ⇧⌘A, to deselect. Arrow keys nudge the selection by 1 pt, or 10 pt with ⇧. Delete removes it from the page, and ⌘Z brings it back.
- **Copy and paste.** With objects selected and no text being typed, **Edit › Cut, Copy, Paste** act on them; while you type they work on the text as usual. Pasted objects keep their place on the page and their order, and become the selection. On the page they came from, text boxes land 12 pt lower and to the right; a photo is on a page only once, so it is not pasted there again, and a note says so. A story pastes as the page's story when the page has none, otherwise as a text box. Into another book, text boxes and stories paste but photos do not, because their image files stay in the first book. Text copied from another app pastes as a text box in the middle of the page, and copied text boxes and stories paste as plain text elsewhere. **Edit › Duplicate** copies them on the same page. ⌘D is **Page › Duplicate Page** unless canvas objects that can be duplicated (text boxes or the story) are selected; then it is **Edit › Duplicate**. Each is one ⌘Z step.
- **Several objects.** ⇧-click or ⌘-click adds an object to the selection or takes it out; drag on blank paper to draw a selection rectangle, which selects everything it touches; ⌘A selects every object on the page. A selection stays on one page; the cover keeps one object at a time. Drag any selected object to move them all (text stops at the page edges, photos may overflow as far as a single photo can, and the selection snaps by its bounding box), nudge them with the arrow keys, or press Delete to take the photos and text boxes off the page. **Arrange › Align** (left, center, right, top, middle, bottom) lines them up on the selection's bounding box, or a single object on the page's safe margin (text also keeps off a print service's binding margin); **Distribute** spaces three or more evenly between the outer two; **Make Same Width / Height** uses the object selected last (photos keep their proportions). Layer commands move the selection together. The Page tab shows the count and the same buttons, and each action is one ⌘Z step.
- **Page layouts.** **Page › Page Layout…**, or **Layout** in the toolbar, is the single control for the page type. **Automatic gallery** arranges the photos for you. Fixed layouts, with margins or full bleed, place frames, and **Full Spread** fills both pages. Photos that do not fit a layout stay listed on the page until there is room.
- **Photos.** Drag a photo from the tray onto a photo on the page to replace it. It keeps the same slot and layer and is never cropped without telling you:
  - with similar proportions, it fills the same frame;
  - an automatic gallery lays the page out again for the new proportions;
  - in a fixed layout, or a frame you placed by hand, the frame shrinks to the whole photo and nothing else moves;
  - a full-bleed slot is filled, and a note says the photo was cropped.

  Drag a photo onto an empty slot to fill that slot, or onto an empty page to start its layout. Anywhere else it gets a free frame where you drop it. Use the corner handles to resize, even past the trim. Double-click to crop, then press **Done**. Drop a photo inside another one to swap them; hold ⌥ to overlap freely instead. Guides show alignment with the edges and centers of other objects and of the page. Snapping happens while you drag: the photo jumps to the guide and stays where you see it when you let go. The page edges pull a little harder, so a photo brought close to the trim lands exactly on it. Keep dragging past the pull to place it freely, or hold ⌥ to ignore all guides.
- **Resolution.** A photo whose print resolution falls below the book's target (300 ppi unless changed in **Book & Print**) shows a warning badge in its corner: orange below the target, red below two thirds of it. Hover the badge for the value; the **Photo** tab shows the print resolution of the selected photo. The value counts the crop and the zoom, like the export preflight.
- **Layers.** Right-click, or Control-click, a photo, box or story for its own menu. It includes **Bring to Front**, **Bring Forward**, **Send Backward** and **Send to Back**. The same commands are in the **Arrange** menu (⇧⌘F, ⌥⇧⌘F, ⌥⇧⌘B, ⇧⌘B). The order is saved and used in the PDF.
- **Captions.** Select a photo and type its **Caption** at the top of the **Photo** tab. The text belongs to the photo, so it appears on every page where the photo is placed; **Position** chooses, for this page, **Automatic**, **Below**, **Above**, **On Photo** (a band at the bottom of the picture, in the template's panel colors) or **Hidden**. Automatic puts the caption below the photo, or on it when there is no room above the safe margin, as with full-bleed photos. **Below** and **Above** also go on the photo where they would cross the safe margin, so a caption always prints inside it. In automatic galleries and fixed layouts every photo gives up the same space so the photos keep a common size and the captions share a baseline; a frame you placed yourself does not change and its caption moves with it. Double-click a caption on the page to edit it there; a click selects its photo. **Fill from Place and Date** writes "Etosha, 12 May 2024" from the photo's place and capture date, and **Photo › Caption Photos on This Page** does it for every empty caption on the page. A caption longer than 12 lines or 600 characters is cut with an ellipsis and listed in **Issues**. The cover shows no captions.
- **Text.** **Insert › Text Box** adds a free text frame that grows vertically as you type until you resize its height. **Insert › Page Heading** adds a heading to any page. Drag text to move it; use the side handles for width and the corners for height, even while editing. Double-click at any word, or press Return on a selected text box, heading, story or cover text, to edit directly in place with the exact page typography; press Esc to return to the selected frame. When text exceeds a fixed frame, a **+** badge on the bottom edge expands the box to fit. Drag the story's background, or its **Move Story Group** handle, to move heading, story and background together.
- **Duplicate a page.** **Page › Duplicate Page** (⌘D), or the same item in the Pages context menu, puts a copy right after the page and selects it. Text, frames, crops, layers and typography are copied; photos stay the same photos, so a photo can be on both pages. One ⌘Z removes the copy. It is disabled for the front and back cover and while you are typing.
- **Map pages.** **Insert › Map Page**, or the **Map** and **Map above text** page templates, draw where the book's photos were taken: land, large lakes and country borders in the template's colors, a dot for each place, the route in the order the photos were taken and place names in the caption style. The page tab chooses the photos (placed in the book, or all in the library), the route, place names, country borders (disputed ones are dashed) and the zoom, and lists the places so you can rename or hide each. A hidden place leaves the map: no dot, no name, not on the route, and the map fits the other places, so hiding the departure city frames the trip. To frame the map yourself, double-click it (or choose **Adjust Map** in the Page tab or the map's context menu): drag to move it, pinch, scroll or use the slider to zoom, then **Done** or Esc; the whole adjustment is one ⌘Z step, and **Fit to Places** goes back to showing every place. A place is named after its photos' place, else the nearest town within 50 km, or up to 150 km on a map that shows a wide area. Photos without a location are left out; a map with none says so and is listed in **Issues**. The map is drawn on your Mac from Natural Earth's public-domain data, as vectors: it suits countries and regions, not city streets, and no map service is contacted. A book with a map page needs Paper & Grain 0.11 or later to be edited; 0.10 opens it read-only.
- **Cover.** **Cover**, **First Page** and **Back Cover** open from the Pages sidebar. **Insert › Title Page** adds an opening page with the book title. Both cover faces take a photo and text that you can move, resize and crop.

## Book templates

Choose **Style** in the toolbar, the **Book Template** row in the Page tab, or **File › Book Templates…**:

- **Classics:** Journal, Atlas, Gallery and Essential.
- **Studio:** Swiss Grid, Berlin Notebook and Japanese Interval.
- **Photobook:** Monograph, Postcard, Nocturne, Slide and Road Log. They draw on *The Americans*, *Fernweh*, Luigi Ghirri's colour photographs and *American Surfaces*.

Each template sets paper color, typefaces, margins, the automatic gallery, text-over-photo panels and a cover title scaled to the template. From a spine width of 5 mm, the spine carries the book title. **Show Page Numbers** turns printed folios on or off. [Template notes](docs/templates.md).

## Formatting text

Select a heading, story or text box and the **Text** tab opens, like Keynote's Format panel. Select words inside a text frame to format only that selection (a **Selected Text** banner appears in the inspector):

- **Font:** choose a family and style from the fonts installed on your Mac, with a live preview on click. Favorites and recent fonts are kept.
- **Style:** **Bold** (⌘B), **Italic** (⌘I), **Underline** (⌘U) and **Strikethrough** buttons, for the whole block or the selected text.
- **Size:** −, + or type the size in points.
- **Color:** the template's swatches or any color.
- **Alignment**, **Line Spacing** and **Character Spacing.**
- **Box:** a text box can have no background, the paper color or any color, and a border from 0.5 to 12 pt in any color.
- **Reset Selection Style** clears overrides on the highlighted text; **Reset to Template Style** removes local changes on the whole block. **Arrange** brings the object to the front or sends it to the back.

Select the cover title or the back cover text to format it in the same tab. Drag the border of an active text frame to move it without leaving edit mode. Book-wide defaults for headings, body text and captions are in **Book & Print › Book Typography**; captions have one style for the whole book. The editor, thumbnails and PDF share the same Core Text layout, so what you see is what prints.

## Photo adjustments and film looks

Select a photo. The **Photo** tab groups **Adjust**, **Film** and **Analysis** in sections that start collapsed. The current look is shown next to **Film**.

- **Adjust:** **Auto Enhance** analyses the photo on your Mac and proposes values you can edit. Then come light, color and white balance, black & white, detail and sharpness, noise reduction, vignette, curves, levels and selective color. **Compare with original** shows the untouched file. Adjustments follow the photo everywhere it is used, and into the PDF.
- **Film for one photo:** with a photo selected, a film choice changes **only that photo**. Tick **Change the whole book** to change the book look instead; the photo then follows the book again. **Follow Book** removes a photo's own look.
- **Film for the whole book:** with nothing selected, the **Film** tab sets the look for every photo that follows the book. It also tells you how many photos have their own look, and **Match Book** brings them back.
- **LUTs:** **Choose LUT** lists 14 sRGB film-emulation LUTs by abpy, with descriptive names such as Natural Slide or Street Negative, and imports your own 3D `.cube` or HaldCLUT `.png`. Imported LUTs are copied into the project.

Every look choice or slider drag is a single ⌘Z step.

## Printing

**Book & Print** sets the format, bleed, safe margin, target resolution, PDF type, the side of the first page and the cover with spine width.

**Print service** in **Book & Print** chooses a printer's product and size, or **None (generic print)**. A product sets bleed and safe margin from its specification and lists its rules: page count, margins from the edges and the binding, and what the first and last pages are. If the book's size is not one the product offers, the section lists the product's sizes, closest first, and **Use …** changes the size only when you click it; changing size re-flows the pages. When a printer states a measure only in your quote (spine, hinge, board, bleed), the section has a field for it; one the product computes from the page count shows its value and accepts another. If the book has an odd number of pages for a product that counts in steps, the export adds blank pages at the end, and glued endpapers stay blank. Next to every product the app shows the date the specification was checked, a link to the printer's page and a reminder that Paper & Grain is not affiliated with the printer: check the printer's current requirements before ordering. When you create a book from an album, the size menu can show only the sizes of one print service.

The catalog holds Pixartprinting (21 × 21 cm hardcover), Saal Digital (hardcover photo book, default cover and paper), Blurb (ImageWrap hardcover, softcover), Peecho (hardcover, layflat, softcover), WhiteWall (Coffee Table Book), Lulu (hardcover casewrap, paperback) and Mixam (hardcover); [Print services](docs/print-services.md) lists each product's sizes, what its export writes, what you still type from the printer's quote, and the services that cannot take a PDF. Each product shows the day its specification was read and a link to it; check the printer's current requirements before ordering.

- **Export for Print** writes `Interior.pdf` and, if enabled, `Cover.pdf`. It flags photos below the target resolution and the filler pages that panoramas need.
- **Issues** (⇧⌘I, or the toolbar button next to **Export**, a triangle or, when something blocks the export, an octagon) runs the same preflight check while you work, a moment after your last change, and shows the number of problems and warnings; a check mark means none. The popover lists problems first, then warnings, under the page they belong to. Click a row to go to the page and select the photo, text box, story or cover face. The list checks the book's print service when one is chosen (size, page count, measures from the quote, and text inside the product's wider margin along the binding), otherwise Generic Print.
- Before an export, a preflight check lists what would stop it, such as text that overflows its frame or a missing photo file, and the warnings, such as low resolution. Problems must be fixed before you can continue; warnings can be ignored.
- **Export PDF** offers **Viewing PDF**, **Generic Print**, the book's print service if it has one, and **Other print service…**, which picks any product in the catalog. A product's measures from your quote have fields there too; what you type for the book's own product is kept in the book. Blurb's two products write a one-page cover PDF and an inside PDF of single pages in CMYK (not a certified PDF/X-3:2002 file, so Blurb's check may refuse it); the Standard Landscape spine comes from Blurb's table, the other spines and cover panels are typed from Blurb's calculator. Saal Digital's photo book writes an interior PDF with one page per double page and a flat cover PDF, with the spine and fold-over from Saal's tables for the page count. Mixam's hardcover writes an interior PDF and a flat cover with 0.8 in bleed and a 0.2 in hinge; the spine comes from the Mixam cart. Lulu's two products write an interior PDF and a flat cover PDF with 0.125 in bleed (the hardcover's spine from Lulu's table, the paperback's from its formula; the casewrap's board, fold and wrap are typed from Lulu's cover template). WhiteWall's Coffee Table Book writes an interior PDF and a flat cover PDF; the page and cover sizes, bleed, fold, wrap and spine are typed from WhiteWall's configurator. Peecho's three books write one PDF of single pages with the front cover first and the back cover last, at the trim size with no bleed (Peecho adds it) and with no spine. The Pixartprinting 21 × 21 cm hardcover writes one 1:1 PDF: a flat hardcover with the spine width from your quote, then single 216 × 216 mm pages with 3 mm bleed. PDFs are not certified PDF/X.
- **Color** in **Book & Print** writes the print PDFs in sRGB or in CMYK. For CMYK choose the printer's output profile: GRACoL 2006 or FOGRA39 (included with the app), PSO Coated v3 (**Download PSO Coated v3 from ECI…** contacts eci.org once, on your click; the profile belongs to ECI), a CMYK profile installed on your Mac, or a file with **Choose ICC Profile…**. When the book's print service names a profile, the section says which and chooses it when it is at hand. The profile is copied into the book when you apply. The finished photos are converted once at the end (relative colorimetric with black point compensation), near-gray text, rules and borders (every template's ink) print with black ink only, the PDF names and embeds the profile as its output intent, and the editor and the viewing PDF stay sRGB. A print service that asks for flattened transparency gets panels blended into what lies beneath them, with the text kept as text.
- **View › Proof Colors** (with CMYK) shows the photos on the canvas as the profile prints them, with a **Proof:** tag on the page; it is a view setting, not saved in the book, and thumbnails stay sRGB. **Issues** warns when a photo has colors the printer cannot reach, with the share of the photo, for example "Colors will be duller in print (18 % of the photo is outside the printer's range)".

**Spelling.** Book text (headings, stories, text boxes, captions, the cover title and back cover text) is checked as you type, with red underlines, in Italian or English (the language is detected from the text); **Edit › Spelling and Grammar** has the system's options. **Issues** also lists possible misspellings as warnings with the page, the word and a few words around it; click a row to open that text for editing. The list leaves out place names of the book's photos, words in capitals, numbers, words under three letters and words you taught the Mac. **Ignore in This Book** on a row (one ⌘Z step) keeps the word out of this book's list, and **Learn Spelling** adds it to the Mac's dictionary for every app (not undoable here). **Settings › Check spelling in the issues list** turns the list off. The export sheet shows problems and print warnings only, not spelling. Nothing leaves the Mac.

**Similar photos.** The menu at the right of the Photo Library header has **Stack Similar Photos**, which is remembered between launches. When it is on, photos that are near-duplicates (the same shot twice, a burst, a re-cropped or brightened copy; found from the analysis, on your Mac) show as one thumbnail with a count badge. The photo shown is the one already placed in the book, otherwise the sharpest, otherwise the earliest. Click the badge to open the group in place and again to close it; dragging the thumbnail drags the photo shown. **Compare…** in the context menu shows the group side by side, four at a time, with size, date and where each photo is used; **Use This One** replaces the photos of the group that are near-duplicates of the chosen one itself (a chain of slowly changing shots can hold photos that are not alike; those stay) wherever they are placed, cover faces included. Frames, crops and layers stay. A caption is carried over: when the chosen photo has none it takes the caption of a replaced photo, and when both have different captions it keeps its own. Under the button the sheet says which pages will change and what happens to the caption, and the whole replacement is one ⌘Z step, named **Use This One**. No photo is removed from the book. Photos not analysed yet are never grouped; stacks appear as the analysis finishes. Filters, search and sorting work with stacks on: stacks are built from the photos that pass the filter, so **Unused**, **On Page** and a search show the best of the matching photos of each group, and a group with one match is a plain thumbnail. With the option off, every photo has its own thumbnail.

**Missing photos.** If a photo's file has gone from the book (deleted in Finder, a damaged copy), its frame shows a grey placeholder with a "Photo file missing" icon on the canvas, in the thumbnails and in the Photo Library, and **Issues** lists it as a problem. **Relink…** (on the issue row, in the photo's context menu and in the **Photo** tab) asks for an image file, copies it into the book and points the photo at it. The photo keeps its place, crop, adjustments and film look; its size is updated and it is analysed again. If the new image has other proportions (more than 1 % apart), a message says the crops may have shifted. With two or more missing files, **Relink All from Folder…** in the Issues list matches them to files in a folder (and its subfolders) by their original name, ignoring case and a real image extension (`Namibia.2024.dune` keeps its dots); when two files have the same name in different subfolders, the one with the photo's pixel size (or else its capture date) is taken if that picks exactly one, and otherwise the photo is listed as "several files named" and left alone. It shows how many were found and which were not before it copies anything. A missing cover photo has **Relink…** on its issue row too. A photo that came from the Photos library also offers **Copy Again from Photos**; it only works when you have already allowed access, and says so otherwise. Relinking copies files, so ⌘Z does not undo it. In a book that cannot be written (read-only location, newer format) the commands are off. The export sheet shows the problem but not the button: use **Issues** in the editor.

**Print guides.** **View › Show Print Guides**, or **Print Guides** in the zoom menu on the canvas, draws on every interior page a dashed line at the safe margin and a thin line at the bleed, outside the page. The choice is kept between launches, and a short legend appears the first time it is turned on in a session. The guides are only on the canvas: thumbnails, **Browse the Book** and the PDFs never show them. Changing **Safe margin** or **Bleed** in **Book & Print** moves the lines. Two warnings in **Issues** use the same lines: text whose frame crosses the safe margin, and a photo edge that stops less than the bleed inside the page edge (the message gives the distance), where a small cutting error would show paper. The edge on the binding side is not checked. The cover faces get no guides, and neither they nor the viewing PDF are checked.

Always use the exact dimensions and color requirements of the product you order.

## Help and about

**Help › Paper & Grain Help** (⌘?) opens a short guide in the interface language. **Paper & Grain › About Paper & Grain** shows the author, Marco Magnocavallo ([marco@magno.me](mailto:marco@magno.me)), the license and the source repository.

## Command line

The app binary includes a CLI. It can build a book from a JSON spec, list and search photos, apply patches, create variants, import LUTs and export PDFs:

```sh
swift run PaperAndGrain cli build trip.json Trip.papergrain
~/Applications/"Paper & Grain.app"/Contents/MacOS/PaperAndGrain cli export-pdf Trip.papergrain --profile print --output Trip.pdf
```

See the [CLI guide](docs/cli.md) for every command and the JSON formats.

## Privacy and project files

- **Photos:** selected photos are copied into the book. Photos may download originals from iCloud when they are needed.
- **Analysis:** Vision runs on the Mac on copies of up to 1,600 pixels. Labels and themes are stored in the project.
- **Drafts and packages:** a new book starts as a draft in your user's Application Support folder, and the welcome window lists every draft. Right-click a draft and choose **Delete Draft…** to move it to the Trash; after **Save As**, the draft moves to the Trash too. A saved `.papergrain` package holds the images, the analysis and the document; share it only as you would share the original album.
- **Saving:** a book renamed or moved in Finder while open keeps saving in its new place. If it disappears, use **Save As** to keep your changes. A book saved by a newer version of the app, or stored in a read-only location, opens read-only; **Save As** makes an editable copy of a book in a read-only location.
- **This repository:** it contains only synthetic or authorised test images. Keep personal albums, local projects and private text out of Git.

## Documentation

- [CHANGELOG.md](CHANGELOG.md): what changed in each version.
- [CONTRIBUTING.md](CONTRIBUTING.md): how to build, test and propose a change.
- [AGENTS.md](AGENTS.md): instructions for people and coding agents working on the code. Entry points, how to work in increments and how to verify changes.
- [Architecture and document format](docs/architecture.md)
- [Status](docs/status.md): what has been tested, what has not, and known limitations.
- [Templates](docs/templates.md)
- [Print services](docs/print-services.md): the catalog of printers' products and the services that cannot take a PDF
- [CLI](docs/cli.md), [editing commands](docs/cli-editing.md) and [media commands](docs/cli-media.md)

## Licensing

The film-emulation LUTs in `Resources/FilmLooks` come from [FujifilmCameraProfiles by abpy](https://github.com/abpy/FujifilmCameraProfiles). They are licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/), which forbids commercial use; see [CREDITS](Resources/FilmLooks/CREDITS.md) for the original file of each look. The app names the looks descriptively and uses no film or camera trademark. The CMYK profiles GRACoL 2006 and FOGRA39 in `Resources/ICCProfiles` come from the ICC Profile Registry, whose terms allow them to be embedded and shared unaltered; see [CREDITS](Resources/ICCProfiles/CREDITS.md). Map pages draw on Natural Earth, public-domain data; see [CREDITS](Resources/MapData/CREDITS.md). The fonts are the ones that ship with macOS. Check their embedding license before you sell printed books.

The source code is available under the [PolyForm Noncommercial License 1.0.0](LICENSE). You may use, study, modify and share it for any noncommercial purpose: personal projects, research, education, nonprofits. Selling the app or using the code in a commercial product is not allowed. For commercial licensing, write to [marco@magno.me](mailto:marco@magno.me). The bundled LUTs keep their own license, described above.

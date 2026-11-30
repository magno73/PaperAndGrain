# Paper & Grain

[![CI](https://github.com/magno73/PaperAndGrain/actions/workflows/ci.yml/badge.svg)](https://github.com/magno73/PaperAndGrain/actions/workflows/ci.yml)

A native, local-first Mac editor for travel photobooks with CMYK print PDF export, offline vector maps and a JSON CLI. Written in SwiftUI, AppKit, Core Graphics, Core Text, Core Image, ColorSync, Vision and PhotoKit, with **zero third-party dependencies**.

Everything runs on your Mac: photos are copied into self-contained `.papergrain` packages, analysed locally, and never uploaded. The only network request the app can make is a one-time fetch from `eci.org` when you explicitly click **Download PSO Coated v3 from ECI…**. The interface is available in English and Italian (**Settings**, ⌘,).

> **Public beta:** used to build real books and backed by 407 automated tests, currently tested on macOS 27 (macOS 14, 15 and 26 are supported in code and CI, not yet tested interactively). Print PDFs are not certified PDF/X: check every PDF with your print shop before ordering.

## Demo

[![Watch the Paper & Grain demo](docs/images/demo-cover.jpg)](docs/demo.md)

[▶ Watch the 50-second demo](docs/demo.md)

<details>
<summary>Or play the demo inline on this page</summary>

https://github.com/user-attachments/assets/c12cf39c-98ef-48e6-af52-c5d3b6184702

</details>

## Highlights

- **Local-first, printer-agnostic workflow.** Start from a Photos album or Finder files across 21 photobook formats or custom dimensions, without uploading photos to a printer's web app or locking your layout to one vendor.
- **Twelve editorial templates.** Three families (**Classics**, **Studio**, **Photobook**) set paper tone, typography, margins, page rhythm, text-over-photo panels and spine layout ([template notes](docs/templates.md)).
- **Shared Core Text layout and rich inline editing.** Double-click or press Return on any text box, heading, story or cover face to edit in place with live resize handles, border-drag moving, auto-grow, **Bold** (⌘B), **Italic** (⌘I), **Underline** (⌘U), **Strikethrough**, **Character Spacing** and per-selection formatting. The canvas, thumbnails and PDF share the same Core Text renderer.
- **Full page-layout controls.** Automatic galleries, fixed layouts, full-bleed spreads, snapping alignment guides, multi-object align/distribute, layers, copy/paste/duplicate, captions (auto-filled from place and date), near-duplicate photo stacking (**Stack Similar Photos**) and missing-file relinking.
- **Photo adjustments and film looks.** On-device **Auto Enhance**, light, color, B&W, detail, curves, levels, selective color, 14 bundled film-emulation LUTs and custom `.cube` / HaldCLUT import, per photo or book-wide.
- **Offline vector map pages.** Draws trip routes, land, lakes, borders and place labels from bundled Natural Earth public-domain data with zero map API calls; pan, zoom and hide or rename places directly on the canvas.
- **CMYK output, soft proof and live preflight.** Export viewing PDFs, generic print PDFs (`Interior.pdf` + `Cover.pdf` with spine) or data-driven profiles for Pixartprinting, Saal Digital, Blurb, Peecho, WhiteWall, Lulu and Mixam ([print services](docs/print-services.md)). Supports sRGB and CMYK (GRACoL 2006, FOGRA39, PSO Coated v3 or custom ICC profiles), black-only neutral text/rules, **View › Proof Colors**, print guides and a live **Issues** checker (resolution, overflow, trim/binding margins, gamut, missing files, spelling).
- **Scriptable CLI.** The app binary ships with a JSON CLI to build, inspect, search, patch and export books from scripts or coding agents ([CLI guide](docs/cli.md)).

![Three spreads exported from Paper & Grain with the Monograph, Postcard and Slide templates](docs/images/sample-spreads.jpg)

*Spreads exported by Paper & Grain with the Monograph, Postcard and Slide templates, using the sample photo and synthetic images.*

## Download and try it

Download `Paper-and-Grain-<version>.zip` and its `.sha256` checksum from [Releases](https://github.com/magno73/PaperAndGrain/releases) (universal binary for Apple silicon and Intel, macOS 14 Sonoma or later; Liquid Glass panels on macOS 26+). Verify the archive with `shasum -a 256 -c Paper-and-Grain-<version>.zip.sha256`, unzip it and move **Paper & Grain** to Applications.

Click **Open the Sample Book** on the welcome screen to try the full editor immediately with zero Photos permissions.

**Gatekeeper note:** the public beta zip is signed ad hoc and has no Apple notarization ticket yet. If macOS blocks the first launch, either attempt to open the app once and choose **System Settings › Privacy & Security › Open Anyway** ([Apple's instructions](https://support.apple.com/en-us/102445)), clear quarantine on the unzipped app (`xattr -dr com.apple.quarantine "/Applications/Paper & Grain.app"`), or build directly from source below.

## Build from source

Requires **Xcode 26.6 or later** (macOS 26 SDK for Liquid Glass; deployment target macOS 14). From the repository root:

```sh
./scripts/build-app.sh            # universal release bundle -> ~/Applications/Paper & Grain.app
./scripts/build-app.sh debug      # faster local build
swift test                        # run the test suite
```

Every build copies the signed bundle to `~/Applications/Paper & Grain.app` (and keeps a versioned copy in `dist/<version>/`). Set `PAPERGRAIN_INSTALL_DIR` to install elsewhere. Use the bundle, not `swift run`, when testing Photos access so macOS can attach the permission to the signed app.

## Command line

The same binary exposes a `cli` subcommand for headless book creation, patching and PDF export:

```sh
swift run PaperAndGrain cli build trip.json Trip.papergrain
~/Applications/"Paper & Grain.app"/Contents/MacOS/PaperAndGrain cli export-pdf Trip.papergrain --profile print --output Trip.pdf
```

See [docs/cli.md](docs/cli.md), [docs/cli-editing.md](docs/cli-editing.md) and [docs/cli-media.md](docs/cli-media.md) for the full contract.

## Documentation

- [User guide](docs/user-guide.md): complete walkthrough of the window, page layout, rich text formatting, film looks, printing, spelling, similar-photo stacks, relinking and privacy.
- [Architecture and document format](docs/architecture.md): internals, package schema, CMYK pipeline and Core Text composition.
- [Print services](docs/print-services.md): supported printers, specifications, quote-typed measures and known limits.
- [Templates](docs/templates.md): design notes for the twelve book templates.
- [Status](docs/status.md): verified behaviour, performance numbers, open items and known limitations.
- [CHANGELOG.md](CHANGELOG.md), [CONTRIBUTING.md](CONTRIBUTING.md), [AGENTS.md](AGENTS.md) and [Releasing](docs/releasing.md).

## Licensing

Paper & Grain is **source-available** under the [PolyForm Noncommercial License 1.0.0](LICENSE) (not an OSI open-source license). You may use, study, modify and share it for any noncommercial purpose: personal projects, research, education and nonprofits. Commercial use or selling the app is not permitted; for commercial licensing, write to [marco@magno.me](mailto:marco@magno.me).

Bundled third-party assets keep their own licenses:

- **Film-emulation LUTs** (`Resources/FilmLooks`): [FujifilmCameraProfiles by abpy](https://github.com/abpy/FujifilmCameraProfiles), [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/) (noncommercial; descriptive names only, no film or camera trademarks; see [CREDITS](Resources/FilmLooks/CREDITS.md)).
- **CMYK ICC profiles** (`Resources/ICCProfiles`): GRACoL 2006 and FOGRA39 from the ICC Profile Registry ([CREDITS](Resources/ICCProfiles/CREDITS.md)).
- **Map data** (`Resources/MapData`): Natural Earth public-domain vector data ([CREDITS](Resources/MapData/CREDITS.md)).
- **Fonts:** system fonts shipped with macOS; check their embedding license before selling printed books.

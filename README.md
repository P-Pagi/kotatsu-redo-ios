<div align="center">

# Kotatsu Redo iOS

**A native iOS manga & novel reader built with Swift 5.10, SwiftUI, UIKit, and GRDB.swift.**

[![Platform](https://img.shields.io/badge/Platform-iOS%2017.0%2B-0A84FF.svg?logo=apple)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-5.10-F05138.svg?logo=swift)](https://swift.org)
[![Xcode](https://img.shields.io/badge/Xcode-16.4%2B-147EFB.svg?logo=xcode)](https://developer.apple.com/xcode/)
[![iOS CI (macOS)](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-ci.yml/badge.svg)](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-ci.yml)
[![Notices](https://img.shields.io/badge/Notices-THIRD__PARTY__NOTICES.md-lightgrey.svg)](THIRD_PARTY_NOTICES.md)

Inspired by [Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo) — engineered natively for iOS using Swift Concurrency, TextKit 2, Core Image, AVFoundation, and WidgetKit.

> **Project Maturity Notice**: This repository is under active engineering validation. Core modules, deterministic CI builds, and single-title live Shinigami API/image checks pass on `macos-15` Simulator, while manual live GUI testing, physical iPhone QA, and code signing/distribution remain pending.

</div>

---

## Table of Contents

- [Overview](#overview)
- [Validation Status (Phase 8.4)](#validation-status-phase-84)
- [Features](#features)
- [Screenshots & UI Tour](#screenshots--ui-tour)
- [Architecture & Module Structure](#architecture--module-structure)
- [Tech Stack & Dependencies](#tech-stack--dependencies)
- [Getting Started (macOS)](#getting-started-macos)
- [Testing & Continuous Integration](#testing--continuous-integration)
- [Roadmap](#roadmap)
- [Acknowledgements & License](#acknowledgements--license)

---

## Overview

**Kotatsu Redo iOS** is a native iOS recreation of the core architecture, workflows, and reading capabilities of Kotatsu-Redo. Rather than wrapping web views or porting Android UI code, the project is structured as an acyclic 8-module Swift Package Manager workspace paired with an XcodeGen-generated iOS application and WidgetKit extension.

Engineering principles:
- **Strict Separation of Concerns**: Business logic lives in Swift actors, repositories, and view models outside SwiftUI views.
- **Concurrency Safety**: Actor isolation across networking (`ImageLoaderActor`), parser registry (`ParserRegistryActor`), downloads (`DownloadManagerActor`), and TTS playback (`NovelSpeechEngine`).
- **Network & Parser Hardening**: Centralized SSRF, DNS resolution, and HTTP redirect checks (`ParserURLSecurityValidator`) on parser and CDN image requests.
- **Privacy Declarations**: `PrivacyInfo.xcprivacy` manifests included for both `KotatsuApp` and `KotatsuWidgets`.

---

## Validation Status (Phase 8.4)

Latest verified baseline on `main` (Phase 8.4 commit `e00659e`):

| Area | Status | Evidence / Notes |
| :--- | :--- | :--- |
| **Deterministic CI Build & Tests** | **Verified** | Run [`49098244145`](https://github.com/P-Pagi/kotatsu-redo-ios/actions/runs/49098244145) (`success`): SPM XCTests, XcodeGen, `KotatsuWidgets`, `KotatsuApp`, and `KotatsuUITests` (`6` tests, `0` failures) |
| **Live Validation CI (`workflow_dispatch`)** | **Verified** | Run [`49098244940`](https://github.com/P-Pagi/kotatsu-redo-ios/actions/runs/49098244940) (`success`): includes `testOptionalLiveShinigamiSearchAndDetails` (`1` test, `0` failures) |
| **Shinigami Live API (`api.shinigami.io/v1`)** | **Verified** | HTTP `200` on `/manga/list`, `/manga/detail/{id}`, `/chapter/{id}/list` (with cursor pagination), and `/chapter/detail/{id}` (`65` pages) |
| **Live Search, Details & Chapters** | **Verified** | Live search returned *Demonic Emperor*; manga details and chapter list parsed end-to-end |
| **Live CDN Image & Security** | **Verified** | CDN image URL (`cdn.shinigami.gg`) returned HTTP `200`, passed `ParserURLSecurityValidator`, and decoded via `ImageLoaderActor` |
| **Reader Integration** | **Verified (Code + Deterministic)** | Code wiring and deterministic unit/UI tests verified; not yet tested via manual live GUI interaction |
| **Manual Live GUI Testing** | **Pending** | Requires interactive macOS Simulator / device session with live source browsing |
| **Physical iPhone Testing** | **Pending** | Real-device gestures, background downloads, memory pressure, and App Group runtime QA |
| **Multi-Manga / Multi-Chapter Stress** | **Pending** | Live validation intentionally scoped to 1 manga, 1 chapter, and 1 image |
| **Code Signing & TestFlight** | **Pending** | CI builds with `CODE_SIGNING_ALLOWED=NO`; provisioning and distribution not yet configured |

---

## Features

### Discovery, Sources & Search
- **Multi-Source Engine**: `MangaParserProtocol`, `ParserRegistryActor`, `JavaScriptParserEngine` (`JavaScriptCore`), `SwiftSoup` HTML parsing, and native Swift parsers (`ShinigamiParser`).
- **Source Management**: Enable/disable sources, mirror switching, source scoring/probing (`CommunityDatabase`), and per-source preferences.
- **Discovery & Cross-Source Search**: Sortable/filterable discovery feeds, tag & state filtering, cursor/offset pagination, and multi-source search.

### Reading Engine (Manga)
- **Reading Modes**: Left-to-Right (LTR), Right-to-Left (RTL), Vertical, Webtoon, and Double-Page modes with auto-detection.
- **Zoom & Unified Coordinate Space**: `UIScrollView`-backed zoom (`ZoomablePageView`) and normalized `ImageCoordinateSystem` (`0.0...1.0`) shared across zoom, tap zones, and masks.
- **Tap Zones**: Configurable left/center/right tap navigation respecting LTR/RTL direction and zoomed pan state.
- **Non-Destructive Image Filters**: Core Image pipeline (`CIColorControls`, `CIColorMonochrome`, `CISepiaTone`, `CIColorInvert`) for brightness, contrast, saturation, grayscale, sepia, and color inversion.
- **Scribble-to-Erase**: Non-destructive stroke masks anchored in normalized image coordinates, with brush sizing, undo/redo, persistence, and `.bk.zip` backup support.
- **24 Global & Per-Manga Preferences**: `ReaderPreferenceResolver` applies `Per-Manga Override ?? Global Preference` cleanly without leaking state across titles.

### EPUB / Novel TextReader & Native TTS
- **EPUB 2 & EPUB 3 Engine**: `ZIPFoundation` archive reader supporting `container.xml`, OPF manifest/spine ordering, NCX & EPUB 3 navigation, internal links, and inline images.
- **Hardened Parsing**: Protects against ZIP Slip, path traversal, and ZIP bombs, and strips `<script>`, `<iframe>`, and inline event handlers during HTML sanitization.
- **TextKit 2 Reader**: Pagination/scrolling, theme presets (Light, Dark, Sepia), typography controls, and text highlights.
- **Native Text-to-Speech (TTS)**: `AVSpeechSynthesizer`-powered narration (`NovelSpeechEngine`), sentence segmentation (`NovelSpeechSegmenter`), active sentence highlighting, playback rate/voice selection, and background audio playback.

### Library, Offline Downloads & Backups
- **SQLite Persistence (GRDB.swift)**: `MangaDatabase` (migrations `v1`–`v8`) and `CommunityDatabase` storing manga, chapters, history, bookmarks, categories, scrobblings, and reader preferences.
- **Background Downloads**: `DownloadManagerActor` + `BackgroundDownloadCoordinator` bridged to `AppDelegate.handleEventsForBackgroundURLSession`, with pause/resume/cancel/retry, duplicate prevention, and startup storage integrity checks.
- **Backup & Restore**: `.bk.zip` v2 archive export and transactional restore (`BackupService`) covering library, categories, history, bookmarks, preferences, and `HIDDEN_IMAGES`.
- **WidgetKit Extension**: `KotatsuWidgets` shares the `group.io.github.kotatsuredo.kotatsu` App Group container with `KotatsuApp`.

---

## Screenshots & UI Tour

> **Screenshot Status**: No static screenshot assets are bundled yet because active development is conducted on Windows and validated headlessly on GitHub Actions `macos-15` runners. Live GUI screenshots can be captured by running the `KotatsuApp` scheme in Xcode Simulator on macOS.

| Screen | Entry Point (`KotatsuFeatures`) | Purpose |
| :--- | :--- | :--- |
| **App Shell** | `MainShellView` | Tab-based navigation with independent `NavigationStack` paths and deep-link routing (`AppRouter`) |
| **Discover** | `DiscoverView` | Source switcher, filter sheets, sort orders, and paginated manga grid |
| **Library** | `LibraryView` | Grid/list toggle, favorite categories, reading progress badges, and download status |
| **Search** | `SearchView` | Debounced query input with multi-source search results |
| **Manga Details** | `MangaDetailsView` | Cover, synopsis, tags, favorite/category assignment, and chapter list |
| **Manga Reader** | `ReaderView` | Multi-mode reader, zoom/tap zones, image filters, scribble overlay, and per-manga settings |
| **Novel Reader & TTS** | `NovelReaderView` | TextKit 2 EPUB reader with themes, TOC, highlights, and native TTS controls |
| **Settings** | `SettingsView` | Global reader defaults, network/DoH options, storage management, and `.bk.zip` backup/restore |

---

## Architecture & Module Structure

`Package.swift` defines 8 acyclic Swift Package library targets consumed by `KotatsuApp` and `KotatsuWidgets` (configured via `project.yml`):

```mermaid
flowchart TD
    App["KotatsuApp (iOS App)"] --> Features["KotatsuFeatures"]
    Widgets["KotatsuWidgets (WidgetKit)"] --> Core["KotatsuCore"]
    Widgets --> Database["KotatsuDatabase"]

    Features --> Reader["KotatsuReader"]
    Features --> Integrations["KotatsuIntegrations"]
    Features --> Storage["KotatsuStorage"]
    Features --> Parsers["KotatsuParsers"]

    Reader --> Storage
    Reader --> Parsers
    Integrations --> Storage
    Storage --> Parsers
    Storage --> Database
    Parsers --> Database
    Parsers --> Network["KotatsuNetwork"]
    Database --> Core
    Network --> Core
```

| Target | Type | Responsibility |
| :--- | :--- | :--- |
| `KotatsuCore` | SPM Library | Domain models, `AppSettings`, `AppLogger`, `AppError`, navigation routes, deep-link parsing |
| `KotatsuDatabase` | SPM Library | `MangaDatabase` (`v1`–`v8`), `CommunityDatabase`, GRDB records, repositories, integrity checks |
| `KotatsuNetwork` | SPM Library | `URLSessionHTTPClient`, `ImageLoaderActor`, `ImageDownsampler`, `ParserURLSecurityValidator`, DoH & interceptors |
| `KotatsuStorage` | SPM Library | `DownloadManagerActor`, `BackgroundDownloadCoordinator`, `OfflineStorageManager`, `LocalStorageManager` |
| `KotatsuParsers` | SPM Library | `JavaScriptParserEngine`, `SwiftSoup` helpers, `ParserRegistryActor`, `ShinigamiParser`, `MangaRepositoryFactory` |
| `KotatsuReader` | SPM Library | `ReaderViewModel`, `PagePreloader`, `ReadingProgressManager`, `ImageFilterPipeline`, `EPUBEngine`, `NovelSpeechEngine` |
| `KotatsuIntegrations` | SPM Library | `.bk.zip` v2 `BackupService` export & atomic restore |
| `KotatsuFeatures` | SPM Library | SwiftUI views, view models, `AppContainer`, `AppRouter`, design system |
| `KotatsuApp` | iOS App | `@main` SwiftUI app, `AppDelegate`, entitlements, `Info.plist`, `PrivacyInfo.xcprivacy` |
| `KotatsuWidgets` | App Extension | WidgetKit extension sharing App Group `group.io.github.kotatsuredo.kotatsu` |
| `KotatsuUITests` | UI Test Bundle | Deterministic XCUITest suite targeting `KotatsuApp` |

---

## Tech Stack & Dependencies

- **Language & UI**: Swift 5.10, SwiftUI, UIKit (`UIScrollView`, `UIViewRepresentable`), Observation (`@Observable`), Swift Concurrency (`actor`, `async/await`)
- **Minimum Target**: iOS 17.0 (`TARGETED_DEVICE_FAMILY: 1,2` — iPhone & iPad)
- **Apple Frameworks**: `Foundation`, `SwiftUI`, `UIKit`, `AVFoundation`, `CoreImage`, `JavaScriptCore`, `WidgetKit`, `CryptoKit`, `Network`, `UniformTypeIdentifiers`, `OSLog`
- **Swift Package Dependencies** (`Package.swift`):
  - [`GRDB.swift`](https://github.com/groue/GRDB.swift) (`>= 6.29.3`, MIT) — SQLite persistence & migrations
  - [`SwiftSoup`](https://github.com/scinfu/SwiftSoup) (`>= 2.7.5`, MIT) — HTML parsing & EPUB sanitization
  - [`ZIPFoundation`](https://github.com/weichsel/ZIPFoundation) (`>= 0.9.19`, MIT) — `.epub` reading & `.bk.zip` archives

---

## Getting Started (macOS)

### Prerequisites
- **macOS** 14.5+ / 15+
- **Xcode** 16.4+ (iOS 17.0+ SDK, Swift 5.10)
- **XcodeGen** (`brew install xcodegen`)

### Clone & Generate Project

```bash
# 1. Clone the repository
git clone https://github.com/P-Pagi/kotatsu-redo-ios.git
cd kotatsu-redo-ios

# 2. Resolve Swift Package dependencies
swift package resolve

# 3. Generate Kotatsu.xcodeproj from project.yml
xcodegen generate

# 4. Open in Xcode
open Kotatsu.xcodeproj
```

### One-Command Full Validation (macOS)

[`scripts/validate_macos.sh`](scripts/validate_macos.sh) runs toolchain checks, plist/entitlement/privacy manifest linting, `swift package resolve`, SPM XCTests on an eligible iOS Simulator, `xcodegen generate`, `KotatsuWidgets` build, and `KotatsuApp` build:

```bash
chmod +x scripts/validate_macos.sh
./scripts/validate_macos.sh
```

Logs and `.xcresult` bundles are written to `build_logs/`.

---

## Testing & Continuous Integration

### Test Suites
- **Swift Package Unit & Integration Tests** (`Package.swift`):
  - `KotatsuCoreTests`
  - `KotatsuDatabaseTests`
  - `KotatsuNetworkTests`
  - `KotatsuParsersTests` (includes `ShinigamiParserTests`)
  - `KotatsuFeaturesTests`
- **UI Tests** (`project.yml`):
  - `KotatsuUITests` (`6` deterministic tests covering launch, tab navigation, Discover, Library, Search, and Settings)

### Optional Live Source Validation
Live network tests are **disabled by default** in CI (`XCTSkipUnless(KOTATSU_RUN_LIVE_TESTS == "1")`) so `push` and `pull_request` runs remain deterministic. To run the optional live `ShinigamiParser` test locally on macOS (before `xcodegen generate` so `Kotatsu-Package` scheme resolves cleanly):

```bash
TEST_RUNNER_KOTATSU_RUN_LIVE_TESTS=1 xcodebuild \
  -scheme Kotatsu-Package \
  -destination "platform=iOS Simulator,name=iPhone 16" \
  -only-testing:KotatsuParsersTests/ShinigamiParserTests/testOptionalLiveShinigamiSearchAndDetails \
  test
```

### GitHub Actions CI
[`.github/workflows/ios-ci.yml`](.github/workflows/ios-ci.yml) runs on `macos-15` with Xcode `16.4`:
1. Plist, entitlements, and `PrivacyInfo.xcprivacy` linting (`plutil -lint`).
2. `swift package resolve` & full SPM `xcodebuild -scheme Kotatsu-Package test`.
3. Optional live Shinigami validation on manual `workflow_dispatch` when `run_live_tests: true` (executed prior to `xcodegen generate`).
4. `xcodegen generate`, `KotatsuWidgets` build, `KotatsuApp` build, and `KotatsuUITests` execution (`CODE_SIGNING_ALLOWED=NO`).

---

## Roadmap

- [x] **Phase 0–1**: Architecture validation, 8-module SPM structure, GRDB `MangaDatabase` & `CommunityDatabase`
- [x] **Phase 2–3**: Source management, `JavaScriptParserEngine`, `HTTPClient`, discovery, cross-source search, manga details
- [x] **Phase 4–5**: Reading engine, library, categories, bookmarks, background downloads, offline integrity
- [x] **Phase 6**: Advanced zoom, tap zones, Core Image filters, Scribble-to-Erase, 24 reader preferences, EPUB TextKit 2 reader, native AVFoundation TTS
- [x] **Phase 7**: SSRF/redirect hardening, DB migration `v8`, `.bk.zip` v2 backup completion, Privacy Manifests, GitHub Actions CI
- [x] **Phase 8.0–8.4**: `KotatsuUITests`, E2E validation, `ShinigamiParser` port, and live API + image validation (`49098244940`)
- [ ] **Manual Live GUI & Stress QA**: Interactive live browsing, 65-page reader walkthrough, multi-manga/multi-chapter pagination
- [ ] **Physical iPhone QA & Distribution**: On-device testing, code signing, App Group verification, TestFlight provisioning

---

## Acknowledgements & License

- **Upstream Reference**: Inspired by [Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo) (licensed under **GPL-3.0**). No Android Java/Kotlin source files are compiled into this repository.
- **License & Third-Party Notices**: See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for Swift Package Manager dependency licenses (`GRDB.swift`, `SwiftSoup`, `ZIPFoundation`), Apple system frameworks, and the repository's root license notice (pending explicit project-owner confirmation between clean-room licensing and GPL-3.0 inheritance).

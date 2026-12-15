<div align="center">

<img src="KotatsuApp/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="96" height="96" alt="Kotatsu Redo iOS Icon" style="border-radius: 22px;" />

# Kotatsu Redo iOS *(Unofficial)*

**An unofficial, native iOS manga, webtoon & novel reader built with Swift 5.10, SwiftUI, UIKit, and GRDB.swift.**

[![Unofficial](https://img.shields.io/badge/Project-Unofficial%20iOS%20Port-F97316?style=for-the-badge)](#disclaimer)
[![Platform](https://img.shields.io/badge/iOS-17.0%2B-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![Swift](https://img.shields.io/badge/Swift-5.10-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![Xcode](https://img.shields.io/badge/Xcode-16.4%2B-147EFB?style=for-the-badge&logo=xcode&logoColor=white)](https://developer.apple.com/xcode/)

[![iOS CI (macOS)](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-ci.yml/badge.svg)](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-ci.yml)
[![Sideload IPA](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-device-sideload.yml/badge.svg)](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-device-sideload.yml)
[![Notices](https://img.shields.io/badge/Third--Party-Notices-64748B)](THIRD_PARTY_NOTICES.md)

<p>
  <a href="#highlights">Highlights</a> •
  <a href="#sideloading-on-iphone">Sideloading</a> •
  <a href="#architecture">Architecture</a> •
  <a href="#getting-started-macos">Build from Source</a> •
  <a href="#roadmap">Roadmap</a>
</p>

</div>

> [!NOTE]
> **Unofficial Community Port:** **Kotatsu Redo iOS** is an independent, unofficial native iOS recreation inspired by [Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo). It is **not** affiliated with, endorsed by, or maintained by the upstream Kotatsu / Kotatsu-Redo team.

---

## Highlights

<table>
  <tr>
    <td width="50%" valign="top">
      <h3>📚 Discovery & Indonesian Sources</h3>
      <ul>
        <li><strong>Native Parsers:</strong> <code>Shinigami</code>, <code>Komiku</code>, <code>Kiryuu</code>, and <code>MangaDex (ID)</code> alongside a <code>JavaScriptCore</code> parser engine and <code>SwiftSoup</code> HTML helpers.</li>
        <li><strong>Your Choice First:</strong> Fresh installs let you pick which sources to enable instead of auto-selecting one.</li>
        <li><strong>Custom Domains:</strong> Edit any source's domain directly in-app whenever a site migrates mirrors.</li>
        <li><strong>Cross-Source Search:</strong> Search across enabled sources with tag, status, and sort filters.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>📖 Manga & Webtoon Reader</h3>
      <ul>
        <li><strong>True Infinite Scroll:</strong> Webtoon mode seamlessly appends upcoming chapters below the current one without resetting scroll position.</li>
        <li><strong>UIKit Tap Zones & Auto-Scroll:</strong> Invisible left/center/right tap zones (scroll up, controls, scroll down), adjustable <code>0.5x–4.0x</code> auto-scroll, and <strong>Extra Dim</strong> night overlay.</li>
        <li><strong>Live Slider & Progress Ring:</strong> Smooth continuous page slider and animated <code>0%–100%</code> image loading indicator.</li>
        <li><strong>Filters & Scribble-to-Erase:</strong> Core Image filters, 24 per-manga/global preferences, and non-destructive erase masks.</li>
      </ul>
    </td>
  </tr>
  <tr>
    <td width="50%" valign="top">
      <h3>🎧 EPUB Novel Reader & TTS</h3>
      <ul>
        <li><strong>EPUB 2 & 3 Engine:</strong> <code>ZIPFoundation</code> archive reader with OPF spine ordering, NCX/Nav TOC, and inline images.</li>
        <li><strong>Security Hardened:</strong> Protects against ZIP Slip, path traversal, ZIP bombs, and strips scripts/iframes.</li>
        <li><strong>TextKit 2 & Native TTS:</strong> Light/Dark/Sepia themes, highlights, and <code>AVSpeechSynthesizer</code> narration with background audio.</li>
      </ul>
    </td>
    <td width="50%" valign="top">
      <h3>🔔 Library, Updates & Backups</h3>
      <ul>
        <li><strong>Smart Library:</strong> Categories, quick filters (<code>All</code>, <code>New Chapters</code>, <code>Downloaded</code>, <code>Unread</code>), and per-chapter download/mark-read actions.</li>
        <li><strong>Chapter Update Alerts:</strong> Background refresh (<code>BGAppRefreshTask</code>), local notifications, <code>+N</code> badges, and a Recent Updates log.</li>
        <li><strong>Offline & Backups:</strong> Background <code>URLSession</code> downloads and transactional <code>.bk.zip</code> v2 backup & restore.</li>
      </ul>
    </td>
  </tr>
</table>

---

## Sideloading on iPhone

No Mac or paid Apple Developer account? You can install the unsigned `arm64` IPA built by GitHub Actions using **AltStore / AltServer**:

1. Open the latest successful [**iOS Device Sideload IPA (Unsigned)**](https://github.com/P-Pagi/kotatsu-redo-ios/actions/workflows/ios-device-sideload.yml) workflow run.
2. Download the **`Kotatsu-sideload-unsigned-ipa`** artifact and extract `Kotatsu-sideload-unsigned.ipa`.
3. Sideload it onto your iPhone with **AltServer / AltStore** *(signed automatically with your Personal Team; 7-day refresh applies)*.

> [!TIP]
> The sideload target ([`project-sideload.yml`](project-sideload.yml)) intentionally omits `KotatsuWidgets` and App Group entitlements so it installs cleanly with a free Apple Account, falling back safely to `UserDefaults.standard` and Application Support storage.

---

## Verification Status

| Check | Status | Details |
| :--- | :---: | :--- |
| **Main iOS CI** | **PASS** | [`49429521512`](https://github.com/P-Pagi/kotatsu-redo-ios/actions/runs/49429521512) — Plist/Privacy lint, SPM XCTests, XcodeGen, `KotatsuWidgets`, `KotatsuApp` |
| **Sideload IPA Build** | **PASS** | [`49431153644`](https://github.com/P-Pagi/kotatsu-redo-ios/actions/runs/49431153644) — Unsigned `arm64` IPA (`6,204,838` bytes) |
| **Live Shinigami E2E** | **PASS** | [`49118100826`](https://github.com/P-Pagi/kotatsu-redo-ios/actions/runs/49118100826) — `110` deterministic + `1` live E2E test (`111/111`) |
| **TestFlight / App Store** | **Pending** | Requires paid Apple Developer Program provisioning |

---

## Architecture

An acyclic **8-module Swift Package Manager** workspace powering `KotatsuApp` and `KotatsuWidgets`:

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

<details>
<summary><strong>Module & Screen Breakdown</strong> (click to expand)</summary>

| Target | Type | Responsibility |
| :--- | :--- | :--- |
| `KotatsuCore` | SPM Library | Domain models, `AppSettings`, `AppLogger`, `AppError`, deep-link routing |
| `KotatsuDatabase` | SPM Library | `MangaDatabase` (`v1`–`v8`), `CommunityDatabase`, GRDB records, `TracksStore` |
| `KotatsuNetwork` | SPM Library | `URLSessionHTTPClient` (progress tracking), `ImageLoaderActor`, `ParserURLSecurityValidator`, DoH |
| `KotatsuStorage` | SPM Library | `DownloadManagerActor`, `BackgroundDownloadCoordinator`, `OfflineStorageManager` |
| `KotatsuParsers` | SPM Library | `JavaScriptParserEngine`, `SwiftSoup`, `ShinigamiParser`, `KomikuParser`, `KiryuuParser`, `MangaDexParser` |
| `KotatsuReader` | SPM Library | `ReaderViewModel`, `PagePreloader`, `ReadingProgressManager`, `ImageFilterPipeline`, `EPUBEngine`, `NovelSpeechEngine` |
| `KotatsuIntegrations` | SPM Library | `.bk.zip` v2 `BackupService` export & atomic restore |
| `KotatsuFeatures` | SPM Library | SwiftUI views, view models, `AppContainer`, `AppRouter`, `ChapterUpdateChecker` |
| `KotatsuApp` | iOS App | `@main` entry point, `AppDelegate`, `BGAppRefreshTask`, `PrivacyInfo.xcprivacy` |
| `KotatsuWidgets` | App Extension | WidgetKit extension sharing `group.io.github.kotatsuredo.kotatsu` |

</details>

---

## Getting Started (macOS)

**Prerequisites:** macOS 14.5+, Xcode 16.4+ (iOS 17.0+ SDK, Swift 5.10), [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)

```bash
git clone https://github.com/P-Pagi/kotatsu-redo-ios.git
cd kotatsu-redo-ios
swift package resolve
xcodegen generate
open Kotatsu.xcodeproj
```

Or run the full validation script (lint, SPM XCTests, XcodeGen, `KotatsuWidgets`, `KotatsuApp`):

```bash
chmod +x scripts/validate_macos.sh
./scripts/validate_macos.sh
```

<details>
<summary><strong>Dependencies</strong></summary>

- [`GRDB.swift`](https://github.com/groue/GRDB.swift) (`>= 6.29.3`, MIT) — SQLite persistence & migrations
- [`SwiftSoup`](https://github.com/scinfu/SwiftSoup) (`>= 2.7.5`, MIT) — HTML parsing & EPUB sanitization
- [`ZIPFoundation`](https://github.com/weichsel/ZIPFoundation) (`>= 0.9.19`, MIT) — `.epub` reading & `.bk.zip` archives

</details>

---

## Roadmap

- [x] **Core Architecture & Persistence** — 8-module SPM structure, GRDB `MangaDatabase` (`v1`–`v8`) & `CommunityDatabase`
- [x] **Sources & Discovery** — Source onboarding picker, `ShinigamiParser`, `KomikuParser`, `KiryuuParser`, `MangaDexParser`, custom domain editor, cross-source search
- [x] **Manga & Webtoon Reader** — LTR/RTL/Vertical/Webtoon multi-chapter infinite scroll, UIKit tap zones, live slider, percentage image loader, auto-scroll speed, extra dim, filters, Scribble-to-Erase
- [x] **EPUB & Native TTS** — EPUB 2/3 TextKit 2 reader with themes, highlights, and `AVSpeechSynthesizer` narration
- [x] **Library, Updates & Backups** — Categories, quick filters, per-chapter actions, background downloads, chapter update alerts, `.bk.zip` v2 backup/restore, unsigned `arm64` sideload IPA
- [x] **Security & Privacy** — SSRF/redirect validation (`ParserURLSecurityValidator`) and `PrivacyInfo.xcprivacy` manifests
- [ ] **Paid Code Signing & TestFlight** — Apple Developer Program provisioning, WidgetKit App Group signing, and TestFlight distribution

---

## Disclaimer & License

- **Unofficial Port:** Inspired by [Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo) (GPL-3.0). No Android Java/Kotlin code is compiled into this repository.
- **Third-Party Notices:** See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for dependency licenses and Apple system framework notices.

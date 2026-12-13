# Kotatsu Redo iOS

A native iOS manga & novel reader inspired by [Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo), built with Swift 5.10, SwiftUI, UIKit, GRDB.swift, and Swift Package Manager targeting **iOS 17.0+**.

> **Status**: Architecture, core modules, reader engine, EPUB/TTS, security hardening, and privacy manifests are implemented. Compilation, XCTest execution, and runtime verification require macOS + Xcode 16+ (see [scripts/validate_macos.sh](scripts/validate_macos.sh) and [.github/workflows/ios-ci.yml](.github/workflows/ios-ci.yml)).

---

## Architecture & Modules

| Module | Responsibility |
| :--- | :--- |
| `KotatsuCore` | Domain models, settings, logging, navigation routes, deep-link parser |
| `KotatsuDatabase` | GRDB.swift SQLite persistence (`MangaDatabase` v1–v8, `CommunityDatabase`), stores, integrity checks |
| `KotatsuNetwork` | `HTTPClient`, `ImageLoader`, `ImageDownsampler`, SSRF/DNS/redirect validation (`ParserURLSecurityValidator`) |
| `KotatsuStorage` | `DownloadManagerActor`, `BackgroundDownloadCoordinator`, `OfflineStorageManager`, `LocalStorageManager` |
| `KotatsuParsers` | `JavaScriptParserEngine`, `SwiftSoup` HTML extraction, source registry, discovery, search, details |
| `KotatsuReader` | Reading engine (LTR/RTL/Vertical/Webtoon/Double-page), zoom, tap zones, Core Image filters, scribble-to-erase, EPUB (TextKit 2), AVFoundation TTS |
| `KotatsuIntegrations` | `.bk.zip` v2 backup & atomic restore (`BackupService`) |
| `KotatsuFeatures` | SwiftUI views, view models, `AppContainer`, `AppRouter`, design system |
| `KotatsuApp` | iOS application entry point, `AppDelegate` background URLSession bridge, entitlements, `PrivacyInfo.xcprivacy` |
| `KotatsuWidgets` | WidgetKit extension sharing App Group `group.io.github.kotatsuredo.kotatsu` |

---

## Requirements (macOS Build & CI)

- **macOS**: 14.5+ / 15+
- **Xcode**: 16.0+ (Swift 5.10, iOS 17.0+ SDK)
- **XcodeGen**: `brew install xcodegen`

---

## Quick Start on macOS

```bash
# Resolve SPM dependencies
swift package resolve

# Run full validation (lint, SPM tests, XcodeGen, KotatsuWidgets & KotatsuApp builds)
chmod +x scripts/validate_macos.sh
./scripts/validate_macos.sh
```

---

## Third-Party Notices & License

See [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) for Swift Package Manager dependency licenses (`GRDB.swift`, `SwiftSoup`, `ZIPFoundation`) and upstream `Kotatsu-Redo` (GPL-3.0) attribution.

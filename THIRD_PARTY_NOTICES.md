# Third-Party Notices & Attribution

This document lists the third-party Swift Package Manager dependencies declared in `Package.swift` and the upstream reference project attribution for **Kotatsu Redo iOS**.

> **Root Project License Notice**: The upstream Android reference project ([Kotatsu-Redo/Kotatsu-Redo](https://github.com/Kotatsu-Redo/Kotatsu-Redo)) is licensed under **GNU General Public License v3.0 (GPL-3.0)**. The root `LICENSE` file for this iOS repository is pending explicit project-owner confirmation regarding clean-room licensing vs. GPL-3.0 inheritance.

---

## 1. Upstream Reference Project

- **Name**: Kotatsu-Redo (Android)
- **URL**: https://github.com/Kotatsu-Redo/Kotatsu-Redo
- **License**: GPL-3.0
- **Scope**: Conceptual architecture, database schema design, `.bk.zip` backup structure, reader modes, and feature parity reference. No Android Java/Kotlin source files are compiled into this iOS project.

---

## 2. Swift Package Dependencies (`Package.swift`)

### GRDB.swift
- **Repository**: https://github.com/groue/GRDB.swift
- **Version Requirement**: `from: "6.29.3"`
- **Declared License**: MIT License
- **Usage**: Local SQLite persistence (`MangaDatabase`, `CommunityDatabase`, migrations `v1`–`v8`, store implementations).

### SwiftSoup
- **Repository**: https://github.com/scinfu/SwiftSoup
- **Version Requirement**: `from: "2.7.5"`
- **Declared License**: MIT License
- **Usage**: HTML parsing and CSS selector extraction for manga sources (`KotatsuParsers`) and HTML sanitization for EPUB chapters (`KotatsuReader`).

### ZIPFoundation
- **Repository**: https://github.com/weichsel/ZIPFoundation
- **Version Requirement**: `from: "0.9.19"`
- **Declared License**: MIT License
- **Usage**: Reading and writing `.bk.zip` backup archives (`KotatsuStorage` / `BackupService`) and reading `.epub` archives (`KotatsuReader` / `EPUBArchiveReader`).

---

## 3. System Frameworks

This project links standard Apple iOS SDK frameworks (`SwiftUI`, `UIKit`, `Foundation`, `AVFoundation`, `CoreImage`, `JavaScriptCore`, `WidgetKit`, `UniformTypeIdentifiers`, `CryptoKit`, `Network`, `OSLog`). No proprietary analytics, advertising, or crash-reporting SDKs are embedded.

---

## 4. Verification Note

Because this repository is currently developed on Windows without `swift package resolve` or `Package.resolved`, exact resolved commit hashes and transitive dependency license texts must be verified on macOS after running `swift package resolve`.

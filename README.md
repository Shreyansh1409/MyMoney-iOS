<p align="center"><img src="docs/app-icon.png" width="128" alt="MyMoney app icon"></p>

<h1 align="center">MyMoney</h1>
<p align="center">A private, offline-first personal finance app for iPhone, iPad and Mac, built with SwiftUI.</p>

---

## What it does

| | |
|---|---|
| **Balance you can trust** | The bank rule: *balance = balance confirmed at a moment + money in − money out dated after it*. New entries move it at once; backdated entries and older statements can't corrupt it. An in-app "How the numbers work" screen shows the live sum. |
| **Wallet** | Every account as a card in an Apple Wallet–style stack (main bank, cash, Revolut…). Tap a card to bring it forward with its own balance, entries, and quick actions; *Move money* between cards without counting it as spending. Cards tilt with the phone. |
| **10-second logging** | Floating **+** opens a calculator-style keypad with a **− Expense / + Income** switch, category chips (including your own) and Undo. |
| **One-tap shortcuts** | App Shortcuts for *Add expense*, *Add income* and *Log purchase*: available in Spotlight, Siri, the Action button, Control Center and the Home Screen with no setup. |
| **Apple Pay auto-capture** | An App Intent ("Log *Amount* at *Merchant*") that a Wallet *Transaction* automation in Shortcuts runs after every contactless payment. No bank login. |
| **Bank statement import** | PDF (PDFKit text, Vision OCR fallback, password-protected files) and CSV (Sparkasse CSV-CAMT, Revolut, generic). Review screen with duplicate detection, bill matching and automatic account balance from the statement. |
| **Bills** | Monthly and yearly bills, due-date chips, overdue alerts, local notifications, mark-as-paid with a check animation. |
| **Budgets** | Monthly limit per category with **rollover** of leftovers (or overspending) into next month. |
| **Savings goals** | Goal cards with progress rings and "save X a month to reach it by…". |
| **Sync without accounts** | Save / load to a folder in iCloud Drive with conflict detection and Undo. Works across iPhone, iPad and Mac. |
| **Privacy** | Data stays on the device as JSON. No analytics, no server, no sign-up. Hide-amounts mode for public places. |

## Design

A small design system (`DesignSystem.swift`, documented in [docs/DESIGN.md](docs/DESIGN.md)):

- **Signature shape:** the ring from the app icon is reused for budgets, bills paid and goals.
- **Semantic colour:** mint = money in / paid, violet = savings, amber = due soon, red = overdue only.
- **Type:** SF Rounded with monospaced digits for every amount; section headers above cards.
- **Motion:** shared spring tokens, staggered entrances, animated mesh-gradient hero, 3D tilt from device motion, confetti on milestones, Liquid Glass on iOS 26. All respect Reduce Motion.

<p align="center"><img src="docs/icon-concepts.png" width="720" alt="Icon concepts explored before choosing the ring"></p>

## Architecture

```
MyMoney/
├── PocketbookApp.swift      App entry, shared store
├── Models.swift             Codable data model (transactions, bills, goals, budgets)
├── Store.swift              All app logic: balance, bills, budgets, reminders, import, undo
├── BackupManager.swift      iCloud Drive save/load with conflict detection
├── StatementImport.swift    PDF parser (PDFKit + Vision OCR) and review screen
├── CSVImport.swift          CSV parser (column detection, quoting, encodings)
├── Capture.swift            App Intent for Apple Pay automation + setup guide
├── Shortcuts.swift          App Shortcuts: Add expense / Add income / Log purchase
├── QuickAdd.swift           Keypad entry sheet
├── Budgets.swift            Category budgets with rollover
├── DesignSystem.swift       Tokens and building blocks
├── Components.swift         Cards, rows, hero, rings
├── Effects.swift            Mesh gradient, motion tilt, confetti, launch animation
└── *View.swift              Home, Bills, Spending, Savings, Settings, forms
```

**Decisions worth noting**

- **Plain JSON file instead of SwiftData + CloudKit.** CloudKit-backed SwiftData can't enforce unique records, requires every field to be optional and can't share data, so a single atomic JSON file plus explicit iCloud Drive sync is simpler and fully predictable for a personal ledger.
- **Statement parsing is heuristic but testable.** Dates in five formats, German / Indian / international number formats, CR/DR and S/H markers, running-balance deltas, and a document-level rule for banks that print debits with "−" and credits unsigned.
- **Main-actor store, background parsing.** UI state lives on the main actor; PDF/OCR/CSV parsing runs in detached tasks on `nonisolated` types.

## Running it

Requirements: Xcode 15 or newer, iOS 17+.

1. In Xcode create a new iOS **App** project (SwiftUI), delete the generated `ContentView.swift` and app file.
2. Drag the files from `MyMoney/` into the project and set the minimum deployment target to iOS 17.
3. Choose your team under Signing & Capabilities and run on a device or simulator.

`web/prototype.html` is the first browser prototype the native app grew out of.

## Status

Personal project built for my own use. Not on the App Store.

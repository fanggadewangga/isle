<div align="center">

# 🏝️ Isle

**Your Mac's notch, evolved — modular Dynamic Island & all-in-one utility suite powered by SwiftUI and Rust.**

[![macOS 14+](https://img.shields.io/badge/macOS-14%2B%20(Sonoma%20%2F%20Sequoia)-000000?style=flat-square&logo=apple&logoColor=white)](https://github.com/fanggadewangga/isle)
[![Swift 6](https://img.shields.io/badge/Swift-6%20%2F%20SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![Rust](https://img.shields.io/badge/Rust-Core%20Engine-DEA584?style=flat-square&logo=rust&logoColor=black)](https://www.rust-lang.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue?style=flat-square)](LICENSE-MIT)
[![CI](https://github.com/fanggadewangga/isle/actions/workflows/ci.yml/badge.svg)](https://github.com/fanggadewangga/isle/actions/workflows/ci.yml)

</div>

---

## ✨ Why Isle?

Instead of running 6+ separate menu bar apps (for Dynamic Island, clipboard history, file shelf, system HUD, app cleaner, and keep-awake), **Isle** unifies them into a single **opt-in, zero-load, local-first** native macOS application:

- **120Hz Native SwiftUI + AppKit Shell** — silky *ProMotion* spring physics anchored directly to your MacBook notch (or a floating pill on non-notched/external displays), without any WebView overhead.
- **Rust Static Core (`isle-core`)** — memory-safe, zero-IPC static library handling SQLite FTS5 clipboard history, parallel safe cache/app-leftover scanning, and URL tracking parameter stripping.
- **Opt-In Zero-Load Modules** — disabled modules never start listeners, consume **0% CPU / 0 extra RAM**, and never request macOS TCC permissions until enabled.
- **100% Local & Private** — zero telemetry, zero cloud accounts, `0600` owner-only local storage, and automatic password-manager exclusion.

```text
                       ╭──────────────────────────────╮
                       │  🎵 Now Playing    🔋 92%    │  ◄── Compact Pill @ Notch
                       ╰──────────────────────────────╯
                                      │ hover / click
           ╭──────────────────────────┴──────────────────────────╮
           │  [Media]  [Shelf]  [Clipboard]  [Cleaner]  [Monitor]│
           ├─────────────────────────────────────────────────────┤
           │  ♫  Lofi Beats — Study Mix        ⏮   ⏯   ⏭        │
           │  ━━━━━━━━━━━━━━●─────────  2:14 / 3:42              │
           ├─────────────────────────────────────────────────────┤
           │  📂 Drop files here for Shelf / AirDrop             │
           ╰─────────────────────────────────────────────────────╯
```

---

## 🏗️ Hybrid Architecture (SwiftUI + Rust Static Core)

```mermaid
flowchart TB
    subgraph UI["Native macOS Presentation (SwiftUI + AppKit)"]
        ISLAND["IslandPanel (Non-Activating NSPanel @ Notch)"]
        MENU["Menu Bar Status Item"]
        PREF["Modular Settings"]
    end

    subgraph HOST["IsleCore (Swift Modular Host)"]
        REG["ModuleRegistry (Opt-In start/stop)"]
        BUS["IslandEventBus (HUD > LiveActivity > Media)"]
        PERM["PermissionGate (Just-In-Time TCC)"]
    end

    subgraph RUST["libisle_core.a (Rust Static Library via C-FFI)"]
        CLIP["Clipboard Engine (SQLite WAL + FTS5 + Dedup)"]
        CLEAN["Safe Cleaner Scanner (Allowlist + Anti-Symlink)"]
        URL["CleanURL Engine (Strip UTM / Tracking Params)"]
    end

    UI <--> HOST
    REG --> BUS
    PERM -.-> REG
    HOST <-->|Zero-IPC C-FFI| RUST
```

### Event Priority Flow (Dynamic Island State Machine)

```mermaid
stateDiagram-v2
    [*] --> Collapsed
    Collapsed --> Compact: Media / Live Activity active
    Compact --> Expanded: Hover or Click notch
    Collapsed --> Expanded: Hover or Drag file onto notch
    Compact --> HUD: Volume / Brightness changed
    Expanded --> HUD: Volume / Brightness changed
    HUD --> Compact: Auto-dismiss (1.5s)
    Expanded --> Compact: Mouse exits / Esc
```

---

## 🧩 Modular Feature Roadmap

| Module | Status | Description | Permissions Required |
| --- | --- | --- | --- |
| **Dynamic Island Shell** | ✅ Ready | Notch geometry + non-notched floating pill, non-activating `NSPanel`, 120Hz spring | None |
| **Now Playing + Volume HUD** | ✅ Ready | Apple Music / Spotify playback controls & integrated volume slider HUD | Automation (opt-in) |
| **File Shelf & AirDrop** | ✅ Ready | Drag-and-drop file staging tray onto the notch + 1-click AirDrop | None |
| **Clipboard + CleanURL** | ✅ Ready | Local SQLite FTS5 history, search, concealed-type filter, strip `utm_*`/`fbclid` | None (click to copy) |
| **Safe App & Cache Cleaner** | ✅ Ready | Scans user app leftovers & safe caches (Rust allowlist + Trash-only) | None (user dir only) |
| **System Monitor, KeepAwake & Color Picker** | ✅ Ready | Live CPU load, Mach RAM usage, IOKit battery, `IOPMAssertion` Keep Awake, `NSColorSampler` | None |

---

## 🚀 Quick Start & Regression Commands

### Prerequisites
- macOS 14+ (Sonoma / Sequoia)
- Xcode Command Line Tools (`swift 6+`)
- Rust toolchain (`rustup`, `cargo 1.80+`)

### Build, Test & Regression
```bash
# 1. Run ALL regression checks (Rust fmt/clippy/tests + Swift tests + E2E self-test)
make regression

# 2. Run individual layers
make test-rust      # cargo fmt --check, clippy -D warnings, cargo test
make test-swift     # build libisle_core.a + swift test
make test-e2e       # compiled binary end-to-end self-test

# 3. Build macOS app bundle (build/Isle.app)
make app
```

### Clean Uninstall
```bash
./Tools/uninstall.sh
```

---

## 🔒 Security & Privacy
- **Owner-only storage:** Database and config files are created with `0600` permissions inside `0700` directories.
- **Safe-by-design cleaner:** Never touches `/System` or `/Library`, strictly rejects symlinks (`symlink_metadata`), and moves items to Trash instead of silent `rm -rf`.
- **Zero telemetry:** No analytics, no crash reporters, no background network calls.

## 📄 License
Licensed under the [MIT License](LICENSE-MIT).

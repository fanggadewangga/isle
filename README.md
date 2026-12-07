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
| **Dynamic Feature Store & Full Settings** | ✅ Ready | Vorssaint-style Install/Uninstall zero-load Feature Store, 4 Starter Bundles, and full detail Settings window | None |
| **Homebrew Manager** | ✅ Ready | Inspect installed formulae/casks, check outdated packages, 1-click upgrade, uninstall & `brew cleanup` | None |
| **Environment Variables Manager** | ✅ Ready | Safely manage `~/.zshrc`, `~/.zshenv`, or project `.env` files with secret masking, managed blocks & `.isle.bak` | None |
| **Port Manager & Kill Process** | ✅ Ready | Inspect active TCP listening ports (`lsof`) & processes, terminate/force-kill stuck servers in 1 click | None |
| **Copy Text from Screen (OCR) & QR** | ✅ Ready | Extract text or QR codes from any screen region locally using Apple `Vision.framework` | Screen Recording (native) |
| **Timer, Stopwatch & Downloads** | ✅ Ready | Focus Pomodoro timers & live stopwatch in the Dynamic Island + recent `~/Downloads` tray | None |
| **Sound Tools (Output Switcher & Mic Mute)** | ✅ Ready | 1-click CoreAudio speaker/AirPods switcher and global microphone mute with HUD feedback | None |
| **Window Layout Snapping** | ✅ Ready | Snap active windows to Left/Right/Top/Bottom Half, Maximize, or Center 80% via Accessibility | Accessibility (just-in-time) |
| **Camera Mirror & Network/USB Monitor** | ✅ Ready | Floating AVFoundation mirror (zero load on close), live RX/TX network throughput & USB devices | Camera (just-in-time) |
| **Quit Apps, Scratchpad, Plain Text & Disks** | ✅ Ready | Review & quit running apps, `0600` scratchpad, strip clipboard formatting, and disk volume monitor | None |
| **Dynamic Island Shell (Liquid Glass)** | ✅ Ready | Notch-safe split-wing `NotchShape`, hover-to-expand, outside floating shortcut satellites, lightweight Liquid Glass | None |
| **Reactive Volume & Brightness HUD** | ✅ Ready | Real-time CoreAudio HAL volume/mute + `DisplayServices` brightness sliders synced with keyboard keys | None |
| **Now Playing** | ✅ Ready | Apple Music / Spotify playback controls & compact pill track status | Automation (opt-in) |
| **Quick Control Shortcuts** | ✅ Ready | 1-click Do Not Disturb (Focus), Dark/Light Mode, Lock Screen, Screenshot to Clipboard, Color Picker | Optional (Shortcuts/Automation) |
| **Fan Controller (Left / Right / Auto)** | ✅ Ready | Direct IOKit `AppleSMC` telemetry + independent Left & Right manual RPM / Auto + 88°C thermal fail-safe | Admin prompt for manual write |
| **Keyboard Clean Mode** | ✅ Ready | `CGEventTap` keyboard lock to safely wipe laptop, with Unlock button, 5× `Esc` fail-safe, and auto-unlock timer | Accessibility (just-in-time) |
| **File Shelf & AirDrop** | ✅ Ready | Drag-and-drop file staging tray onto the notch + 1-click AirDrop | None |
| **Clipboard + CleanURL** | ✅ Ready | Local SQLite FTS5 history, search, concealed-type filter, strip `utm_*`/`fbclid` | None (click to copy) |
| **Safe App & Cache Cleaner** | ✅ Ready | Scans user app leftovers & safe caches (Rust allowlist + Trash-only) | None (user dir only) |
| **System Monitor & KeepAwake** | ✅ Ready | Live CPU load & SoC temp, Mach RAM usage, IOKit battery, `IOPMAssertion` Keep Awake | None |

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

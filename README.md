<div align="center">

<img src="assets/navi_fairy.png" alt="TodoNavi" width="96" />

# TodoNavi

**An offline-first Windows and macOS productivity desktop app with a shared Liquid Glass interface and task logic, platform-native windows, widgets or floating panels, sound cues, and an optional Navi AI planning companion.**

**English** · [简体中文](README.zh-CN.md)

<br />

<img src="docs/screenshots/todonavi-today-dark.png" alt="TodoNavi Today View — Dark Liquid Glass & Frosted Workspace" width="100%" />

</div>

> **Unofficial Fork Notice**: **TodoNavi** is a personal secondary-development fork of [2HIK4/Todorbit](https://github.com/2HIK4/Todorbit) (original creator: [Hussam Alkhatib](https://2hik4.github.io/), MIT License). It stays **offline-first** with full SQLite **Schema 22** compatibility for the native Windows desktop widget, keeps the AI assistant **optional and disabled by default**, and disables automatic upstream self-updates.

---

## Screenshots

### ✨ Navi AI Assistant — Frosted Change Drafts & Persistent Fairy Choreography
<img src="docs/screenshots/todonavi-navi-ai-dark.png" alt="TodoNavi Navi AI Assistant with Frosted Change Draft Card" width="100%" />

### 🗓️ Warm Tabletop Light — Calendar Multi-Day Spanning Bars & Liquid Glass Controls
<img src="docs/screenshots/todonavi-calendar-light.png" alt="TodoNavi Calendar Month View in Warm Tabletop Light" width="100%" />

---

## Highlights & What's New in TodoNavi

### ✨ Navi AI Planning Companion (Optional, Default-Off)
- **Bilingual Persona & Persistent Fairy Choreography**: Navi perches beside the sidebar brand mark, glides into a 3D depth-sorted orbit around the chat composer when you open AI Assistant, dances beside replies while streaming, and returns home when you leave.
- **Read-Only Schedule Grounding**: Inspects real local tasks, events, work sessions, categories, projects, and configured availability before answering—never invents dates or stats.
- **Smart Slot Finding & Session Drafting**: Finds upcoming non-overlapping free slots (`find_free_slots`, rounded up cleanly to 5-minute boundaries) and drafts planned work sessions (`draft_schedule_session`), including chaining a newly drafted task (`$temp_ref`) and its session in a single batch with calendar and intra-batch overlap warnings.
- **Safe Draft-and-Confirm Writes + Full Undo**: Every write goes through an immutable, SHA-256 hash-bound frosted glass preview card with per-item checkboxes, staleness checks (`updatedAt`), single-click explicit confirmation (including danger-styled Trash confirmations), an animated success check badge, and reversible operation-log **Undo**.
- **Privacy & Security First**: Supports OpenAI-compatible / DeepSeek endpoints via your own API key stored in Windows Credential Manager (`flutter_secure_storage`), sends zero data when disabled or locked, and wraps user task content in `untrusted_user_content` fences against prompt injection.

### 🪟 Liquid Glass UI & Native Windows 11 Experience
- **Apple-Inspired Liquid Glass Controls**: Translucent rim-lit buttons, water-droplet / metaball exuding popovers & menus, continuous gliding sidebar selection pill, and directional view transitions.
- **Pre-Rasterized Frosted Workspace Background**: Bakes diffuse dual-source ambient light into a cached `320×200` offscreen texture per palette for zero per-frame blur overhead, with automatic solid-surface fallback in High Contrast mode.
- **Integrated Windows 11 Custom Chrome**: Extends the workspace seamlessly into the title bar via Win32 `WM_NCCALCSIZE` + child-window subclassing, preserving native drag, 8-edge resize, double-click maximize within monitor work areas, and **Windows 11 Snap Layouts** on maximize-button hover.
- **Bilingual Interface & Warm Themes**: Complete Simplified Chinese (`zh-CN`) and English (`en`) localization, warm Tabletop Light & Charcoal Dark default palettes, plus custom JSON theme import/export.

### 🔊 Native Win32 Sound System
- **Zero-Dependency Polyphonic Audio**: Built directly on Win32 `winmm` (`waveOut`) with 23 bundled 16-bit PCM `.wav` cues.
- **Restrained Sound Choreography**: High-frequency routine clicks stay quiet; audio cues are reserved for task completions, focus timers, direct Navi interactions, AI execution/undo/errors, and Settings preview, with master toggle and volume control.

### 📋 Core Offline-First Productivity (Inherited & Enhanced from Todorbit)
- **Separate Planning & Execution**: Track scheduled dates and deadlines independently from actual focus timers and work sessions.
- **Enhanced Calendar Views**: Day, week, and month views with single-bar multi-day spanning tasks, fixed events, work sessions, and previewable **Smart Reschedule**.
- **Full Life Organization**: Categories, projects, subtasks, recurring rules, habits, goals & milestones, reports, saved searches, archive & recoverable Trash.
- **Native Windows Desktop Widget**: Companion `.NET 10` widget (`TodoNaviWidget.exe`) for Quick Add, editing, completion, and calendar overview—runs independently even when the main window is closed.
- **Local Data Ownership**: SQLite local storage, managed backups, reviewed restore, and SQLite/JSON import & export.

---

## Windows and macOS support

One repository and branch contain both platform implementations. Clone the same source and build on the target operating system; no source edits or platform branch switching are required. The running app selects its native implementation automatically.

| Platform | Build entry point | Native integration |
| --- | --- | --- |
| Windows | `./tools/build-windows-release.ps1` | Existing Windows runner, Win32 audio and .NET desktop widget |
| macOS | `./tools/build-macos.sh` | AppKit windows/file panels, AVFoundation audio and NSPanel floating windows |

Both share the Flutter UI, task logic and SQLite schema 22. Each produces a separate application and has its own GitHub Actions checks. The Mac build was verified locally; the Windows build for these changes still needs verification on Windows or CI. Mac background system reminders remain unimplemented; see [platform differences](docs/MACOS.md).

Use backup export/restore to move tasks between operating systems. Automatic platform selection does not automatically synchronize data between computers.

## macOS desktop

A native macOS runner supports Command shortcuts, file panels and sound effects. Build with `./tools/build-macos.sh`; output: `build/macos/Build/Products/Release/TodoNavi.app`. Mac adds AppKit floating task/calendar panels, a menu bar entry, and live focus timing that continues after closing the main window. Background system reminders remain unavailable. See [macOS development and limitations](docs/MACOS.md).

## Building from Source (Windows x64)

### Prerequisites
- **Flutter SDK** (Windows desktop enabled, tested on Flutter 3.50+)
- **Visual Studio 2022** with *Desktop development with C++* workload
- **.NET 10 SDK** (for building the native `TodoNaviWidget.exe` companion)
- **Windows Developer Mode** enabled (required by Flutter plugin symlinks)

### Commands

```powershell
flutter pub get
flutter analyze
flutter test
./tools/build-windows-release.ps1
```

The standalone Release bundle is emitted to `build\windows\x64\runner\Release`. Keep the entire folder together (`TodoNavi.exe`, `TodoNaviWidget.exe`, DLLs, `data/`, and `LICENSE`).

---

## Data Profiles & Portability

- **Installed profile**: `%APPDATA%\TodoPilot\life_manager.sqlite`
- **Portable folder profile**: `%APPDATA%\TodoPilot\portable-<location-id>` (moving a portable folder creates a separate profile—export a backup from **Settings → Backups & Cloud** before moving).
- **Schema compatibility**: Remains strictly compatible with SQLite **Schema 22** and the native Windows desktop widget.
- **PIN lock note**: The optional PIN locks the UI and blocks AI tool execution while locked; it does not encrypt the underlying SQLite file.

---

## Documentation

- [AI Integration Architecture & Tool Map](docs/AI_INTEGRATION_MAP.md)
- [Development & Toolchain Setup](docs/DEVELOPMENT.md)
- [Architecture Overview](docs/ARCHITECTURE.md)
- [Theming & Design System](docs/THEMING.md)
- [Installation & Portable Usage](docs/INSTALLATION.md)
- [Testing Guide](docs/TESTING.md)
- [Development Progress Log](docs/PROGRESS.md)

---

## Credits & License

- **Upstream Project**: [2HIK4/Todorbit](https://github.com/2HIK4/Todorbit) — created by **[Hussam Alkhatib](https://2hik4.github.io/)** (Original concept, architecture, and core implementation).
- **License**: [MIT License](LICENSE). Third-party runtime and package notices are listed in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

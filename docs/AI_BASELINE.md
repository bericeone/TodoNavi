# Todorbit AI Fork Baseline (Phase 0)

- **Date**: 2026-11-26
- **Base upstream commit**: `ae41c76` (v1.0.18+19)
- **Active branch before AI work**: `feature/zh-localization-finish` (includes Simplified Chinese localization, `onetake` `tabletop` light + warm charcoal dark component theme, `Inter` + `GeistMono` OFL fonts, refined `expoOut` motion, native Windows widget theme sync, and removal of PayPal Support button).
- **Database schema**: `22` (frozen for AI v1; native widget accepts `4–22`).
- **Fork identity decision**: **Option A** (personal replacement Fork) — preserves `%APPDATA%\TodoPilot` and schema `22` for compatibility, disables background automatic updates against `2HIK4/Todorbit` (`SoftwareUpdateService.forkUpdatesDisabled = true`), preserves MIT license & creator attribution.
- **Default AI provider**: **DeepSeek** (`https://api.deepseek.com/v1`, `deepseek-chat` default, `deepseek-reasoner` supported) via OpenAI-compatible Chat Completions API.
- **Toolchain verified**:
  - Flutter `3.50.1` (`D:\flutter`, Dart `3.14.0`, Windows desktop enabled)
  - `.NET 10 SDK` + Visual Studio C++ Windows toolchain
  - Isolated development runner: `tools/ai-dev/isolated-profile.ps1`

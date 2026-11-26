# AI Fork Upstream Patch Registry

Every minimal mount-point edit to upstream Todorbit files is recorded here to keep future `upstream` merges clean.

| File | Purpose | Phase |
|---|---|---|
| `lib/data/software_update_service.dart` | Add `forkUpdatesDisabled = true` flag for unofficial Fork Option A | Phase 0 |
| `lib/main.dart` | Skip automatic background update checks against `2HIK4/Todorbit` when `forkUpdatesDisabled` is true | Phase 0 |
| `README.md` | Add unofficial Fork notice and offline-first + optional AI note | Phase 0 |
| `docs/DECISIONS.md` | Record optional AI, default-off, schema-22 freeze, and draft-confirm architecture | Phase 0 |
| `lib/features/settings/settings_hub_dialog.dart` | Mount `_SettingsPage.ai` (`AiSettingsPage`) and `openAi` shortcut in Settings Hub | Phase 1 (1.3, 1.5) |
| `lib/app/app_controller.dart` | Add `WorkspaceView.ai` enum value, `defaultSidebarOrder` entry, and `visibleTasks` case | Phase 1 (1.5) |
| `lib/features/shared/sidebar_items.dart` | Add bilingual label & icon for `WorkspaceView.ai` | Phase 1 (1.5) |
| `lib/features/workspace/workspace.dart` | Route `WorkspaceView.ai` to `AiChatPanel`, open AI Settings dialog, wrap workspace body in `NaviStageHost`, and mount `NaviHomePerch` | Phase 1–2A / Navi |
| `lib/features/calendar/calendar_view.dart` | Render multi-day spanning task bars across Week and Month views | UI Polish |
| `windows/runner/main.cpp`, `Runner.rc`, `flutter_window.cpp` | Visible TodoNavi branding and synced Navi icons (preserving Fork Option A executable & profile compatibility) | Rebrand |

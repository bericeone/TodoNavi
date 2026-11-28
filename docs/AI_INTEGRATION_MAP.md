# Todorbit AI Integration Map

> Authoritative code-to-tool mapping verified against local source (`pubspec.yaml` `1.0.18+19`, SQLite schema `22`, native widget supported range `4–22`). All AI tools MUST call existing `AppController` / `LifeRepository` public methods — never direct SQL and never parallel scheduling engines.

## 1. Core Architectural Boundaries
- **State owner**: `AppController` (`lib/app/app_controller.dart`, Riverpod `appControllerProvider`). Every mutation on `AppController` executes via `LifeRepository` and calls `await refresh()`, which updates Flutter UI; SQLite WAL file events automatically wake `.NET` `TodorbitWidget.exe`.
- **Database schema**: Fixed at **22** (`AppDatabase.currentSchemaVersion`). No new tables in `life_manager.sqlite`.
- **AI storage (profile-isolated, non-SQLite-schema)**:
  - Settings: `<ProfilePaths.activeDirectory()>/ai-settings.json` (versioned, atomic write).
  - API Key: `flutter_secure_storage` scoped by active profile path hash; excluded from logs, `settings_transfer.dart`, local backups, and Google Drive backups.
  - Operation log & undo snapshots: `<ProfilePaths.activeDirectory()>/ai-operation-log.json` (or `.jsonl`).
- **Privacy lock (`PrivacyManager`)**: `lib/app/privacy_manager.dart` (`ChangeNotifier`, `privacyManagerProvider`).
  - Listen via `privacyManager.addListener(...)` and check `privacyManager.locked`.
  - When `locked == true`: hide AI UI, cancel any active HTTP/agent run immediately, reject all tool invocations.
- **Localization**: `tr(english, chinese)` in `lib/l10n/app_locale.dart` (`AppLocale.current`, `AppLocale.isZh`).

## 2. Read-Only Tools (Phase 1)

| Tool | Source / Method | Time & Data Semantics | Notes |
|---|---|---|---|
| `get_current_context` | `DateTime.now()`, `controller.firstWeekday`, `controller.language`, `controller.availability` | Local ISO-8601 + UTC offset, weekday name, `firstWeekday` (`1`–`7`, default `7` Sunday), `availabilityConfigured` (`availability.weekly.values.any((l) => l.isNotEmpty)`) | Always injected into system prompt via `ContextBuilder` AND callable as tool |
| `list_tasks` | `controller.tasks` (`lib/app/app_controller.dart:73`) | `scheduledDate` / `deadlineDate` are local `YYYY-MM-DD` strings (`null` if unset); `updatedAt` is UTC `DateTime` | Filter in memory by date range, `status`, `priority`, `projectId`, `categoryId`, keyword; paginate (max 50 items / 8000 chars); omit `notes` unless `sendNotes == true`; wrap user strings in `untrusted_user_content` |
| `get_task` | `controller.tasks`, `controller.checklistItems`, `controller.taskParents`, `controller.dependencies` | Single task lookup by UUID | Includes checklist items & parent/prerequisite IDs; `notes` gated by `sendNotes` |
| `list_calendar` | `repository.eventOccurrences(from, through)` (`lib/app/app_controller.dart:148`), `controller.sessions`, `controller.tasks` | `from`/`through` local `YYYY-MM-DD`; `FixedEvent.startsAt`/`endsAt` & `WorkSession.startsAt`/`endsAt` stored UTC, convert to local offset for LLM | Uses upstream recurrence expansion; never expand manually |
| `list_projects_categories` | `controller.categories` (`:71`), `controller.projects` (`:72`) | Stable UUIDs + names | Used to validate `categoryId`/`projectId` before drafting |
| `get_availability` | `controller.availability` (`:100`, `AvailabilityPlan`) | Weekly local minute windows | If empty, return `{status: "availability_not_configured"}` — never invent working hours |
| `list_goals` / `list_habits` | `controller.goals` (`:87`), `controller.goalMilestones` (`:88`), `controller.habits` (`:84`) | Read-only snapshots | Optional Phase 1/2 read tools |
| `find_free_slots` | `SchedulingEngine.findFreeSlots` + availability + fixed events + work sessions | Local offset intervals | Returns `availability_not_configured` when availability is empty |

## 3. Write-Intent Draft Tools & `ApplyService` Mapping (Phase 2)

> **Rule**: Write tools NEVER call `AppController` or `LifeRepository` mutations. They only append validated `ChangeItem`s to `ChangeDraft` and return `{status: "drafted", draft_item_id, applied: false}`. Only `ApplyService` (invoked by explicit UI confirmation bound to `draft.id + contentHash`) executes mutations.

| Draft Tool | Upstream Apply Method | Exact Location | Staleness / Safety Notes |
|---|---|---|---|
| `draft_create_task` | `AppController.addTask(TaskDraft)` / `repository.addTask(TaskDraft)` | `lib/app/app_controller.dart:589` | Date-only (`scheduledDate`, `deadlineDate` as `YYYY-MM-DD`); reject time-of-day tasks (direct to `draft_create_event` or `draft_schedule_session`) |
| `draft_create_event` | `AppController.addEvent(EventDraft)` | `lib/app/app_controller.dart:900` | Requires offset `startsAt`/`endsAt`, `endsAt > startsAt`, non-all-day `<= 24h`, single (non-recurring) only in v1 |
| `draft_update_task` | `AppController.updateTask(LifeTask previous, TaskDraft draft)` | `lib/app/app_controller.dart:636` | Must match UUID; check `current.updatedAt == item.targetUpdatedAt` before apply; refuse recurring series rule edits |
| `draft_set_task_complete` | `AppController.setComplete(LifeTask task, bool value)` | `lib/app/app_controller.dart:649` | Always explicit separate `ChangeItem`; check `updatedAt`; never auto-complete |
| `draft_schedule_session` | `LifeRepository.addSession(SessionDraft)` | `lib/data/life_repository.dart` | Accepts an existing open task UUID or a `$temp_ref` from `draft_create_task` in the same draft, and converts offset timestamps to UTC. The draft warns on overlaps with both existing calendar entries and earlier items in the same batch. Undo moves the created session to Trash. |
| `draft_reschedule` | `SchedulingEngine.moveTasks` / `shiftTasks` / `moveSessions` / `shiftSessions` → `AppController.applySchedulingPreview(SchedulingPreview)` | `lib/domain/scheduling_engine.dart:9,20,165,210`; `lib/app/app_controller.dart:1094` | Upstream performs `updatedAt` staleness check, atomic SQLite transaction, and `schedulingHistory` recording; undo uses `AppController.previewRestore(opId, undo: true)` (`:1108`) |
| `draft_move_to_trash` | `LifeRepository.deleteTask(id)` / `LifeRepository.deleteEvent(id)` | `lib/data/trash_repository.dart` | High-risk rows and explicit Trash wording on the card's confirmation button. Undo restores items from Trash. |

## 4. Upstream UI Mount Points (Minimal Patches)
1. **Sidebar & View Enum**: `WorkspaceView.ai` in `lib/app/app_controller.dart`, label/icon in `lib/features/shared/sidebar_items.dart`, view route in `lib/features/workspace/workspace.dart`.
2. **Settings Hub**: `_SettingsPage.ai` in `lib/features/settings/settings_hub_dialog.dart` → renders `AiSettingsPage` (`lib/features/ai/ai_settings_page.dart`).
3. **Settings Transfer**: `lib/features/settings/settings_transfer.dart` — NEVER export API key or `enabled` flag.
4. **Hotkeys** (optional): `lib/domain/hotkeys.dart`.
5. **Updater Guard (Fork Option A)**: `SoftwareUpdateService.forkUpdatesDisabled = true` (`lib/data/software_update_service.dart`), checked in `lib/main.dart:_checkUpdatesInBackground()`.

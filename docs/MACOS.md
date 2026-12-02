# macOS desktop support

The Flutter application has a native macOS runner. The Windows runner and .NET
companion remain separate and retain their existing profile/IPC identities.

## Build and run

Install Flutter with Dart 3.13.5 or newer, Xcode with the macOS SDK, and CocoaPods
if required by your Flutter installation. From the repository root:

```sh
flutter pub get
flutter analyze --no-pub
flutter test --no-pub test/macos_support_test.dart test/macos_widget_bridge_test.dart test/profile_isolation_test.dart test/hotkeys_test.dart
./tools/build-macos.sh
open build/macos/Build/Products/Release/TodoNavi.app
```

Set `FLUTTER_BIN` to an absolute Flutter executable when it is not on PATH.
The build script also detects a workspace-local SDK at `../.toolchains/flutter`.
The `.app` is a local development build; distribution to other computers requires
an Apple Developer signing identity and notarization. No release is published by
the build script.

## Native integration

- Native macOS title bar, window controls, application menu and text editing.
- Command replaces Control for application shortcuts and settings undo/redo.
  Shortcut JSON retains its existing `Ctrl+...` representation so exported
  settings remain portable across operating systems.
- AppKit open/save panels support SQLite and settings import/export, task files
  and folders. Resources open with the user's default macOS application.
- AVFoundation plays the bundled sound effects with overlapping tracks and
  the existing master volume/mute controls.
- Credentials use the secure-storage plugin's standard macOS Keychain backend
  (`usesDataProtectionKeychain: false`), without a shared Keychain entitlement.
  Opt-in AI and Google Drive behavior is unchanged; no credentials are embedded.

The local desktop runner is not App Sandbox restricted, allowing existing linked
files to remain accessible after restart and preserving the app's filesystem
backup workflow. App Store distribution would require a separate sandbox,
security-scoped bookmark and App Group design; do not just enable the sandbox
without adapting those features.

## Profiles and safe development

The default database is:

```text
~/Library/Application Support/TodoPilot/life_manager.sqlite
```

The internal `TodoPilot` directory name and schema version are unchanged. Updating
or moving the `.app` does not move the profile. Export/import a verified backup to
transfer data from Windows; never copy a live SQLite database without its WAL.

For a disposable development run, `TODONAVI_DATA_HOME` overrides only the app's
profile root and must be an absolute directory:

```sh
TODONAVI_DATA_HOME="$(mktemp -d /tmp/todonavi-macos.XXXXXX)" flutter run -d macos
```

This does not isolate Keychain credentials. Do not configure real AI or Google
Drive credentials during disposable-profile checks.

## Floating windows and menu bar

The Mac version uses native AppKit `NSPanel` windows with SwiftUI contents. The
menu bar's TodoNavi checklist icon provides Tasks, Calendar, Always on top,
position/size locking, opacity, position recovery, and Quit. Positions and sizes
are saved separately for each profile and widget. Panels can appear alongside
full-screen applications and across Spaces. The task panel is enabled by default;
the calendar panel can be enabled from the menu or Settings > Widget.

- Task views: Today, Inbox, All and Upcoming; quick add; complete; rename; open
  the full Flutter editor. Failed/stale actions leave data intact and show errors.
- Calendar: date selection, fixed and recurring event occurrences, work sessions,
  planned/due tasks, and quick add on the selected date.
- Focus: start from a task, display live elapsed time, pause, resume and stop.
  Stopping focus records time and never completes a task automatically.
- Close the main window to leave panels and the main Flutter engine running.
  Reopen the main window from the menu or Dock. Quit exits the entire app;
  hiding panels does not quit or stop an active focus timer.
- Sign-in startup is opt-in, uses `SMAppService` on macOS 13+, and may require
  approval in System Settings. Install a signed app in Applications for normal
  login-item use; registration from a build directory is not a distribution test.

Native panels receive snapshots over `life_manager/macos_widgets`. Edits return
to the single main Flutter engine and go through `AppController`/`LifeRepository`;
the native code never writes SQLite or migrates schemas. Actions are serialized,
check task revisions, and refuse mutations while the app is locked. Locking
immediately redacts panel data and dismisses task editors. Timer state is shared
with the main app rather than running an independent native timer.

The Windows widget's detailed layout/palette editor is not used for the native
Mac panels. Mac controls are in the menu bar; Windows configuration files remain
compatible and intact.

## Platform limits

Background system notification delivery, native spell-check and file drag/drop
are not implemented on macOS. File attachment through the native picker works.
The fork's upstream updater remains disabled; never install a Windows update
package on macOS. Closing the main window keeps focus timing alive, but quitting
the app does not leave a separate companion process running.

Native UserNotifications is the next step for reminders that fire after the app
quits: use stable task/event identifiers, cancellation/rescheduling on edits,
and permission requested only on opt-in. WidgetKit system widgets would be a
separate extension; the current NSPanel windows intentionally provide continuous
interaction and free positioning.

## Verification checkpoint (2026-12-02)

Source branch: `feat/macos-support`, based on `ebb4b77`.
Built with Flutter 3.50.1 / Dart 3.14.0 and Xcode on Apple Silicon macOS 26.6.

| Check | Result |
| --- | --- |
| Release app | Passed; runner and App.framework contain arm64 and x86_64. Runtime checked on Apple Silicon only. |
| Dart analysis | No errors or warnings with `--no-fatal-infos`; existing Material deprecation and style information remains. |
| Flutter serial regression | 427 passed, 4 skipped; Windows-only Explorer drag/drop and native spelling now skip explicitly on Mac. |
| Task panel, isolated Release UI | Open, quick add, rename, complete; start/pause/resume/stop focus passed. |
| Main window lifecycle, isolated Release UI | Close main window, keep calendar panel, then add a Chinese task passed. |
| Calendar panel | Open/date control verified in native accessibility; real event/session rendering still needs manual acceptance. |
| Privacy, stale writes, settings portability | Passed focused automated tests, including redaction and refusal to mutate while locked. |
| Drag/resize/pin/opacity/position recovery | Implemented; full physical interaction and multi-display/Spaces acceptance remains manual. |
| File panels, resource opening and audio | Native code compiled and Dart channel routing tested; file-system dialogs and audible playback still need manual acceptance. |
| Sign-in launch | Implemented with SMAppService; not registered or tested against a real sign-in during development. |
| Windows companion | Existing sources preserved; Windows build/self-test not run on this Mac. |
| Distribution | Local ad-hoc signature only; no notarization, App Store submission, CI execution or release publication. |

UI checks used `TODONAVI_DATA_HOME=/private/tmp/todonavi-macos-panels-20261202`.
The final regression uses its own temporary profile root. Do not reuse these
profiles as personal data; normal launch uses Application Support.

Reference: [Flutter macOS integration](https://docs.flutter.dev/platform-integration/macos/building).

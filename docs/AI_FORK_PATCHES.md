# AI Fork Upstream Patch Registry

Every minimal mount-point edit to upstream Todorbit files is recorded here to keep future `upstream` merges clean.

| File | Purpose | Phase |
|---|---|---|
| `lib/data/software_update_service.dart` | Add `forkUpdatesDisabled = true` flag for unofficial Fork Option A | Phase 0 |
| `lib/main.dart` | Skip automatic background update checks against `2HIK4/Todorbit` when `forkUpdatesDisabled` is true | Phase 0 |
| `README.md` | Add unofficial Fork notice and offline-first + optional AI note | Phase 0 |
| `docs/DECISIONS.md` | Record optional AI, default-off, schema-22 freeze, and draft-confirm architecture | Phase 0 |

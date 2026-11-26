# Todorbit Design System (`MASTER.md`)

> Aesthetic direction: **Todorbit original 3-column desktop layout** enhanced with **`feitangyuan/onetake`** component craftsmanship (`tabletop` warm stone light default + `dusk` near-black violet dark default), paired with `Inter` + `GeistMono` + `Microsoft YaHei UI` typography and restrained tactile micro-interactions.

## 1. Architectural Invariants
- **Keep the original 3-column workspace skeleton**: left navigation rail (`sidebarWidth`, default 238px), center workspace, right detail/editor panel (`370–440px` on wide screens).
- **Keep the 9-token `ThemePalette` JSON contract (`version: 1`)** in `lib/domain/appearance.dart` so `appearance-settings.json` stays 100% compatible with the `.NET` native Windows widget.
- **Derive secondary craft tokens dynamically** via `OnetakeTheme` (`ThemeExtension<OnetakeTheme>`) in `lib/theme/onetake_theme.dart` so custom user palettes inherit the same layered craft.
- **Honor reduced motion** (`ThemeCustomization.reducedMotion` → `MediaQuery.disableAnimationsOf(context)`).

## 2. Color Palettes (WCAG AA >= 4.5:1)

### Default Light: `tabletop` (暖案浅)
| Token | Hex | Role |
|---|---|---|
| `background` (ground) | `#F2EFE9` | Calm warm-stone main workspace canvas |
| `deepSurface` (derived) | `#E8E4DC` | Recessed sidebar rail, inspector well, input fill, metadata chips |
| `surface` (card) | `#FFFFFF` | Elevated task surface, active nav pill, dialogs, cards |
| `border` (line) | `#D5D0C6` | Crisp 1px hairlines |
| `primaryText` (ink) | `#1B1A18` | Primary text & light-mode primary CTA capsule |
| `secondaryText` (mute) | `#6D6960` | Secondary copy & labels |
| `accent` | `#D4401F` | Warm vermilion focus/tick/running accent (4.62:1 vs white) |
| `success` | `#17A05E` | Completed / healthy state |
| `warning` | `#B36B14` | Caution / upcoming warning |
| `error` | `#C4322B` | Overdue / blocked / destructive |

### Default Dark: `dusk` (暮紫深)
| Token | Hex | Role |
|---|---|---|
| `background` (ground) | `#15131C` | Near-black violet main workspace canvas |
| `deepSurface` (derived) | `#0D0C11` | Recessed sidebar rail & inspector well |
| `surface` (card) | `#1F1C29` | Elevated task surface, cards, dialogs |
| `border` (line) | `#34313F` | Crisp 1px hairlines |
| `primaryText` (ink) | `#EFECE6` | Warm cream primary text |
| `secondaryText` (mute) | `#9A96A8` | Muted lavender-grey metadata |
| `accent` | `#8A7BFF` | Luminous dusk violet (5.0:1 on surface) |
| `success` | `#4BD492` | Completed / healthy state |
| `warning` | `#F4C64F` | Warm amber warning |
| `error` | `#FF7A8A` | Overdue / blocked / destructive |

### Built-in Presets
- `tabletop` (暖案浅 — Light default)
- `paper` (静纸浅 — `#F8F8F6` + `#14854E`)
- `ember` (暖笺浅 — `#FDFBF7` + `#C8501C`)
- `classicLight` / `classicDark` (原版浅紫 / 深紫)
- `ocean` / `dusk` (海洋 / 暮色石板蓝)

## 3. Typography & Tabular Precision
- **UI Sans**: `Inter` with fallback `['Microsoft YaHei UI', 'Microsoft YaHei', 'Segoe UI']`
- **Tabular Mono**: `GeistMono` with `FontFeature.tabularFigures()` for timers, dates, task counts, progress ratios (`2/3`), and shortcuts.
- **Headlines**: tight tracking (`-0.5` on `headlineMedium`, `-0.25` on `titleLarge`).

## 4. Component Craft & Micro-Motion (`onetake` Principles)
1. **Three-tier surface depth**: `deepSurface` (sidebar + inspector) < `ground` (main canvas) < `cardSurface` (task surface, active nav card, timer card, dialogs) separated by crisp 1px `hairline` borders.
2. **Restrained single accent**: Primary buttons use `ink` pill capsules in light mode and luminous `accent` pills in dark mode; accent is reserved for completion ticks, active nav indicator bars, active focus timers, and focus rings.
3. **Tactile micro-interactions** (`lib/features/shared/onetake_controls.dart`):
   - `OnetakeCheckbox`: `OM.tick` spring bounce (`250ms`, `1.0 → 0.80 → 1.15 → 1.0`) wrapping native `Checkbox`.
   - `OnetakePressScale`: `OM.press` subtle `0.965` press feedback (`110ms`).
   - `OnetakeFocusRing`: `UIK.glowRing` soft outer halo (`180ms`, `3.5px` spread) on focused text inputs.
4. **AI Phase 1–2 Consistency**: Future AI Draft (`ChangeDraft`) and prompt cards must use `cardSurface` + 1px `hairline` + `cardShadows` + `OnetakeMetaTag` diff badges (`SPLIT`/`MOVE`/`PLAN`) + `OnetakeFocusRing` prompt box.

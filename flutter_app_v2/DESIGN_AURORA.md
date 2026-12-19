# Lab Wizard 2 — Aurora Bento design spec

Direction **Aurora Bento** — the dark, glassy, six-tab design.
This file is the contract the code builds against. No database changes are required.

## 1. Shape of the app

All five original tabs are back, with the Aurora card-stack added as **Log**:

| Tab | Pill label | Idea | What it does |
|---|---|---|---|
| **Home** | `HOME` | Bento dashboard | Stock-health ring, running low / out of stock counters, weekly usage bars, apparatus total, most used, live activity. Tapping a tile expands it into a full-screen detail. |
| **Chemicals** | `CHEMS` | Accordion + Soft Dial | Filter chips (All / Healthy / Low / Empty), expandable rows with a fill bar, − / + stepping, and the **Dial** sheet: a 270° rotary knob + tank preview that doses before you commit. |
| **Apparatus** | `GEAR` | Same shelf, apparatus only | The same accordion and Dial sheet, filtered to `ItemKind.apparatus`; stepping logs breakage/restock per piece. |
| **Quick log** | `LOG` | Card stack | A swipe deck (swipe **right = Use**, **left = Restock**, same directions as the shelf has always used), with USE / RESTOCK stamps and two round buttons. |
| **Scanner** | `SCAN` | QR scanner | The existing `ScannerScreen`, kept alive and paused (`active:`) when the tab is not visible. |
| **Reports** | `REPORTS` | Reports & order plan | The existing `ReportsScreen`: monthly use, PDF/share, order plan. |

Order plan, Copilot, QR labels, sessions and settings remain reachable from the
Home tiles, the stock overflow menu and the Home avatar.

## 2. Palette — Aurora (dark-only)

| Token | Value | Job |
|---|---|---|
| `bone` | `#06070F` | page background (midnight navy) |
| `card` | `#12102E` | opaque row / sheet surface (contrast is measured against this) |
| `ink` | `#FFFFFF` | primary text |
| `soft` | `#B4B2D8` | secondary text, quiet labels |
| `hair` | `#2A2850` | hairlines and glass borders |
| `sage` | `#34D399` | healthy stock |
| `clay` | `#FBBF24` | below the order level |
| `berry` | `#FB7185` | empty |
| `violet` | `#7C3AED` | aurora accent (hero gradient start, nav pill) |
| `cyan` | `#06B6D4` | aurora accent (hero gradient end) |
| `pink` | `#EC4899` | tile tint |
| `amber` | `#F59E0B` | tile tint |

Every text pair clears WCAG AA (4.5:1) against both `card` and `bone`;
`test/porcelain_palette_test.dart` holds the hexes and the contrast maths.
The design is night-only: there is no light face, and the theme never flashes one.

**Fonts:** Outfit (UI, weights 300–700) and JetBrains Mono (formulas, chips,
readouts) are bundled OFL TTFs in `assets/fonts/` — the app never asks the
network for a font.

## 3. Surfaces and motion

The HTML mock-up's `backdrop-filter: blur(22px)` on every card is replaced by
**fake glass**: layered translucent gradients + 1 px highlight border + soft
shadow, one draw call. Real `BackdropFilter` is reserved for `GlassCard(frosted:
true)` (the floating nav pill uses the plain glass look too — it sits over a
static page gradient). The three aurora blobs are painted by
`AuroraBackdrop` as radial gradients on a `RepaintBoundary`, drifting on a 9 s
ease-in-out loop at readable opacity (violet .46, cyan .32, pink .24), so the
background is plainly alive at a glance. Drift stops only under reduced motion
(Settings → Reduce motion, or Android's "Remove animations").

Curves are lifted from the mock-up into `core/aurora_motion.dart`:

| Moment | Curve | Timing |
|---|---|---|
| Tile pop-in (`tileIn`) | `cubic-bezier(.2,1.3,.4,1)` | 800 ms, 80 ms stagger |
| Row rise (`rise`) | `cubic-bezier(.2,.9,.2,1)` | 800 ms, 80 ms stagger |
| Nav pill slide | `cubic-bezier(.34,1.5,.5,1)` | 700 ms |
| Tab panel slide | `cubic-bezier(.2,.9,.2,1)` | 700 ms / 450 ms fade |
| Dial knob / tank | `cubic-bezier(.3,1.3,.4,1)` | 450–520 ms |
| Consume/Restock toggle | `cubic-bezier(.34,1.6,.5,1)` | 400–650 ms |
| Card fly-out | `cubic-bezier(.5,0,.8,.4)` | 480 ms |
| Count-up | quartic ease-out `1-(1-p)^4` | 500–1300 ms |

Reduced motion (`preferences.reduceMotion` or Android's "remove animations")
collapses every duration to zero and stops the aurora drift.

## 4. Data rules (unchanged)

The jar rules from `DESIGN.md` still decide every state:
`capacity = max(initial_quantity, quantity)`, `fill = quantity / capacity`,
empty wins over "no limit", a set limit flags `order` at or below it, and the
dashboard's "needs attention" count never includes items with no limit.

- Home metrics are computed once in `features/home/domain/home_metrics.dart`
  from live state (no demo arrays).
- Every write still goes through `InventoryProvider.applyAction` /
  `updateItem` / `undoAction`, so the SQLite outbox, optimistic cache, undo
  bar, correction and low-stock notification behave exactly as before.
- Dial sheet: consume is capped at the current quantity; restock's dial range
  runs from the current quantity up to the self-healing reference
  (`max(initial_quantity, quantity)`), so restocking past the old bottle size
  works and the jar reads full instead of clamping.
- Quick-log deck is prioritised (empty → low → the rest, alphabetical) and
  capped at 10 cards, so a 200-chemical shelf is not 200 swipes.

## 5. Quick log, in plain words

The **LOG** tab is a little deck of cards, one item per card.

1. **Read the top card.** It shows the item, its status, how much is left and
   a ring with the percentage full.
2. **Swipe it right** (or tap **Use**) to log that you used some — one step is
   10% of the bottle's original size for a chemical, or 1 piece of apparatus.
3. **Swipe it left** (or tap **Restock**) to log a restock — 20% of the
   original size, or 1 piece.
4. While you drag, a **USE** or **RESTOCK** stamp fades in on the card so you
   can see which way it will go; let go early and the card springs back.
5. The card flies off, the next one rises to the top, and a small toast under
   the deck says what was logged — tap **Undo** to take it back.

The card in front is the only one that ever shows its contents; the cards
behind it are solid dark plates that peek out beneath its bottom edge, so the
stack reads as a stack rather than a jumble of overlapping text.

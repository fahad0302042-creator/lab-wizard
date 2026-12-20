# Lab Wizard 2 — Aurora Bento design spec

Direction **Aurora Bento** — the dark, glassy, six-tab design.
This file is the contract the code builds against. No database changes are required.

## 1. Shape of the app

All six original tabs are kept: the five from the first shell (Home, Chemicals,
Apparatus, Scanner, Reports) plus **Quick log** as the sixth pill tab.

| Tab | Pill label | Idea | What it does |
|---|---|---|---|
| **Home** | `HOME` | Bento dashboard | Stock-health ring, running low / out of stock counters, weekly usage wave, apparatus kinds, most used, live activity. Tapping a tile expands it into a full-screen detail. |
| **Chemicals** | `CHEMS` | Accordion + Soft Dial | Filter chips (All / Healthy / Low / Empty), expandable rows with a fill bar, − / + stepping, and the **Dial** sheet: a 270° rotary knob + tank preview that doses before you commit. |
| **Apparatus** | `GEAR` | Same shelf, apparatus only | The same accordion and Dial sheet, filtered to `ItemKind.apparatus`; stepping logs breakage/restock per piece. |
| **Quick log** | `LOG` | Apparatus bench | A deck of up to 6 apparatus cards (chosen in Settings — only in Settings). Swipe **right = Broke**, **left = Back in**, **up = next card**; one piece per swipe, staged in a round and saved with **Log round**. **Hold a card** to browse the bench as a 3D globe: one face at a time, drag left/right to turn. See §5. |
| **Scanner** | `SCAN` | QR scanner | The existing `ScannerScreen`, kept alive and paused (`active:`) when the tab is not visible. |
| **Reports** | `REPORTS` | Reports & order plan | The existing `ReportsScreen`: monthly use, PDF/share, order plan. |

Order plan, Copilot ("Say what you used"), QR labels, sessions and settings
remain reachable from the Home tiles, the stock overflow menu and the Home
avatar.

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
`test/aurora_palette_test.dart` holds the hexes and the contrast maths.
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
`AuroraBackdrop` as radial gradients on a `RepaintBoundary`, each on its own
8 s circular orbit (violet top-left, cyan right, pink bottom-left) with a
breathing opacity and radius, so there is always a blob mid-swing. There is
**one** `AuroraBackdrop` for the whole app: it sits in `LabWizardApp.builder`
behind the navigator, every `Scaffold` is transparent, and the theme's
`scaffoldBackgroundColor` is transparent too, so the glow keeps moving on
every tab and every pushed screen (Settings, Copilot, a tile detail). Drift
stops only under reduced motion (Settings → Reduce motion, or Android's
"Remove animations").

Curves are lifted from the mock-up into `core/aurora_motion.dart`:

| Moment | Curve | Timing |
|---|---|---|
| Tile pop-in (`tileIn`) | `cubic-bezier(.2,1.3,.4,1)` | 800 ms, 80 ms stagger |
| Row rise (`rise`) | `cubic-bezier(.2,.9,.2,1)` | 800 ms, 80 ms stagger |
| Nav pill slide | `cubic-bezier(.34,1.5,.5,1)` | 700 ms |
| Tab panel slide | `cubic-bezier(.2,.9,.2,1)` | 700 ms / 450 ms fade |
| Dial knob / tank | `cubic-bezier(.3,1.3,.4,1)` | 450–520 ms |
| Consume/Restock toggle | `cubic-bezier(.34,1.6,.5,1)` | 400–650 ms |
| Card fly-out (stage) | `cubic-bezier(.5,0,.8,.4)` | 500 ms |
| Count-up | quartic ease-out `1-(1-p)^4` | 500–1300 ms |

Reduced motion (`preferences.reduceMotion` or Android's "remove animations")
collapses every duration to zero and stops the aurora drift.

## 4. Data rules (unchanged)

### The jar

The jar answers "how much of this do I have left, relative to how much it
holds?". It is a fraction, so it is unit-agnostic — 500 mL and 32 drops behave
the same way. Two separate things are shown:

| What | Decided by | Shown as |
|---|---|---|
| **Level** (how full the jar looks) | amount ÷ capacity | liquid height + ticks |
| **State** (does it need attention) | the order level | colour + flag word |

```
capacity = max(initial_quantity, quantity)
fill     = quantity ÷ capacity        (clamped to 0–100%)
```

Taking the **max** with the current quantity means the jar self-heals: restock
to 800 on an item that started at 500 and the jar reads full rather than
overflowing past the lid. The capacity is display-only; `initial_quantity` is
never rewritten.

Fallbacks for old rows with `initial_quantity = 0`: `capacity > 0` → normal;
`capacity == 0` and `quantity > 0` → jar renders full (no reference for "full");
`capacity == 0` and `quantity == 0` → empty outline, 0 ticks.

### State — including items with no limit set

An item with no order level shows as fine until one is set.

| Condition | State | Colour | Flag word |
|---|---|---|---|
| `quantity <= 0` | **empty** | berry | `empty` |
| limit set (`> 0`) and `quantity <= limit` | **low** | clay | `order` |
| limit not set (`0`) | **fine** | sage | — |
| otherwise | **fine** | sage | — |

One exception to "no limit means fine": **quantity 0 is always empty**, even
with no limit set.

**Threshold notch.** When a limit is set, a hairline is drawn across the jar at
`limit ÷ capacity`. If `limit >= capacity` the notch pins to the top edge.

**Ticks.** Five segments, 20% each, rounded **down** — 90% reads as 4 ticks,
never as "full"; any liquid at all earns at least 1 tick. For apparatus counted
in whole pieces, ticks become individual units when capacity ≤ 6.

**Dashboard counts.** "Need a look" counts only items that are empty, or low
**against a set limit**; items with no limit are never counted as needing
attention.

- Home metrics are computed once in `features/home/domain/home_metrics.dart`
  from live state (no demo arrays).
- Every write still goes through `InventoryProvider.applyAction` /
  `updateItem` / `undoAction`, so the SQLite outbox, optimistic cache, undo
  bar, correction and low-stock notification behave exactly as before.
- Dial sheet: consume is capped at the current quantity; restock's dial range
  runs from the current quantity up to the self-healing reference
  (`max(initial_quantity, quantity)`), so restocking past the old bottle size
  works and the jar reads full instead of clamping.
- Quick-log bench is apparatus only: the user's chosen pieces (up to 6), or
  the first six pieces of apparatus (empty → low → alphabetical) before a
  choice exists. The Settings checklist is the only place the bench membership is edited.
- Weekly-usage bars count **log entries** per day (consumes and breakages,
  restocks excluded), never a sum of amounts — so mL and g are never added
  into one meaningless number.
- The Reports month arrows stop at the current month; there is nothing to
  show for a month that has not happened yet.

## 5. Quick log, in plain words

The **LOG** tab is the chemist's **apparatus bench**: a deck of 5–6 cards, one
piece of apparatus per card. It answers the event that actually interrupts a
lab session — *a test tube broke* — in one swipe, with no amounts and no step
chips. Chemicals keep their exact home on the Stock tab (expand a row, tap the
Dial), so nothing is lost by taking them off this screen.

1. **The bench is yours — set in Settings, only in Settings.** Up to **6
   cards** are on the deck. They are chosen in **Settings → Quick log**
   (checklist of every apparatus piece); there is no picker on the log tab.
   Until a bench is picked, the deck seeds itself with the first six pieces of
   apparatus. (`preferencesProvider.quickLogIds`.) **Holding a card** is not a
   picker: it blurs the bench and floats the current cards on a 3D globe —
   one card face at a time, drag left or right to turn it, and the card left
   facing you becomes the top card of the deck. Nothing about *which* cards
   are on the bench is changed from this screen.
2. **One piece per swipe — and the piece count lives in Settings.** Swipe
   **right** (or tap **Broke**) stages a breakage; swipe **left** (or tap
   **Back in**) stages one piece returned to the bench. A **BROKE** /
   **BACK IN** stamp fades in with the drag, and letting go early springs the
   card back. **Settings → Quick log → Pieces per swipe** (1–9) decides how
   many pieces a swipe records; the buttons show that number so it is never a
   surprise (`preferencesProvider.quickLogPieces`). No amount or step control
   exists on the log screen.
3. **Swipe up = next card.** A vertical flick (dy < −72, |dx| < 72) flies the
   top card out of the top and cycles it to the back of the stack; nothing is
   logged. After a swipe that logs, the card also cycles to the back so the
   next piece is ready.
4. **Read the card.** Formula-free title, status pill (ON BENCH / LOW / OUT),
   the last breakage from the log history ("Last broken 2 d ago", "Never
   broken"), a ring of `n pcs` against the starting quantity, and the line
   `n of max on the bench · low below L`, with "hold to change cards" as the
   quiet reminder of the gesture.
5. **Staged, then one commit.** Swipes collect in the round ledger ("This
   round — not saved yet") with a **×** per line; tapping a line removes it.
   **Log round (N)** writes every entry in one go (same
   `InventoryProvider.applyAction` path, so the offline outbox, low-stock
   alerts and sync are unchanged) and offers **one Undo** for the round, kept
   on screen for 8 s then dismissed (tapping it dismisses early). **Discard**
   clears the round without writing anything. A swipe past a bound (nothing
   left to break, bench already full) is refused with a toast: *"X is already
   out"* / *"X is already full"*.
6. **Dots show where you are.** A dot per card sits under the deck; the
   active one is the card in front (`Card n of N` for screen readers). When
   the chosen cards have all left the shelf, the empty bench points to
   **Settings → Quick log** (or to the Apparatus tab if the shelf has no
   apparatus at all) — nothing about membership is edited on the log tab.

Swipe direction matches the shelf rows: **right = use / broke, left = restock /
back in**. On the shelf the swipe only *opens* the Dial in that mode — nothing
is written until Apply; here a swipe stages the round line, and nothing is
written until **Log round**.

The card in front is the only one that shows its contents; the cards behind it
are solid dark plates that peek out beneath it. Hold-to-pick blurs the page
(and the aurora blobs behind it) under a 12 px `ImageFiltered` while the
sheet is open; that blur is skipped when Reduce motion is on.

## 6. Sounds and touch

Every action already has a haptic (selection click for a step, medium impact for
a write, heavy for a refusal). **Action sounds** sit beside them — short, dry,
tactile taps, not chimes:

| Moment | Sound |
| --- | --- |
| Tab change, swipe-up to the next card, holding a card for the globe, each knob detent while turning the Dial, turning the globe to the next card, unstaging a line, toggling the switch on | `lw_tick` — a 30 ms click |
| A breakage (Quick log swipe, Dial, shelf −, apparatus break) | `lw_broke` — a low glass thud |
| A restock (Back in, +, Dial in restock mode) | `lw_backin` — a soft rising tick |
| A round or session saved, an entry corrected | `lw_saved` — a two-note confirm |
| Undo, Discard, removing an entry | `lw_undo` — a falling note |
| A refused or failed action ("already out", "already full", a write error) | `lw_error` — two dull low pulses |

- **On by default**, and switched off in **Settings → APPEARANCE → Action
  sounds** (`preferencesProvider.soundEffects`, stored as `sound_effects`).
- **The phone's own silent mode wins.** The native side checks
  `AudioManager.ringerMode` and the notification volume on every play, so a
  phone on silent or Do Not Disturb stays quiet whatever the app thinks.
- **No package, no network.** The WAVs are in
  `android/app/src/main/res/raw/` (30–200 ms each, synthesised for this app)
  and are played by one `SoundPool` (max 4 streams) through the
  `lab_wizard/sound` `MethodChannel` in `MainActivity` — preloaded at
  `init()` so a sound starts with the gesture, not after a media player wakes.
- **Never in the way.** `SoundService.play` is fire-and-forget, catches every
  platform error, and is rate-limited to one sound per 60 ms so a fast run of
  swipes cannot turn into a buzz. A missing channel (tests, preview) is
  silent, not an error.

## 7. Undo, data safety, reports and corrections

**Undo.** Every action that changes stock shows the undo bar: one tap restores
the previous quantity *and* removes the log entry (queued when offline).

**Data safety.** Signing out with unsynced changes warns and offers to wait — it
never silently discards them; a refresh never overwrites something that hasn't
uploaded yet; batch actions are all-or-nothing; deleting an item runs item-first
so a failure can't leave a ghost row; sign-out keeps the outbox.

**Low-stock notifications.** `flutter_local_notifications`, one channel, off
until the user turns it on. A notification is sent only when an action *crosses*
the order level (an already-low shelf does not re-notify) or when something runs
out. Items with no order level never notify. Permission is requested once, and a
refusal leaves the switch off.

**The report sheet.** Masthead, three KPI boxes, a table of only the items that
moved this month, an A4 page per shelf, and a footer with the section name and
page numbers. **Added / now we have** columns appear **only when something was
restocked** that month; otherwise the sheet prints `we have − used = left`.
`left` is today's quantity, so `now we have = left + used` and
`we have = now we have − added`. Chemicals and apparatus are separate sections,
each sorted A–Z. The arithmetic lives in
`features/reports/domain/monthly_report.dart` and is covered by
`test/monthly_report_test.dart`.

**Correcting an entry.** Any entry in an item's history can be tapped and
corrected — amount, date, note, or whether it was use, restock or breakage — or
removed. The shelf is wound back to what it was before the old entry, then
forward by the corrected one (`quantityAfterCorrection` in
`domain/models.dart`, covered by `test/correction_math_test.dart`). The log keeps
its id so the report shows the corrected numbers. Offline, the correction is
queued as `correct_action` and replayed later.

**Closing a month.** A month can be closed, which freezes the numbers that were
filed; later corrections cannot change a printed report. Stored on the device.

**Which build am I running?** CI passes
`--dart-define=BUILD_LABEL=2.0.<run number>`, and the app prints that stamp at
the bottom of the sign-in screen, at the bottom of the dashboard, and in
Settings. The workflow sets `--latest` on the rebuilt app's release and
`--latest=false` on the old app's, and the old app's releases are titled
"Lab Wizard (old app)".

**Log a session / share the order list / daily check.** Session counts several
items on one screen and saves once. The order list can be shared as a message or
an A4 PDF. A daily reminder at an hour you choose is off by default and fires
only if alerts are enabled and Android allows it.

## 8. Small paths that save a detour

- **Most used tile** → each row has a dial button that opens the Soft Dial
  for that item (the shortest path from "most used" to logging it), with an
  Undo on the result toast.
- **Activity tile** → tapping a history row opens the existing *Fix this
  entry* sheet (correct or remove that entry).
- **Low-stock notification** → tapping it opens the order plan directly with
  everything at or below its order level (`NotificationService.onTap`,
  payload `order`).
- **Stock overflow menu → "Say what you used"** → opens the on-device Copilot
  (voice or typed sentence logging), which previously had no entry point in
  the Aurora shell.
- **First run** → with an empty shelf, Home shows one "Your bench is empty"
  card with **Add a reagent** and **Apparatus** buttons instead of a grid of
  zeros.

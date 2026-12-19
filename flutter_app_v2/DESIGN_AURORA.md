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
- Quick-log bench is apparatus only: the user's chosen pieces (up to 6), or
  the first six pieces of apparatus (empty → low → alphabetical) before a
  choice exists. The Settings checklist and the hold-a-card picker edit the
  same list.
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
   the chosen cards have all left the shelf, the empty bench offers a
   **Choose cards** button that opens the same picker — no card is needed to
   get the bench back.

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

## 7. Small paths that save a detour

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

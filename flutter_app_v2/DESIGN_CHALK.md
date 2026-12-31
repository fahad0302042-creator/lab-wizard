# Chalkboard — the redesign

**One line:** the app is a lab's own blackboard in a wooden frame. You write on it,
it keeps chalk marks, and the only way to undo is the eraser in the tray.

Everything below is a *presentation* redesign. The data layer, Supabase schema,
the idempotent RPC, the outbox, the domain logic and their tests stay exactly as they
are — they're the part that's good.

---

## 1. The rule set

These are what stop it becoming "dark theme + handwriting font". Non-negotiable:

1. **Chalk is drawn twice.** Every stroke: one path at 2.4px / 70% opacity, the same
   path again at 1px / 40% offset by 0.5px. This single trick is what makes chalk look
   like chalk instead of a thin white line.
2. **Nothing is straight.** No `Border`, no `Divider`, no `borderRadius` anywhere in the
   app. Every frame, underline, circle, strike and box is a seeded hand-drawn path.
   Seed = FNV hash of the item id, so a bottle's circle is identical every time you
   open it. Determinism is what makes it feel drawn rather than random.
3. **Colour is meaning, never decoration.** Five chalk sticks, five meanings:
   white = data · yellow = "watch it" · pink = "it's gone" · blue = machine
   (scan, sync, voice) · green = "stock went up". If a screen has more than two of
   these lit at once, something is wrong with it.
4. **No glow, no glass, no gradients, no shadow.** A blackboard has no specular
   highlights. Depth comes from the wooden frame and chalk dust only.
5. **Motion is writing and wiping, not springing.** Elements get *written* (path trim
   over ~180ms, left to right) and *wiped* (fade + 6px horizontal drag over 120ms).
   Nothing bounces. Nothing floats. Under reduce-motion, everything just appears.
6. **The board never scrolls horizontally.** Real boards don't.
7. **The exported PDF stays paper.** Nobody prints a blackboard. Screens are chalk,
   documents are black-on-white. Deliberate, documented exception.

## 2. Palette

```
board        #1D2C23   dark green slate (the surface)
board-deep   #16231B   behind the frame / bottom of the tray
frame        wood gradient #6F4C2E → #4E3421
chalk        #F1EFE4   data, 100%
chalk-dim    #F1EFE4 @ 50%   secondary, timestamps, units
yellow       #F4D478   low stock, "watch it", today's column
pink         #F3A6AD   out of stock, destructive, "it's gone"
blue         #A9D6F2   scanner, sync state, voice input
green        #BFE3A8   restock, success, undo accepted
```

Contrast on the board: chalk 12.6:1, yellow 9.4:1, pink 7.5:1, blue 9.9:1,
green 10.4:1 — all pass AAA at body size. Existing WCAG tests get rewritten for this
palette (`chalk_palette_test.dart`) and the minimum sizes get pinned with them:
pink and blue are banned below 14px because thin coloured strokes read as smudges.

## 3. Type

Three bundled faces, replacing Outfit entirely:

- **Caveat 700** — display, section headings, annotations, and any number at 24px+.
  The handwriting carries the personality.
- **Architects Daughter** — all UI text, labels, buttons, list rows. It is chalk-shaped
  and still legible in a 6-row list.
- **JetBrains Mono** — kept, but only where a human is not the reader: QR payloads,
  UUIDs, the CSV preview, error text.

Both handwritten faces have no true bold, so *weight is faked with the double stroke*,
never `FontWeight.bold`. Text scale stays clamped at 1.6 as it is now; Architects
Daughter survives that, Caveat needs the existing 24px+ floor to stay readable.

## 4. The marks (CustomPaint)

New `core/widgets/chalk/`, all seeded, all pure painters so they're unit-testable:

| Painter | Used for |
|---|---|
| `ChalkLine` | underlines, baseline of a chart, struck-through names |
| `ChalkBox` | panels, the reorder box, "empty" around a quantity |
| `ChalkEllipse` | circling a low number, the add button |
| `ChalkTally` | the day's use count, four uprights and a diagonal on the fifth |
| `ChalkBar` | the week chart — hatched fill, not a solid rect |
| `ChalkArrow` | annotations pointing at the thing they mean |
| `ChalkFrame` | the wooden bezel + chalk tray (one widget, wraps every screen) |

Plus `GrainOverlay`: one 256px noise tile, ~11% opacity, `BlendMode.plus` over the
board, `multiply` on paper. Reused everywhere so the texture is consistent and costs
one asset.

## 5. Navigation

The six tabs become **chalk-written words along the bottom of the board**, the active
one underlined with a wobbly stroke — no pill, no icons, no Material nav bar.

```
Shelf   Today   Quick log   Scan   Reports   More
~~~~~~
```

`More` holds Apparatus, Order plan, Copilot, Sessions, QR labels, Settings (same set as
today, reachable the same way — no navigation regressions).

**The chalk tray is the undo affordance.** A real wooden tray sits below the board,
holding the chalk sticks and the eraser. Tapping the eraser undoes the last logged
action and wipes a dust band across the board. There is no snackbar anywhere in the
app; undo is a physical object that is always on screen. The sticks are colour
indicators: the pink stick is lit when something is out of stock, the blue one when
there are queued changes waiting to sync.

## 6. Screens

### Auth
Board, chalk-written "Who's using this lab?", the field is a hand-drawn underline
rather than a box. Sign-in, sign-up, and **forgot password** (new — chalk note "I forgot
it" writes the reset email; needs the route table, see §8).

### Today (home)
Replaces the bento grid. A real board has three or four zones, so this does too:

- **Date + the day's number.** `9` at 62px in Caveat, with the chalk tallies beside it.
  This is the only big number in the app.
- **This week.** Seven `ChalkBar`s, today's in yellow, on a hand-drawn baseline.
- **Reorder.** A `ChalkBox` listing everything low or gone. Pink for out, yellow for
  low. Tapping a line goes to that item. Tap the box's corner to fold it away.
- **On the bench.** Apparatus currently in a session, or the four most-used items.
- One annotation per zone in Caveat, in the margin, like a teacher's note
  ("ethanol again — order by Thursday").

### Shelf (Chemicals / Apparatus)
The core screen. One chalk row per item:

```
Hydrochloric acid   HCl    ······   450 mL
```

- Name in Architects Daughter, formula in `chalk-dim`, quantity right-aligned in Caveat.
- **Fine:** nothing. White text, no mark. Silence is the default state.
- **Low:** the quantity gets a yellow underline drawn twice (wobbly, 2px apart) and
  `low!` written after it.
- **Gone:** the *name* is struck through in pink, the quantity is boxed in pink, and
  `gone!!!` is written after it.
- Filter is chalk words on the top line — `all · low · gone · a-z` — active one
  underlined. Same behaviour as today's segmented control, no chips.
- **Tap** = log one standard use (the item's usual amount, from `last_use.dart`).
  The old quantity wipes, the new one writes itself in.
- **Long-press** = the item sheet, which comes up as a *slip of paper taped over the
  board* — one deliberately white, paper-coloured surface in the app, because a
  different material is how you signal "this is the form, not the board".
- **Swipe right** = log a custom amount (opens the dial), **swipe left** = restock.
  The dial becomes a chalk circle you drag around a circumference, with the amount
  written in the middle in Caveat.

### Quick log
Same engine (stage N entries, then commit the round), completely different body.
The board becomes a sheet of ruled chalk lines. Each entry is a line you write:

```
NaOH      −2 g      ······   18 → 16
```

- Add an entry by tapping a chalk-drawn `+` on the next ruled line — the item picker
  is the shelf list, condensed to one column.
- Voice input writes the spoken words onto the board in Caveat as if dictated, then
  resolves them to items with a blue underline when it matched.
- **Commit** = "wipe the bench": a dust band sweeps the board and the entries become
  tallies in Today.
- Any entry that fails server-side stays written in pink with a `?` beside it — never
  silently dropped.

### Copilot
Unchanged brain, new body. You write or say a command; it appears in chalk, then the
reply is *written under it* with a `ChalkArrow` pointing at whatever item it's talking
about. Confidence reads visually instead of numerically: certain = a solid underline,
"probably" = dashed, "I'm guessing" = a question mark drawn next to it in yellow.

### Scanner
The camera feed cannot be chalked, so it doesn't try to be. It becomes **a photo taped
to the board**: the preview sits in a white paper frame, tilted 1°, with two pieces of
tape. When something matches, the card that appears beneath it is ordinary chalk. This
is the honest solution — pretending a live camera is a blackboard is how you get an app
that looks like a screenshot of one.

### Reports
- Month chooser = chalk-written month names along the top, the chosen one underlined.
- Usage chart = `ChalkBar`s on a hand-drawn baseline, same primitives as Today.
- Order plan = a **shopping list in a `ChalkBox`**: tap to check an item off with a
  hand-drawn tick, and it gets a line through it. Share as plain text works as-is.
- CSV/PDF export keeps the paper theme (white board, black ink, mono where machine-read).

### Sessions
A session is **a box drawn around part of the board** — literally the way a teacher
sections off a blackboard. `ChalkBox` with the class name in Caveat at the top-left
corner of the box, entries written inside it, and ending the session wipes the box
while the tallies stay.

### Settings
Chalk-written list, one row per setting, each a hand-drawn underline on tap.
Adds two things that the design makes cheap and the app currently lacks:
- **Board** — green / slate blue / near-black. One palette swap, and people want it.
- **Marker mode** — accessibility. Drops the grain, drops the double stroke, uses solid
  strokes at full opacity and raises every minimum to 16px. Chalk handwriting at 400%
  brightness is a real legibility risk for low-vision users; this is the escape hatch.

## 7. States the design has to earn

- **Empty board:** nothing is wrong, so nothing is red. A chalk doodle of a beaker and
  one line — "nothing on the board yet" — plus three one-tap starter reagents.
- **Offline:** blue chalk at the top, `3 marks not on the server yet`. Everything stays
  usable. Today's tallies get a faint dashed underline while unsynced.
- **One bad mark:** when an outbox operation is permanently rejected (P0 #1 from the
  review), it appears as one line in pink in Today with `this mark won't go through`
  and a tap-to-wipe. Currently it silently wedges the whole queue.
- **Long names:** two lines max then ellipsis. Handwriting wraps badly, so no name ever
  gets three lines — the formula line is sacrificed first.
- **Gestures are never the only way in:** every swipe/long-press has a visible tap
  equivalent inside the paper sheet.

## 8. Code impact

**Untouched:** `inventory_repository.dart`, `providers.dart`, `models.dart`,
`local_database.dart`, `item_view.dart`, `error_text.dart`, `app_config.dart`,
`home_metrics.dart`, `monthly_report.dart`, `order_list.dart`, `report_pdf.dart`,
`closed_months.dart`, `report_organization.dart`, `copilot_brain.dart`,
`copilot_command.dart`, `last_use.dart`, `jar_metrics.dart`.

**Deleted** (Aurora's body, ~6,300 lines of presentation):
`app_theme.dart`, `aurora_theme.dart`, `aurora.dart`, `aurora_sheet.dart`,
`glass_jar.dart`, `jar_metrics.dart` (widget only, domain maths kept),
`aurora_motion.dart`, `write_in_*` assets, `aurora_home_screen.dart`,
`aurora_shelf_screen.dart`, `aurora_shelf_row.dart`, `aurora_quick_log_screen.dart`,
`aurora_dial_sheet.dart`, `aurora_add_item_sheet.dart`, plus every Aurora-specific test.

**Added:** `core/theme/chalk_theme.dart`, `core/widgets/chalk/*` (7 painters +
`ChalkFrame` + `GrainOverlay`), `assets/images/chalk_grain.png`, two new bundled fonts
with OFL licences, and one small **route table** (`app/routes.dart`) so notification
taps and the password-reset deep link have somewhere to land.

**Rewritten:** the 9 presentation screens + `app.dart`, `main.dart` (adds
`runZonedGuarded`), `settings_screen.dart`, `item_sheet.dart`, `edit_item_sheet.dart`,
`log_sheet.dart`, `action_sheet.dart`, `scanner_screen.dart`, `qr_labels_screen.dart`.

Also folded in from the review while those files are already open — this is the cheap
moment for them: outbox dead-letter (#1), delta-based correct/undo sync (#2),
`firstOrNull` instead of bare `firstWhere` (#17), exception-type connectivity check (#8).
Nothing structural like the log-window change (#3) — that's its own job.

## 9. Order of work

Landing in this order so the app builds and runs at every step:

1. Theme, grain, fonts, `ChalkFrame`, nav, the 7 painters + their tests.
2. Shelf + Today. **This is the moment you can actually judge it on a device.**
3. Quick log + all the sheets (the paper-sheet pattern is defined here).
4. Copilot, Scanner, Sessions.
5. Reports, Settings, Auth, route table.
6. Test rewrite, golden screenshots, CI, `DESIGN_AURORA.md` → `DESIGN_CHALK.md`.

---

## Status

### Phase 1 — landed
The foundation exists and is self-contained; nothing has been rewired yet, so the
app still runs Aurora while this settles.

- `lib/core/theme/chalk_theme.dart` — `ChalkPalette` (a `ThemeExtension`), three
  board skins, marker mode, `ChalkType` scale, `ChalkTheme.dark()`, and
  `toLabPalette()`, the bridge that lets the 106 existing `context.lab` call
  sites survive the switch one screen at a time.
- `lib/core/widgets/chalk/chalk_geometry.dart` — seeded path builders: line,
  double underline, rect, ellipse, tally, hatch, arrow, squiggle, plus
  `chalkPartial` for the write-on animation. Pure functions, no widgets.
- `lib/core/widgets/chalk/chalk_marks.dart` — one `ChalkPainter` doing the
  double-pass chalk stroke, and the widgets: `ChalkUnderline`,
  `ChalkDoubleUnderline`, `ChalkStrike`, `ChalkBox`, `ChalkCircle`, `ChalkTally`,
  `ChalkBar`, `ChalkArrow`, `ChalkSquiggle`, `ChalkTick`, `ChalkWriteIn`,
  `ChalkGrain`, `ChalkSmudges`.
- `lib/core/widgets/chalk/chalk_frame.dart` — `ChalkBackdrop`, `ChalkTitle`,
  `ChalkNote`, `ChalkNumber`, `ChalkWord`, `ChalkNav`, `ChalkTray`, `ChalkStick`.
- `assets/fonts/Caveat.ttf` + `ArchitectsDaughter.ttf` (subset to Latin: 394 KB
  → 164 KB and 42 KB → 34 KB), with their upstream OFL licences, declared in
  `pubspec.yaml`.
- `assets/images/chalk_grain.png` — a 128px seeded dust tile, generated rather
  than downloaded, so it is reproducible.
- `test/chalk_theme_test.dart` — pins every hex, measures contrast on all three
  boards, keeps `chalkDim` at 62% by asserting the 50% version *fails*, checks
  the Aurora bridge, and checks the fonts/licences/tile actually exist.
- `test/chalk_geometry_test.dart` — the determinism contract: same seed same
  mark, different seed different mark, no NaN at any box size, write-on
  monotonic, tallies capped.
- `test/chalk_marks_test.dart` — marks paint without eating taps, nav words are
  44px and announce selection, the eraser reports whether it can do anything.

**Verified by CI, not by me.** There is no Flutter/Dart SDK obtainable in this
sandbox (`storage.googleapis.com` is blocked), so every claim above was checked
by pushing to the PR and reading `flutter analyze` / `flutter test` output from
GitHub Actions. `flutter analyze --fatal-infos` is clean and the suite is green
there — `222 tests passed`, including 67 for the chalk layer — with
`flutter analyze --fatal-infos` reporting `No issues found!`. `dart format` is a
non-blocking step in CI, so the formatting of hand-written Dart remains
convention rather than proof. Across three builds the first real compile found
19 analyzer issues and 7 broken tests. All of them were mine, and two were
defects a reviewer would have called a design violation on sight; see the
decisions below.

### Decisions the code locked in
- **`chalkDim` is 62% alpha, not 50%.** At 50% it measures 4.34:1 on the green
  board and fails WCAG AA for body text. There is now a test that fails if
  someone "simplifies" it back.
- **JetBrains Mono is the fallback for chalk text.** Architects Daughter has no
  subscripts (`C₂H₅OH`), no `µ`, no `Ω`; mono has all of them. That was checked
  against the font binaries, not guessed.
- **No ✓ glyph anywhere.** Neither handwritten face carries it, and a typed
  check mark on a blackboard is the wrong object — `ChalkTick` draws one.
- **A lit chalk stick is denser chalk, not a glow.** The first version of
  `ChalkStick` was a rounded `AnimatedContainer` with a blurred shadow: rules 2
  and 4, broken by the tray that carries the whole status system. It is now a
  drawn `ChalkBar`; `lit` raises the alpha and a dead stick keeps its shape at
  30%, the way an erased line keeps a ghost. If someone reaches for `boxShadow`
  here, they are reaching for Aurora.
- **`Path` has no `isEmpty` on this SDK.** Emptiness is asked of the metrics
  (`chalkIsEmpty`). Do not "simplify" it to `getBounds().isEmpty`: a horizontal
  underline has real length and near-zero height, and a bounds test throws every
  underline away.
- **Contrast is measured through `Color.alphaBlend`, never by hand.** The first
  contrast helper read `Color.r/.g/.b`, which on this SDK are *premultiplied*, so
  alpha was applied twice and 62% chalk scored 1.43:1 instead of its true
  ~5.8:1. A test that fails for the wrong reason is worse than no test.
- **A banded mark is positioned by `box.top`, not by its own height.** The first
  `chalkLinePath` centred on `box.height / 2` and discarded `box.top`. Every call
  site passes a box starting at y=0 except the banded marks — so a strike-through
  in a 40px row painted at y≈3.5, across the top of the name instead of through
  it. The test that caught it was written as a sanity bound on wobble and found a
  coordinate bug instead. Wobble is now also clamped to the band's height: a line
  in a 3px strip cannot throw chalk 4px in either direction.
- **One shared `chalkDim` is set by the weakest board.** At 50% alpha chalk
  measures 4.31:1 on green and slate but 4.75:1 on the near-black night board,
  which passes. Night flatters every colour, so "we checked contrast on all three
  boards" is not the same as "we checked the board the user has". The test
  measures the worst board, and requires 50% to fail it.
- **A mark hugs its label, never its row.** `ChalkDoubleUnderline` and
  `ChalkStrike` paint over the box they are handed. Inside an `Expanded` that box
  is the whole column, so the yellow rule ran two inches past the name into empty
  board and the first render looked broken while all 67 chalk tests passed.
  Callers wrap the marked text in `IntrinsicWidth` + `Align(centerLeft)`. Unit
  tests cannot see this; the goldens exist because of it.
- **A selected nav word's underline belongs to the word.** It is inset 11px per
  side, not flush to the cell, because `ChalkNav` lays the words out in equal
  cells and a full-width stroke joins two neighbours into one word.
- **Semantics tests scope to the widget under test.** `find.byType(Semantics)`
  also matches the nodes `Scaffold` and `Material` insert, so `tester.widget`
  throws "Too many elements" — and even when it resolves, it can prove the
  framework's announcement rather than ours.

### Phase 2a/2b — landed
`app.dart` runs `ChalkTheme.dark()` with `ChalkBackdrop` in `MaterialApp.builder`,
and the bottom rail is `ChalkNav`. The bridge (`LabPalette` installed beside
`ChalkPalette`) is what let roughly a hundred screens that read `context.lab`
survive the switch untouched, and it is also a trap: the bridge maps the Aurora
tokens onto board colours, so `lab.bone` is now *the board itself*. Any text that
was light-on-dark by way of `lab.bone` is invisible. Use `chalk` for chalk, not
`bone`.

### Phase 2c — the shelf, and the rules it wrote

- **Silence is a state.** A fine item carries no mark at all. Low is a yellow
  double underline under the name plus the word `low!`; empty strikes the name
  through in pink, boxes the quantity and says `gone!!!`. Each state is a shape
  *and* a word, so marker mode and colour-blindness both still read. The accent
  dot and the `LOW`/`EMPTY` pill are deleted — a coloured circle whose colour was
  the only statement of a state is exactly what rule 3 retired.
- **Tone follows the count.** A zero never wears an alarm colour. `empty 0` in pink
  teaches a person to ignore pink, which is worse than having no pink at all. This
  governs the shelf's filter words, the tray's sticks and Home's legend, and it is
  the reason all three look like one system.
- **The tray is the undo.** No snackbars, no toasts: the eraser sits in the tray in
  one fixed place and *is always there*, dimmed when there is nothing to undo. An
  affordance that appears only when it works is an affordance nobody learns — the
  toast this replaced expired on a timer, so an undo missed while reading the list
  was simply lost. The sticks beside it carry the shelf's own counts: empty, low,
  and the changes the server refused.
- **`ChalkWord` needs bounded cells.** It draws its underline with
  `Positioned(left: 11, right: 11)` inside a `Stack`, which has no width to resolve
  against when a `Wrap` hands it unbounded space. Use it in `Expanded` cells, as
  `ChalkNav` does, or give it a width.

### Phase 2d — what a render taught about checking

The `aurora_home.png` render came out as a violet field with a header poking
through, and I called it a `GlassCard` regression. It was the harness: those shots
still wrapped their screens in the old `AuroraBackdrop`, which paints its gradient
*over* its child. Three rules came out of being wrong about that in public:

- **The harness must composite the way the app does.** The board now comes from
  `MaterialApp.builder` in the screenshots too. A host that layers differently is
  not a preview of the app.
- **`flutter test` has no fonts.** A glyph with no face is drawn as a filled box in
  the text colour, so a 48pt `1` becomes a solid white square covering its own
  rect. Every pixel test must load the faces first — one list, in
  `test/font_fixture.dart`, shared with the goldens. `MaterialIcons` is in it for
  the same reason: without it every `Icon` is a rectangle and looks like a design
  decision.
- **A screen is not done until something has looked at it.** `test/chalk_legibility_test.dart`
  rasterizes Home, the shelf and Quick log inside the app's real stack and requires
  ink inside each string's own bounding box, reporting the colour asked for, the
  opacity chain and whether the failure is "nothing painted" or "brighter than the
  word behind it". Unit tests find `Sodium hydroxide` in the tree; the tree is not
  the pixels, and 237 green tests coexisted with a blank screen for two weeks.

### Phase 2e — Quick log and Copilot removed, the history kept

Quick log (2,447 lines, a card deck for recording) and Copilot (a sentence parser
with a mic) are deleted, along with the deck's two preferences, its Settings section,
and — because nothing else listens any more — the `RECORD_AUDIO` permission and the
`speech_to_text` dependency.

What did not go is the *other* half of Quick log's job. It was the only screen that
listed past consumption events in order; Reports aggregates them and the shelf shows
one line per item. So `log` stayed in the nav and became `HistoryScreen`:

- **An event survives its item.** The name is resolved at render time and an unknown
  id still gets its row, saying 'an item no longer on the shelf'. Deleting a bottle
  must not delete the record of using it — which is also why no code in this change
  touches `consumption_logs`, the CSVs or the sync layer.
- **The verb is written.** `used · 83 d ago`, not a coloured dot. Same rule as the
  shelf rows: shape and colour only emphasise what the words already say.
- **Day headings are drawn, not boxed**, and wrapped in `Align(centerLeft)
  > IntrinsicWidth` so the rule ends where the date ends.
- **Undo takes two taps.** Reverting a week-old entry moves today's quantity, which is
  not obvious. The first tap arms the word (`undo` → `sure?`, yellow), the second
  commits, and arming another row disarms the first. No dialog, because the
  confirmation happens under the thumb that is already there.

Recording now happens on the item itself, which is the next change: the dial sheet
becomes one amount field and a Log button.
---
Task ID: 1
Agent: main (super-z)
Task: Build the full Lab Wizard app — a mobile-first chemistry lab inventory app with a "Notebook" design system, mock data layer (Supabase to be added later), all 7 screens (Login, Dashboard, Chemicals, Apparatus, Scanner, Reports, Settings) + bottom nav.

Work Log:
- Initialized fullstack dev environment (Next.js 16 + TS + Tailwind 4 + shadcn/ui base)
- Installed qrcode.react + html5-qrcode for QR generation/scanning
- Built Notebook design system in globals.css: cream/paper palette, warm dark-mode variant, hatched stock-bar fills, washi-tape strips, torn-paper edges, ruled-line inputs, circled hand-written buttons, highlighter accent, print stylesheet
- Wired three Google Fonts via next/font: Caveat (display), Kalam (body/data), Architects Daughter (item-name accent)
- Built mock data layer (lib/store.ts): Zustand + localStorage persistence, clean seam for Supabase swap later — types in lib/types.ts match the spec's data model exactly
- Built core Notebook primitives (components/notebook/): NotebookCard with irregular corners + per-card tilt + washi tape + paperclip, HandDrawnBar with hatched fill, SectionTitle with squiggle underline, CircledButton, RuledInput/Textarea, MarginNote with hand-drawn arrow, FilterPill, Highlighter, ActivityEntry, Modal shell with torn-edge top
- Built hand-drawn SVG icon set (flask, beaker, clipboard, scan, chart, home, plus, minus, QR, pencil, trash, sun, moon, arrows, star, package, squiggle, margin-arrow, paperclip)
- Auth screen: notebook card centered with tilt, big flask doodle, ruled-line email/password inputs, circled "sign in" button, red-ink error annotations, sign-up toggle
- Dashboard: handwritten date + greeting, ruled-paper search, 4 KPI notebook cards (2x2 grid) with washi tape + hand-drawn icons, 7-day activity chart with hatched bars (amber=used / green=added), circled quick-action buttons, recent activity feed, low-stock margin-note callout
- Chemicals screen: "chemicals shelf" title with squiggle, ruled search, all/low/critical filter pills, notebook cards with Architects Daughter names + Kalam formulas + hand-drawn bars + handwritten captions, washi tape on ~1/3 (cycled), margin notes on flagged items, paperclip on critical, FAB add button
- Chemical modals: Add, Detail (with QR view link), Consume, Restock, Edit (with delete), QR view — all as notebook-card overlays with torn-edge top, handwritten field labels, circled confirm buttons, backdating date picker with red-ink warning, 5-second undo toasts wired to sonner
- Apparatus screen + modals: same structure but no QR, no condition; categories (glassware/balances/heating/measurement/other); breakage form styled in red ink with "−1 unit" in Caveat
- Scanner screen: html5-qrcode dynamic import, hand-drawn dashed viewfinder, recently-scanned chips (localStorage-backed), manual search fallback that opens detail on click
- Reports screen: 12-month selector tabs, chemicals/apparatus toggle, ruled-paper table (Name | Stock | −Used | =Left with color-coded =Left), generate-report (window.print) + clear-month actions, print stylesheet renders clean PDF
- Settings screen: hand-drawn day/night theme toggle (next-themes), user info + sign out, about section with live counts, danger-zone reset
- Bottom nav: 5 tabs (home/chems/scan/gear/reports) with hand-drawn line doodle icons, scan tab elevated as circled center button, sticky to bottom with safe-area inset
- Wired everything in app/page.tsx: auth gate, tab switching, all modals, settings overlay, floating ⚙ button

Verification (Agent Browser):
- Auth screen renders → sign in with demo creds → dashboard loads
- Add chemical (HCl, 500 mL) → appears in chemicals list with "100% full — plenty ✓"
- Open detail → consume 50 mL with note → quantity drops to 450, status updates to "90% full", undo toast appears, activity feed shows "used 50 mL Hydrochloric acid — Jul 3"
- Reports tab: table shows HCl with Stock 450mL / −Used 50 / =Left 450mL
- Scanner: manual search for "hydr" returns HCl, clicking opens detail modal, item appears in "recently scanned"
- Dark mode toggle works (warm low-light variant, not flat invert)
- Mobile viewport (390x844) renders correctly
- Lint clean (0 errors, 0 warnings)
- No console errors after fresh reload

Stage Summary:
- Full app delivered: 7 screens + bottom nav + 10 modals, all in Notebook design language
- Mock data layer isolated in lib/store.ts — Supabase swap is a drop-in replacement of method bodies, no consumer changes needed
- All spec rules respected: apparatus has no QR/condition, no seed data, Kalam for data-bearing text, Caveat reserved for display, hatched fills + restrained decoration (tape on ~1/3, margin notes only on <50% stock), dark mode is warm variant not flat invert, print output clean/functional
- Files: globals.css (design system), lib/{types,store,utils}.ts, components/notebook/{icons,primitives,modal}.tsx, components/{bottom-nav,theme-provider}.tsx, components/screens/{auth,dashboard,chemicals,apparatus,scanner,reports,settings}-screen.tsx, components/modals/{chemical,apparatus}-modals.tsx, app/{layout,page}.tsx

---
Task ID: 2
Agent: main (super-z)
Task: Make the lab's records unlosable — audit the v2 Flutter app and the web app for anything that could delete, overwrite, double-apply, or silently strand a consumption log, and fix it.

Work Log:
- Removed the log cascade on item delete, both clients: `flutter_app_v2` `deleteItem()` no longer deletes `consumption_logs`, and the web `deleteChemical`/`deleteApparatus` no longer filter that item's history out of the store. The schema already keeps logs independent of items (item_id has no foreign key), which is what makes "an event survives its item" possible; the clients were working against it
- Removed the web "clear month" action and its `clearMonth` store method: it deleted a whole month of logs from the database and every device, with no copy left to print or re-derive. Reports are a view over the log, never its owner
- Fixed undo/correction double-apply across the online→queued handoff: both are two server writes (log row + quantity) with no transaction across them, so a dropped connection used to queue a replay of the half that had already landed. Each half is now recorded in the queued operation (`quantity_written`, `log_written`, `delta_written` via `LocalDatabase.markProgress`) and a replay finishes the change instead of repeating it
- Undo replay deletes the log first and skips the delta when the shelf was already restored; correction replay verifies the entry still exists (an undone entry is left alone rather than moving a quantity no log explains) and never credits a delta twice
- Outbox: a connectivity failure no longer consumes a retry attempt. Offline is not a rejection, so a long stretch without signal could previously march the whole queue into "stuck" and stop syncing it
- Refresh protection now covers *stuck* operations too (not just retryable ones), and protects the `log` payload of a queued undo, suppressing logs an offline undo removed so a pull-to-refresh cannot resurrect them
- `undoAction` now refreshes the pending/stuck counters and `fromCache` after queueing; Settings gained "Retry refused changes" wired to `stuckOperations`/`retryOperation`, so a change the server refused can be re-queued instead of only being reported
- Quantity shown after a log is read from the saved row (`cachedQuantity`) instead of re-derived by local arithmetic, so the screen and the ledger cannot disagree after a write from another device
- Low-stock notifications use a stable FNV-1a id (`stableNotificationId`) instead of `String.hashCode`, which is randomized per process in Dart and therefore could not replace or cancel yesterday's notification after a restart
- `isConnectivityError` moved to `core/error_text.dart` and checks exception types first, keeping the string fallback for wrapped errors; `friendlyError` and both controller error paths use it, so a server error is no longer reported to the user as "still offline"
- Added `test/connectivity_and_notification_ids_test.dart`

Stage Summary:
- Nothing in either client deletes a consumption log except undo (which puts the quantity back and is itself reversible by re-logging) — deletes are now confined to items
- Data safety over polish: no visual redesign in this pass, only the paths that could lose or double-count a record
- Not verifiable in this sandbox: no Flutter/Dart SDK, so `flutter analyze` / `flutter test` / `dart format` could not run here — CI (format, analyze --fatal-infos, test, goldens) is the validation path

---
Task ID: 3
Agent: main (arena)
Task: Port the chosen design — glass surfaces over a dark wallpaper — into `flutter_app_v2`, keeping the data layer untouched.

Work Log:
- Added `core/theme/glass_theme.dart`: a `GlassPalette` theme extension (base, three text tiers, hairline, one blue accent, the three stock signals), a radius scale, a type scale built on the bundled Outfit + JetBrainsMono faces, and `GlassTheme.dark()`
- `GlassTheme.dark()` installs `LabPalette` alongside `GlassPalette`, remapped to the glass ramp. That is the migration bridge: the ~40 screens still reading `context.lab` (auth, settings, scanner, history, reports, order plan, QR labels) arrive in the right colour without being edited, and can be converted to real panels one at a time
- Added `core/widgets/glass/glass.dart`: `GlassBackdrop` (four static light pools — static on purpose, a drifting wallpaper would repaint every blurred panel each frame), `GlassPanel` (blur + gradient + hairline + shadow), `GlassPill`, `GlassSegmented`, `showGlassSheet`, and `GlassToast` with an undo action
- Replaced the Chalkboard shell with `GlassShell`: wallpaper, quiet top bar with a live sync pill (queued / refused / synced), five tabs, floating glass tab bar. `HomeShell` is left in place as the rollback path
- `glass_today_screen.dart`: three stat tiles, needs-attention rows, refused/pending sync banner wired to `retryStuck()` and `refresh()`, recent activity
- `glass_stock_screen.dart`: one tab with chemicals on the left and apparatus on the right, search, All/Low/Empty filters, pull-to-refresh
- `glass_item_row.dart`: swipe both ways. Right uncovers Restock, left uncovers Use, and both drawers show 21-day consumption rather than an action-only strip. The drawer paints over the row because two translucent panels stacked the other way let the row's text show through the buttons
- `glass_item_sheet.dart`: the amount is typed, never preset — a 42pt field with the keyboard up, quick picks as shortcuts, a live "after this" line, and a refusal when the amount exceeds what is on the shelf. Confirm writes through the existing `applyAction` and offers undo through the existing `undoAction`, so the outbox and journal rules are unchanged
- `glass_usage.dart`: usage totals and daily buckets, restocks excluded, breakage counted
- Swapped `app.dart` to `GlassTheme.dark()` and `GlassBackdrop`, and pointed `_Gate` at `GlassShell`
- Added `test/glass_usage_test.dart`: window arithmetic, restock exclusion, per-item separation, daily bucket placement, both theme extensions present, panel renders, segmented switch reports taps

Stage Summary:
- The data layer is untouched: same providers, same repository, same outbox, same undo. This is a surface change only
- Scan, Journal and Report still render the old screens, now in the glass colour ramp — converting them is the next slice, and the app works in between
- Not verifiable in this sandbox: no Flutter/Dart SDK, so `flutter analyze` / `flutter test` cannot run here. CI (analyze --fatal-infos, test, APK) is the validation path
- Slice 2: `glass_journal_screen.dart` and `glass_report_screen.dart` replace the old Journal and Report tabs
  - Journal groups by day through `glass_day_groups.dart` (a pure helper, so the midnight-sensitive labels are testable), keeps an entry whose item is gone, keeps the verb as a word, and keeps two-tap undo — now wired to the existing `undoAction` with the error surfaced through a glass toast
  - Report draws from `buildMonthlyReport` and `ReportPdf`, the same pure function the PDF uses, so screen and paper cannot disagree. Month stepper (cannot walk into the future), shelf switch, three summary tiles, the five/six column table with the added column only when something was added, heaviest draws, and an export that pushes the existing `PdfPreview`
  - Added `test/glass_journal_grouping_test.dart`: day labels, newest-first ordering inside a day, every entry in exactly one group, and a future-dated entry still placed
- Remaining old surface: Scan. It keeps the camera screen and its `context.lab` colours for now
- Slice 3: `glass_scan_screen.dart` replaces the last old tab
  - The scanning rules are unchanged on purpose: same controller settings, same detection latch, camera stopped while the item panel is open and restarted in a `finally` even if that throws, torch preserved
  - The label → item rule was lifted out into `glass_scan_match.dart` so it could be tested: apparatus labels carry the row id, chemical labels carry the QR code (prefixed or bare), and anything unmatched returns null rather than a guess. Crossing the two id spaces is a test, because opening the wrong bottle from a correct scan is worse than not opening one
  - New surface: finder with glass corners, a sweep line that only runs when the tab is visible (a background tab must not repaint a camera), torch as a glass circle, and the hand-search fallback underneath
  - Added `test/glass_scan_match_test.dart`: both prefixes, bare codes, wrong id space, missing rows, empty shelf, empty read
- All five tabs are glass. What remains on the old surface are the routes reached from them (settings, order plan, QR labels, sessions), which still arrive in the glass colour ramp via the `LabPalette` bridge
- Slice 4a: the door, and Settings on glass
  - `glass_menu_sheet.dart`: tapping the ⋯ in the top bar opens Log a session, Order plan (with how many are due), Print QR labels, Settings and Sign out. This fixes a regression I introduced in the port — the old shell reached these from the home avatar and an overflow menu, and the glass shell had five tabs and no way out of them
  - `glass_settings_screen.dart`: account, appearance, alerts (with the blocked-notification explanations), sync and export, built on the same providers as before
  - Dropped on purpose: the chalk board-skin picker and the marker switch. They control the previous surface; on glass they would be three controls that visibly do nothing. The stored values stay in preferences, so nothing that reads them breaks
  - Moved the outbox sentence and the CSV into `settings/presentation/sync_summary.dart` and `inventory_csv.dart` so both are testable without a share sheet — `test/glass_settings_copy_test.dart` covers the three mutually exclusive outbox states and the spreadsheet escaping (a note starting with `=` is prefixed, quotes are doubled, so a comma in a name cannot shift a column)
  - `test/glass_menu_test.dart` opens the door in a widget test, checks every entry, walks into Settings and back, and checks a refused change is reported as refused rather than as uploading
- Slice 4b: the flows the port had lost — add an item, edit an item, remove one
  - Found by asking what would break before deleting the old shelf screens: the glass tabs could log against the shelf but never put anything on it. `glass_add_item_sheet.dart` and `glass_edit_item_sheet.dart` restore adding (name, formula or category, amount, unit, order level) and editing (all fields, plus removal)
  - Removal is two taps in place, not a dialog, and the second state says what survives: "its past entries stay in the Journal and in reports". `deleteItem` refuses while a queued write exists, and that refusal is surfaced as a toast rather than swallowed
  - The stock header's + button opens the add sheet for the pane you are looking at, so the form cannot be started for the wrong kind of item
  - The item panel's pencil opens the editor above it and closes the panel on the way back, so the row behind cannot keep showing a quantity that was just changed
  - `glass_controls.dart`: a glass field and the commit button, because Material's underline input was the one thing on these sheets that still looked like Material
  - `test/glass_add_item_test.dart`: the header opens a new-reagent sheet, an empty form is stopped by validation before any write, and a row → panel → editor → armed removal path
- Slice 4c: the old surface is deleted, and two things it still owned are ported first
  - **Found by reading before deleting:** `HomeShell` subscribed to low-stock notification taps and pushed the order plan. The glass shell never did, so since the port, tapping the alert opened the app and nothing else — the one-tap path from alert to order was gone. Restored in `GlassShell` (and the listener is removed in dispose, as before)
  - **Also found:** `closed_months.dart` — the store that freezes a signed-off month — was reachable only from the old reports screen. The glass report rebuilt every month from the logs every time, which silently retired the promise that an old entry cannot rewrite a sheet already on the wall. The glass Report now watches `closedMonthsProvider`, renders `frozenReport(...)` when a month is closed, and offers Close (two taps, freezing both shelves together) and Reopen. `test/glass_report_frozen_test.dart` proves it: a row that exists only in the frozen copy is what the screen shows
  - Deleted: HomeShell, and the old dashboard, history, reports, scanner, settings, shelf screen, shelf row, item sheet, log sheet, log amount sheet, action sheet, add sheet, edit sheet, `home_tabs.dart`, `usage_bars.dart`, plus the dead `motion`, `aurora_theme`, `aurora` widgets, chalk widgets, `glass_jar`, `home_metrics`, `last_use`
  - Deleted their tests too (aurora screens, shelf swipe, item sheet drag, usage bars, chalk geometry/marks, tab arrival, write-in, jar notch, home metrics, last use, screenshots, chalk legibility). A test for a screen that no longer exists is not coverage, it is a tax
  - Kept: `chalk_theme.dart`, because `AppPreferences.boardSkin` stores a `ChalkBoard` and dropping that is a preferences migration rather than a cleanup. `app_theme.dart` stays for `context.lab`, which the four remaining old screens (auth, session, QR labels, order plan) still read
  - 45 files in lib, down from 76. Every lib file is reachable from `main.dart`: checked by walking imports, not by eye
- Slice 5a: login, the order plan and the QR sheet move to glass
  - `glass_auth_screen.dart` replaces the last screen a person sees before the app: same three fields, same three validations, same two phases (form, "check your inbox"). The one change is that a refused sign-in now states the server's reason in a band above the button instead of as a stray line under the password field, where it read as a complaint about the password
  - `glass_order_plan_screen.dart`: the draft is unchanged in behaviour — it never touches stock, it is not saved, and the sweep over every controller before sharing is kept, because rows scroll off-screen and `validate()` only reaches mounted fields
  - `glass_qr_labels_screen.dart`: same sheet geometry (forty a page, five across, eight down), same skip when a chemical has no saved code, but it now says why those are skipped instead of only counting them
  - `glass_controls.dart` grew a password mode and a trailing slot for the eye toggle, so the auth screen uses the same field as every other sheet
  - `test/glass_auth_test.dart`: an empty form is stopped locally, a short password is refused without a sign-in call, and the sign-up mode adds the name field
- Slice 5b: session logging, and the last `context.lab` screen is gone
  - `glass_session_screen.dart` keeps the batch behaviour exactly: both shelves in one list, a filter that starts on All, one save that writes a chemical as a use and a piece of apparatus as a breakage, and a partial failure that leaves only the unsaved rows for a retry
  - **The ±1 buttons are deliberately gone.** "Never log a preset amount" is a standing rule, and a number that arrived by tapping is a number nobody chose. The amount panel is the same glass sheet as everywhere else, so it is typed
  - `test/batch_log_test.dart` was rewritten rather than deleted: it is the one test that proves a single save writes both shelves with the right verbs, through a fake controller and no database. It now drives the glass screen by typing two amounts
- Slice 5c: chalk is gone
  - `StockSignal` moved to `core/theme/stock_signal.dart`. It was the one piece of the old theme that was never about colour — the rule deciding whether a reagent gets reordered in time is domain logic that happened to be declared in a palette file
  - `AppPreferences` loses `boardSkin` and `markerMode`, along with both setters: they configured a surface that no longer exists. Stored keys are left on the device untouched rather than deleted, because a preference that is simply ignored is recoverable and a migration that rewrites storage on a hunch is not
  - The `LabPalette` bridge came out of `GlassTheme` — the reason it existed (screens still reading `context.lab`) stopped being true in 5b. A test now asserts glass is the *only* palette installed, so a second ramp cannot sneak back in unnoticed
  - Deleted: `chalk_theme.dart`, `app_theme.dart`, their two test files, and the two chalk fonts with their licences (Caveat, Architects Daughter) from `pubspec.yaml`. Outfit and JetBrains Mono stay; JetBrains Mono is also the fallback that renders the subscripts in C₂H₅OH
  - 44 files in lib, 22 test files, all reachable from `main.dart`

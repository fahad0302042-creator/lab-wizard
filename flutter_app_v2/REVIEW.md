# Lab Wizard 2 — review

Reviewed: everything under `flutter_app_v2/lib` (19,287 lines, 48 files), `test/`,
`pubspec.yaml`, `analysis_options.yaml`, the Android manifest + Gradle config, and
`.github/workflows/`.

**How this was reviewed, and its limits.** There is no Flutter/Dart SDK in this sandbox,
so I could **not** run `flutter analyze`, `flutter test`, or a build. Everything below is
from reading the code. CI (`flutter-checks.yml`) will validate any change.

**Verdict.** This is a strong app. The offline story is genuinely well designed: an
outbox keyed by user, an idempotent server RPC (`operation_id` dedupe, delta-based
quantity math, `FOR UPDATE` locking), refresh-merge protection so a pull-to-refresh
never reverts unsynced work, and sign-out that keeps the outbox (v1's P0 is fixed).
Domain logic is pure and test-pinned (Copilot brain, correction math, home metrics,
palette contrast). The remaining weak spots are the same family as v1's: sync edge
cases, unbounded data fetches, and a few UX gaps. Nothing here is a rewrite — it's a
list of targeted fixes.

---

## P0 — data loss / correctness

### 1. One poisoned outbox operation blocks the whole queue forever

`syncPending` (`lib/features/inventory/data/inventory_repository.dart`) stops at the
**first** failure (`break` in the catch). `attempts` is incremented via `markAttempt`
but nothing ever reads it.

So a single permanently-failing operation — an item deleted on another device, a
server-side validation error, a schema mismatch — wedges every later operation behind
it. The user sees "N changes waiting to sync" that never drains, with no explanation.

Fix: continue past non-connectivity failures (only stop on connectivity errors), and
dead-letter an operation after N attempts (e.g. move it to a `dead_letter` state and
surface it in Settings as "needs attention" with a discard option).

### 2. `correct_action` and `undo_action` sync writes absolute quantities

The `inventory_action` path is delta-based server-side (the RPC reads the current
quantity and applies ±amount — good). But the queued `correct_action` and `undo_action`
payloads store an absolute `quantity` computed at queue time, and sync writes it back
verbatim.

Sequence that loses data: correct a log offline (queued quantity = 7) → consume 3 more
offline (local = 4) → sync → the correction writes 7, wiping the later consume.

Fix: make both delta-based at sync time. Undo = apply the inverse delta of the
original action. Correct = apply (new effect − old effect) as a delta. Or recompute
the absolute value from the server's current quantity when syncing.

### 3. `refresh()` downloads the entire log history, every time

`refresh()` selects **all** rows from `consumption_logs` with no limit, and
`loadCached` loads them all into memory. A lab logging daily for a few years is
10k+ rows pulled on every pull-to-refresh and every app start. This gets slower and
heavier forever.

Fix: cap the cache window (e.g. last 13 months — enough for every report view) and
fetch older months on demand from Reports, or push aggregation server-side. At minimum,
paginate the fetch so a huge history doesn't block the first paint.

### 4. `.env` is tracked in git

The repo-root `.env` (containing `DATABASE_URL`) is committed. Even if the current
value is not a full credential, a tracked `.env` is how a real one ends up in history.
Gitignore it, and rotate the credential if the value was ever real.

---

## P1 — robustness / UX gaps

### 5. No forgot-password flow

`AuthController` has sign-in and sign-up only. A user who forgets their password has
no way back in from the app. Add `resetPasswordForEmail` plus the deep-link handling
to land the recovery session.

### 6. `deleteItem` requires a connection

Every other mutation is offline-capable; delete throws "requires a connection". For
consistency, enqueue a `delete_item` operation like the others. Related: delete has
no undo, while every other destructive action does — a delete-undo (restore from the
local cache) would match the app's own philosophy.

### 7. Errors are swallowed with a misleading message

`bootstrap` and `refresh` catch everything and report "Offline copy shown" — including
RLS misconfigurations, schema errors, and bugs. The user can't tell "no signal" from
"the server rejected this". Distinguish connectivity errors from the rest, and add a
`runZonedGuarded` in `main()` so uncaught async errors at least land in a local log
file instead of vanishing.

### 8. `_isConnectivityError` matches on error-message strings

`message.contains('socket')` etc. is fragile across Supabase/http versions. Check the
actual types (`SocketException`, `TimeoutException`, `ClientException`) instead.

### 9. Notification ids come from `String.hashCode`

`item.id.hashCode & 0x7fffffff` is not stable across app runs in Dart, so low-stock
notifications can't be reliably cancelled or replaced. Derive a stable id from the
item id (e.g. a small FNV-1a hash).

### 10. Report logo is stored base64 in SharedPreferences

A logo PNG can be hundreds of KB; SharedPreferences is for small key/value prefs and
reads/writes the whole file. Store the logo as a file under the app documents
directory and keep only the path in prefs.

---

## P2 — code health

### 11. Three files carry most of the complexity

`aurora_quick_log_screen.dart` (2,486 lines), `aurora_home_screen.dart` (1,818),
`copilot_screen.dart` (967). The Quick log `State` mixes gesture handling, the 3D
globe, the round ledger, and the undo toast. Splitting widgets out (globe, ledger,
card) would make the swipe logic testable in isolation.

### 12. State is mutated during `build` in Quick log

`_bench()` — called from `build` — mutates `_order` / `_canonical` / `_orderKey`
when the bench membership changes. It works because it never calls `setState`, but
it's fragile. Move the reconciliation into `didChangeDependencies` or a provider.

### 13. Screens bypass the palette

106 `Color(0x…)` literals outside the theme; the home tiles hardcode tints
(`Color(0xFFF59E0B)`) instead of using `lab.amber` etc. The design system claims
single-source-of-truth — screens should use it. A lint (`avoid hardcoded colors`)
or a review pass would keep it honest.

### 14. No `pubspec.lock` in v2

v1 commits its lockfile; v2 doesn't. CI builds can drift between runs. Commit it.

### 15. The riskiest code has no tests

23 test files cover domain logic well, but `InventoryRepository` (outbox, sync,
merge protection) and `LocalDatabase` have zero tests — exactly where v1's P0s
lived. `sqflite_common_ffi` + a fake Supabase client would cover the sync matrix
(offline → online, poisoned op, undo-after-queue, correct-after-queue).

### 16. Navigation is 16 ad-hoc `Navigator.push` calls

No route table, so no deep links — which the password-reset flow (#5) and
notification taps would both want. A small route table (or go_router) is enough at
this size.

### 17. Small things

- `CopilotBrain._clean` compiles a `RegExp` per character — precompile it.
- `firstWhere` without `orElse` in `applyAction` / `correctAction` throws a bare
  `StateError` if the item vanished — use `firstOrNull` + a friendly message.
- Repo root carries `download/` and `design_preview/` screenshots — move to a
  branch or LFS so the clone stays lean.

---

## What's already good (keep doing this)

- Idempotent, delta-based RPC with `operation_id` dedupe and row locking.
- Sign-out keeps the outbox; refresh protects pending items (both v1 P0s fixed).
- Pure, test-pinned domain logic: Copilot brain, correction math, home metrics,
  WCAG contrast.
- CI: analyze with `--fatal-infos`, tests, golden screenshots, APK builds.
- Accessibility: spoken labels on the nav pill, text-scale clamp, reduce-motion.
- Bundled fonts, no network font fetching; dark-only theme can't flash light.

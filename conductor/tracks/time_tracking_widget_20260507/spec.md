# Track Specification: Time Tracking Widget (MVP)

## Overview

Add the first feature to this fresh Angular app: a basic time-tracking widget on the home page. Users can start and stop a timer; on stop, an entry recording the elapsed duration is appended to a list shown beneath the widget, and the timer resets so the user can start another session. Each entry is individually deletable.

This is the foundation for a larger time-tracking and management app. The MVP intentionally omits persistence, editing, labels, cancel, pause, and timestamp display in entry rows — those land in explicit follow-up tracks once the core flow is in place.

## Objectives

1. **Routed home page**: Stand up a lazy-loaded route at `/` to serve as the foundation for further features. Replace the placeholder `App` template with `<router-outlet />`.
2. **Time-tracking core**: Build `TimerWidget` (single Start/Stop toggle + live HH:MM:SS display), `EntriesList` (newest-first list with per-row delete), and `TimeEntriesService` (root-provided, signal-backed entries store).
3. **TDD coverage**: Service unit tests and component tests written behavior-first using Vitest + Angular TestBed.

## Scope

### In Scope

- `src/app/app.routes.ts` — Add lazy-loaded route for `''` → `HomePage`
- `src/app/app.html` / `src/app/app.css` — Replace placeholder content with `<router-outlet />` and minimal global styles
- `src/app/app.spec.ts` — Trim to a smoke test once placeholder content is gone
- `src/app/app.ts` — Drop the unused `title` signal if no longer referenced
- `src/app/home/home.ts` (+ optional spec) — Page shell composing the timer + entries list
- `src/app/time-tracking/timer-widget.ts` (+ spec) — Single Start/Stop toggle + live HH:MM:SS display
- `src/app/time-tracking/entries-list.ts` (+ spec) — Renders entries, per-row delete, empty-state
- `src/app/time-tracking/time-entries.ts` (+ spec) — `TimeEntriesService`, signal-backed, `providedIn: 'root'`
- `src/app/time-tracking/time-entry.ts` — `TimeEntry` interface
- `src/app/time-tracking/duration-format.ts` (+ spec) — `formatDurationMsAsHHMMSS()` helper used by both timer and list

> Naming convention: follow whatever the project already uses. Existing files in `src/app/` use the Angular v20+ style (`app.ts`, `app.config.ts`, no `.component`/`.service` suffix). New files should match that style. If a particular file has a spec test suite, place it beside the source file with a `.spec.ts` suffix.

### Out of Scope (explicitly deferred to follow-up tracks)

- Persistence (localStorage, IndexedDB, server) — entries are lost on reload, by design
- Cancel / discard a running timer — Stop always saves
- Pause / resume timer
- Multiple concurrent timers
- Editing entries (duration, timestamps, labels)
- Labels / tags / categories on entries
- Showing timestamps in entry rows — `startedAt` / `endedAt` are captured but not rendered yet
- Daily / weekly aggregates, totals, export, charts
- Undo on delete
- Confirmation dialogs / toasts
- Visual polish beyond a clean, accessible default

## Success Criteria

1. From a clean clone, `npm install && ng serve` shows a working home page at `/` with a Start button and an empty-state message.
2. Clicking Start begins ticking; the display updates every second in `HH:MM:SS` format and is drift-corrected (computed from `Date.now() - startedAt` on each tick, not by accumulating tick deltas).
3. Clicking Stop appends an entry to the list, the timer display returns to `00:00:00`, and the button label returns to "Start".
4. The list shows newest entries first; each row shows the duration as `HH:MM:SS` and a delete button with an accessible label.
5. Clicking delete removes only the targeted entry from the list immediately. Other entries are unaffected.
6. With zero entries, an empty-state message is shown (e.g., "No time entries yet — start the timer above to log your first.").
7. Basic accessibility holds:
   - All controls are keyboard-reachable with visible focus
   - Buttons have accessible names
   - The running timer is **not** in an `aria-live` region (would announce every second — hostile to screen readers)
   - The entries list region may use `aria-live="polite"` so additions/removals announce
8. `ng build` passes with zero errors and `ng test` passes with no failing tests.
9. Service unit tests cover: empty initial state, add appends with unique id, newest-first ordering, remove by id, remove non-existent id is a no-op.
10. `TimerWidget` tests cover (with fake timers): initial render, Start → tick advances display, Stop → calls service with `{ durationMs, startedAt, endedAt }`, post-stop reset, repeated Start→Stop cycles produce multiple entries.
11. `EntriesList` tests cover: empty-state renders, two seeded entries render newest-first with formatted durations, click delete removes only that entry.

## Constraints

- Follow `AGENTS.md` strictly:
  - Standalone components only; never set `standalone: true` (default in v20+)
  - `signal()`, `computed()`, `input()`, `output()` — no decorators for I/O
  - `ChangeDetectionStrategy.OnPush` on every component
  - Native control flow (`@if`, `@for`, `@switch`) — no `*ngIf` / `*ngFor` / `*ngSwitch`
  - `class` / `style` bindings — never `ngClass` / `ngStyle`
  - `inject()` instead of constructor injection; service uses `providedIn: 'root'`
  - Host bindings via the `host` object, never `@HostBinding` / `@HostListener`
  - No `any` — use `unknown` if a type is uncertain
  - Use `update()` / `set()` on signals — never `mutate()`
  - Prefer inline templates for these small components
- Follow `WORKFLOW.md` for task lifecycle (`[ ]` → `[~]` → `[x]` with short SHA), commit format (`<type>(<scope>): <description>`), and PR conventions.
- **TDD is required**: write a failing test before its implementation, then implement to make it pass. Tests must verify observable behavior (rendered DOM, public signal values, emitted outputs, public service contract) — never spy on private methods or assert on private fields. Tests should survive an internal refactor without changes.
- One feature branch (`feat/time_tracking_widget_20260507`) and one PR for the entire track. Phases are session boundaries; commits stack onto the same branch and the same PR.

## Risks

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| `setInterval` drift / pause when tab is inactive yields wrong elapsed | Medium | Low (UX only) | Compute elapsed from `Date.now() - startedAt` on every tick; the interval is purely a redraw trigger, not an accumulator |
| Tests become coupled to component internals (e.g., reading private signals or spying on private methods) | Medium | Medium (refactor pain) | Drive tests via DOM events (`button.click()`) and rendered output / public service signals only |
| Stale `setInterval` continues after component destruction (memory leak in tests and in nav) | Medium | Low | Use `DestroyRef` + cleanup, or an `effect()` with cleanup; clear interval in both `stop()` and on destroy |
| Routing introduction breaks existing `app.spec.ts` (asserts `<h1>` text from placeholder) | High | Low | Replace the placeholder test with a minimal smoke test asserting App renders a `<router-outlet>`; remove unused `title` signal |
| `crypto.randomUUID()` not available in jsdom test environment | Low | Medium | Vitest + jsdom 28 supports it; if a specific test environment doesn't, isolate id generation behind a single private method so it can be replaced — but do not export the seam as part of the public API |
| First Stop fires before any tick (sub-second session) and produces a `00:00:00` entry | Low | Low | Acceptable for MVP — the entry is real and reflects the actual elapsed time; cancel-on-tiny-duration is explicitly out of scope |

## Key Code Areas

| Location | Purpose |
|----------|---------|
| `src/app/app.routes.ts` | Replace empty `routes` with a lazy route `''` → HomePage |
| `src/app/app.html` | Replace placeholder with `<router-outlet />` |
| `src/app/app.ts` / `app.spec.ts` | Drop unused title signal; replace title-rendering test with a smoke test |
| `src/app/home/home.ts` | Page shell composing TimerWidget + EntriesList; renders heading/landmark |
| `src/app/time-tracking/time-entry.ts` | `TimeEntry` interface (`id`, `durationMs`, `startedAt`, `endedAt`) |
| `src/app/time-tracking/time-entries.ts` | `TimeEntriesService` — signal store + `addEntry` + `removeEntry` + newest-first ordering |
| `src/app/time-tracking/timer-widget.ts` | Live HH:MM:SS display + single Start/Stop toggle button |
| `src/app/time-tracking/entries-list.ts` | Renders entries from service with per-row delete and empty-state |
| `src/app/time-tracking/duration-format.ts` | Shared `formatDurationMsAsHHMMSS()` helper |

## References

- `AGENTS.md` — Code style and architecture (signals, OnPush, standalone, native control flow, etc.)
- `WORKFLOW.md` — Task lifecycle, commit format, PR process
- Saved memory `feedback_tdd_behavior_tests.md` — TDD with behavior-focused tests is mandatory in this project

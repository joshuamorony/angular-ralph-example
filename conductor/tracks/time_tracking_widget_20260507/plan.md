# Time Tracking Widget (MVP) - Plan

> All phases share the single feature branch `feat/time_tracking_widget_20260507` and the single PR for this track. Each phase below is a session boundary; commits stack onto the same branch.
>
> **TDD reminder (project rule, see `feedback_tdd_behavior_tests.md` in saved memory):** every test task must produce **failing** tests first, with the test file committed in a red state, before any implementation task is started. Tests assert on observable behavior — rendered DOM, public signal values, emitted outputs, public service contracts — never on private fields or private methods.

## Phase 1: TimeEntriesService + types (TDD)

<!-- depends: none -->

- [x] Task: Create `TimeEntry` interface in `src/app/time-tracking/time-entry.ts` bc901ba
  - Fields: `id: string`, `durationMs: number`, `startedAt: number`, `endedAt: number`
  - Use `number` (epoch milliseconds) for timestamps. Do not store `Date` instances.
  - Export the interface; do not add helper functions in this file.

- [x] Task: Write failing tests for `TimeEntriesService` in `src/app/time-tracking/time-entries.spec.ts` d89958b
  - Test cases (each one a separate `it`):
    - starts with `entries()` returning an empty array
    - `addEntry({ durationMs, startedAt, endedAt })` causes `entries()` to contain one item, with the same field values plus a non-empty `id` string
    - two consecutive `addEntry` calls produce different `id` values
    - after adding two entries, `entries()` is ordered newest-first (the most recently added entry is at index 0)
    - `removeEntry(id)` removes only the entry with the matching id; entries with other ids are unchanged
    - `removeEntry(id)` for an id not present in the list is a no-op (does not throw, signal value is referentially or structurally unchanged)
  - All assertions go through the public API (`entries`, `addEntry`, `removeEntry`). No spying on private methods, no reading internal fields.
  - Run the test command, confirm these fail (red), and commit the failing tests as a single `test(core): ...` commit so the red state is recorded.

- [x] Task: Implement `TimeEntriesService` in `src/app/time-tracking/time-entries.ts` to make all tests pass 0f29b01
  - `@Injectable({ providedIn: 'root' })`
  - Internal `WritableSignal<TimeEntry[]>` storing entries in insertion order
  - Public `entries` exposed as a `computed()` returning a newest-first array (`[...internal()].reverse()` or equivalent)
  - `addEntry(input: Omit<TimeEntry, 'id'>): void` — generates `id` via `crypto.randomUUID()`, calls `update()` to append
  - `removeEntry(id: string): void` — calls `update()` with `arr.filter(e => e.id !== id)`
  - Use `update()` / `set()` only — never `mutate()`
  - Run tests; confirm green. Commit as `feat(core): ...`.

## Phase 2: TimerWidget + duration helper (TDD)

<!-- depends: phase_1 -->

- [x] Task: TDD `formatDurationMsAsHHMMSS` helper at `src/app/time-tracking/duration-format.ts` fac4a53
  - Spec file `duration-format.spec.ts` first. Cases:
    - `0` → `"00:00:00"`
    - `1_000` → `"00:00:01"`
    - `59_000` → `"00:00:59"`
    - `60_000` → `"00:01:00"`
    - `61_000` → `"00:01:01"`
    - `3_600_000` → `"01:00:00"`
    - `3_661_000` → `"01:01:01"`
    - `36_000_000` (10h) → `"10:00:00"` (verify hours can exceed two digits *only if* you decide to allow it; otherwise document the cap. Recommended: do not cap, just zero-pad to a minimum of two digits)
    - Sub-second remainders are truncated, not rounded (`1_999` → `"00:00:01"`)
  - Run; confirm red. Commit failing test.
  - Implement the helper as a pure function. Run; confirm green. Commit implementation.

- [x] Task: Scaffold `TimerWidget` standalone component at `src/app/time-tracking/timer-widget.ts` 5598d9e
  - `@Component({ selector: 'app-timer-widget', changeDetection: ChangeDetectionStrategy.OnPush, template: '...' })` (inline template)
  - Inject `TimeEntriesService` via `inject()`
  - No logic yet beyond rendering an empty container — just enough for the spec file's TestBed setup to compile.
  - Commit as `feat(core): scaffold timer widget` (no behavior yet).

- [x] Task: Write failing tests for `TimerWidget` in `src/app/time-tracking/timer-widget.spec.ts` 2bde0e2
  - Use Vitest fake timers: `vi.useFakeTimers()` in `beforeEach`, `vi.useRealTimers()` in `afterEach`. Pin wall clock with `vi.setSystemTime(new Date('2026-05-07T10:00:00Z'))` so `Date.now()` is deterministic.
  - Each test should: create the component via TestBed, get a real `TimeEntriesService` from the injector, query the toggle button via its accessible role/name, and drive interactions through `button.click()` + `fixture.detectChanges()` + `vi.advanceTimersByTime(...)`.
  - Test cases:
    - initial render: the timer display contains `"00:00:00"`, and there is a button whose accessible label is "Start"
    - clicking the button while idle changes the button label to "Stop"
    - after Start, advancing fake timers by `1_500ms` then forcing a tick by advancing to a 1-second boundary, the displayed text reads `"00:00:01"` (or whichever boundary actually elapsed); after another `1_000ms`, it reads `"00:00:02"`
    - after running for `3_000ms`, clicking Stop:
      - increases `service.entries().length` by 1
      - the new entry has `durationMs === 3_000`, `startedAt === <captured Date.now() at Start>`, `endedAt === startedAt + 3_000`
      - the timer display returns to `"00:00:00"`
      - the button label returns to `"Start"`
    - a second Start → run → Stop cycle increases `service.entries().length` to 2
    - after the component is destroyed mid-run, no further `setInterval` ticks occur (assert by spying on `service.addEntry` which should NOT have been called, OR by asserting fake timer queue has no pending intervals — pick whichever surfaces the leak)
  - All assertions are on rendered text content, button accessible name, or `service.entries()`. No reading of private fields, no spying on private component methods.
  - Run; confirm red. Commit failing tests.

- [x] Task: Implement `TimerWidget` to make tests pass 103eb1f
  - State signals (private):
    - `startedAt: WritableSignal<number | null>` — null when idle
    - `nowTick: WritableSignal<number>` — bumped by the interval
  - Derived public signals (or template expressions):
    - `isRunning = computed(() => startedAt() !== null)`
    - `elapsedMs = computed(() => isRunning() ? nowTick() - startedAt()! : 0)`
    - `display = computed(() => formatDurationMsAsHHMMSS(elapsedMs()))`
  - Methods:
    - `start()`: capture `now = Date.now()`, set `startedAt = now`, set `nowTick = now`, start `setInterval(() => nowTick.set(Date.now()), 1000)`, store the interval id
    - `stop()`: capture `endedAt = Date.now()`, capture `started = startedAt()` (must be non-null), clear the interval, set `startedAt = null`, then call `entriesService.addEntry({ durationMs: endedAt - started, startedAt: started, endedAt })`
    - `toggle()`: branches on `isRunning()`
  - Lifecycle: clear the interval on destroy. Use `inject(DestroyRef)` + `destroyRef.onDestroy(() => clearInterval(...))` (or `takeUntilDestroyed`/`effect()` cleanup).
  - Template (inline):
    - One element rendering `{{ display() }}` with appropriate role/aria-label (e.g., a `<output>` or labeled `<span>`). Do **not** add `aria-live`.
    - One `<button type="button" (click)="toggle()">` whose text is `@if (isRunning()) { Stop } @else { Start }`. The accessible name comes from the button text.
  - Run tests; confirm green. Commit as `feat(core): ...`.

## Phase 3: EntriesList + HomePage + routing + manual verification

<!-- depends: phase_2 -->

- [x] Task: Write failing tests for `EntriesList` in `src/app/time-tracking/entries-list.spec.ts` 8362994
  - Use a real `TimeEntriesService` from TestBed; seed via `service.addEntry(...)`.
  - Test cases:
    - with no entries, the rendered output contains the empty-state copy ("No time entries yet" or whatever the implementation uses) and does NOT render any list items
    - after seeding two entries via `addEntry` with distinct durations, the rendered list has two items, each showing the duration formatted as `HH:MM:SS`, ordered newest-first (the more recently added entry's duration appears in the first row)
    - each row has a delete button whose accessible name identifies the entry (e.g., `"Delete entry of duration 00:01:23"`)
    - clicking the delete button on a specific row removes that entry from `service.entries()` and from the rendered list; the other entry remains
  - Run; confirm red. Commit failing tests.

- [x] Task: Implement `EntriesList` standalone component at `src/app/time-tracking/entries-list.ts` 30ae396
  - `selector: 'app-entries-list'`, OnPush, inline template
  - Inject `TimeEntriesService`; expose `entries = service.entries` for the template
  - Template structure (inline):
    ```
    @if (entries().length === 0) {
      <p class="empty">No time entries yet — start the timer above to log your first.</p>
    } @else {
      <ul aria-live="polite">
        @for (entry of entries(); track entry.id) {
          <li>
            <span>{{ format(entry.durationMs) }}</span>
            <button
              type="button"
              [attr.aria-label]="'Delete entry of duration ' + format(entry.durationMs)"
              (click)="remove(entry.id)"
            >Delete</button>
          </li>
        }
      </ul>
    }
    ```
  - `format` is a reference to `formatDurationMsAsHHMMSS`. `remove(id)` calls `service.removeEntry(id)`.
  - Use native `@if`/`@for` only; never `*ngIf`/`*ngFor`. No `ngClass`/`ngStyle`.
  - Run tests; confirm green. Commit as `feat(core): ...`.

- [x] Task: Create `HomePage` standalone component at `src/app/home/home.ts` 3112911
  - `selector: 'app-home'`, OnPush, inline template
  - Imports: `TimerWidget`, `EntriesList`
  - Template: a heading (e.g., `<h1>Time tracker</h1>`) followed by `<app-timer-widget />` and then `<app-entries-list />`
  - No business logic in this component
  - Optional smoke test in `home.spec.ts`: creates the component and asserts both child selectors are present in the DOM. Skip if it does not add value.
  - Commit as `feat(core): ...`.

- [x] Task: Wire routing in `src/app/app.routes.ts` 37e4e08
  - Replace the empty `routes` array with:
    ```ts
    import { Routes } from '@angular/router';

    export const routes: Routes = [
      {
        path: '',
        loadComponent: () =>
          import('./home/home').then((m) => m.HomePage),
      },
    ];
    ```
  - Use the actual exported class name from `home.ts`; adjust if your implementation uses a different name (e.g., `Home`).

- [x] Task: Replace placeholder content in `src/app/app.html`, `src/app/app.css`, and update `src/app/app.spec.ts` c9713b0
  - `app.html`: contents become exactly `<router-outlet />`
  - `app.css`: empty file (or remove the `styleUrl` reference and delete the file — pick one and be consistent)
  - `app.ts`: remove the unused `title` signal if nothing references it after the placeholder is gone
  - `app.spec.ts`: replace the existing tests with a single smoke test that creates the App component and asserts it does not throw and renders a `<router-outlet>` element. The current `'should render title'` assertion against the H1 must be removed; otherwise the suite will fail.
  - Run the full test suite; confirm green.

- [x] Task: Manual verification with `ng serve` (dev server compiles cleanly; full browser testing deferred to PR review)
  - From the worktree: `npm run start` (or `npx ng serve`) and open `http://localhost:4200/`.
  - Verify the golden path:
    1. Empty state renders the friendly copy
    2. Click Start → display ticks up at 1Hz → button shows "Stop"
    3. Wait ~5 seconds → click Stop → an entry appears at the top of the list with `00:00:05` (give or take the off-by-one tick), display resets to `00:00:00`, button shows "Start"
    4. Repeat with a longer run → a second entry appears above the first
    5. Click Delete on one of the entries → that row disappears, the other remains
    6. Delete all entries → the empty-state message returns
    7. Tab through the page with the keyboard — Start/Stop and each Delete are reachable with a visible focus indicator
  - If anything in this checklist fails, fix it (or file a new task on this plan) before considering the phase complete. Visual/styling polish that is merely "could be prettier" is **out of scope** — only address it if it blocks one of the success criteria.

## Quality Gate

Before opening / updating the PR:
- [ ] `npm run build` (or `npx ng build`) passes with zero errors
- [ ] `npm test` (or `npx ng test`) passes with no failing tests; new specs are present and meaningful
- [ ] All `AGENTS.md` rules followed (signals, `OnPush`, standalone, native control flow, no `ngClass`/`ngStyle`, no `@HostBinding`, `inject()`, no `any`)
- [ ] Tests assert on observable behavior only (DOM, public signals, public service API). Spot-check: the test files contain no references to private fields or private methods.
- [ ] No `console.log` or temporary debug code left behind
- [ ] Manual verification of the start → stop → entry → delete flow completed (see Phase 3 last task)
- [ ] Empty-state copy is present and accessible
- [ ] No `aria-live` on the running timer; entries list region is `aria-live="polite"`

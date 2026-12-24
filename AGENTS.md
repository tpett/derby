# Derby

Derby is a native macOS SwiftUI app for running a Trail Life USA Worthy Derby (pinewood-derby-style racing on a 4-lane track): a management window on the race laptop and a read-only public window on the projector. The spec lives in `docs/`; where documents disagree the order is decisions → topic doc → screens → mockups. Mockups set the look, not the behavior.

## Never commit

- Real names or photos of children, the Trail Life USA logo, the national rules PDF, or `.derby` / `.sqlite` files.
- Fixtures are synthetic, with invented names, under `Tests/<Target>Tests/Fixtures/synthetic/`.

## Modules and rules

- Targets: `DerbyCore` (pure Swift), `DerbyStore` (GRDB), `DerbyTimer` (POSIX serial, no dependency), `DerbyEngine` (depends on the other three).
- Logic goes in `DerbyCore` as pure value types. No SwiftUI, AppKit, Cocoa or GRDB there; no SwiftUI or AppKit in the other targets.
- Times are integer µs and weights are integer hundredths of an ounce. No floating point on either path.
- Standings are computed, never stored.
- Accepted runs are never deleted.
- One command writes one transaction, with audit rows sharing a group_id.
- Put each engine command in its own `RaceEngine+<Area>.swift`.
- The v1 migration is shared; a new table or column means a new named migration.

## Implementer workflow (one bead per session)

- Work in `worktrees/<bead-id>` on branch `tpett/ai/<bead-id>-<slug>`.
- Write tests from the bead's "tests first" bullets and commit them failing before the implementation.
- Run `script/test` while working and `script/gate` before the PR.
- Commit with the eval `commit` helper. Subjects end with `[AI]`, matching the repo history.
- Do not touch files another bead owns. If the spec is ambiguous, stop and report it; do not guess.
- Spikes: throwaway code goes in `spikes/<name>/`, never imported, and the verdict goes in `docs/spikes/<name>.md`.

## Reviewer checklist (separate session)

- Every acceptance bullet has a test that fails without the change.
- Behavior matches the spec, using the precedence order above.
- Import boundaries and privacy rules hold.
- No stubs or TODOs.
- `script/gate` is green.
- Management UI has keyboard paths and disabled-with-tooltip states; public UI follows the 56/24 px rules.
- Comments follow ADR-LS-004.

## Commands

- `script/test [filter]`: `swift test`, optionally `--filter`.
- `script/gate`: the full gate, same script locally and in CI. `script/gate-selftest` proves the import-boundary and privacy checks fail on violations.
- `script/visual-qa`: renders every screen to PNGs in a run folder of its own and prints it (see `docs/visual-qa.md`); the gate renders only a few screens.
- `script/check-quiet-tests`: runs hosted app tests while polling the window server; fails if a DerbyApp window reaches a display or another app loses frontmost. The test host launches with `-derbyBackgroundHost YES` (no windows of its own), tests host views only in `QuietWindow`, and the Debug build's bundle id is `app.derby.Derby.test` (Release keeps `app.derby.Derby`), so a window manager can match it.
- `xcodegen generate`: from S2 on, builds the app project from `project.yml`.
- `xcode-select` may point at the Command Line Tools, which lack `Testing`. The scripts set `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` themselves; set it yourself for bare `swift` commands.

## Work tracking (beads)

Work is tracked with `bd`; the database is local, in the main checkout's `.beads/` (git-ignored), shared by every worktree. `bd ready` lists unblocked beads, `bd show <id>` the scope and tests-first bullets, `bd update <id> --claim` takes one, `bd close <id>` finishes it. Each bead is one slice from the build plan, implemented in its own worktree by one implementer and reviewed by a separate reviewer before merge. Close a bead only after its review is clean and the PR is merged. Do not use markdown TODO lists.

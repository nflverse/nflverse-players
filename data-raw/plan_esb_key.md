# Plan 1: `esb_id` as the internal key

Status: step 0 done (not merged yet). Do this before [Plan 2](plan_dcf_patches.md).

## How to work on this plan

Each step can run in a fresh session. Start by reading `AGENTS.md`, `PIPELINE.md` and this file. When a step is done, tick its box, add a line to the progress log at the end (date, PR or commit, anything the next session must know), and stop.

## Why

`gsis_id` is the primary key of the whole pipeline (basis, PFR/ESPN mappings, reconcile, manual overwrite file, checks, diff). But many players have no `gsis_id`, so basis uses their `esb_id` as a placeholder `gsis_id`. When a player gets a real `gsis_id`, everything keyed by the placeholder has to be moved. The code for that (`.translate_placeholder_gsis()`, `.translate_manual_keys()`, the placeholder exemption in `.check_dropped_players()`, the preference order in `.basis_resolve_gsis()`) caused several fixes: #25, #41, #42, "handle missing gsis_ids".

Findings (local raw roster cache 1974-2026 and the dry run basis of 2026-12-11):

| | |
|---|---|
| Raw roster rows | 116,308 |
| Raw roster rows without `esb_id` | 0 |
| Raw roster rows without `gsis_id` | 21,672 |
| `gsis_id` with more than one `esb_id`, or the other way round | 0 / 0 |
| Basis players with a placeholder `gsis_id` | 6,068 of 26,513 |
| ...of these, last season before 1990 (will never get a `gsis_id`) | 5,779 |
| PFR mapping rows keyed by a placeholder | 5,749 of 23,192 |
| ESPN mapping rows keyed by a placeholder | 132 of 18,085 |
| Basis players without `esb_id` (all from the `nflreadr::load_rosters()` supplement, 2020-2026) | 93 |
| ...of these, `esb_id` known by raw NGS files or nflreadr rosters | 0 |

## Goal

One key per player that doesn't change. Nothing moves when a player gets a `gsis_id`.

**The public output doesn't change:** same columns, same `gsis_id` values, placeholders included. Whether placeholder `gsis_id`s should become `NA` in the release is a separate, breaking decision and not part of this plan.

## Key design

- Don't store a new key column. Derive it: `.player_key(df) = dplyr::coalesce(esb_id, gsis_id)`. Every release can produce it, including releases from before the switch. That makes the migration and comparisons with old releases simple.
- The fallback to `gsis_id` covers the 93 players without `esb_id`.
- Only one key transition is left: a fallback player gets an `esb_id` later. `.translate_key()` handles it by looking up the `gsis_id` in basis. It replaces `.translate_placeholder_gsis()` (6,068 placeholders, other direction).

## Steps

- [x] **0. Prepare the tests (separate PR, before any refactoring).** Everything in this step must pass on the current code. Afterwards, a test may only change where it deliberately names the key.
  - **Unique `esb_id`s in all fixtures.** `new_basis()` defaults to `esb_id = "DOE000001"` and most tests only override `gsis_id`: `pfr_release_basis()` has 4 players with 1 distinct `esb_id`, `espn_release_basis()` 3 with 1. With `esb_id` as key they would collapse into one player, and tests would fail because of fixtures, not regressions. Check every `new_basis()` call in `tests/testthat/` (36 on 2026-12-11).
  - **One end-to-end test over two runs:** basis, PFR/ESPN, full dataset, then the player gets a `gsis_id` and everything runs again. The match is kept, the manual entry applies, no check fails.
  - **One test with a player without `esb_id`** (fallback key) in the mappings and the full dataset.
  - **`expect_named()` on the released full dataset**, so a key column that leaks into the release, or a lost column, fails.
  - **`players_diff()` can compare other columns** (name, birth date, ...), not only `validate_ids()`. Make it an option so the PR comment stays readable. Plan 2 needs this too (patches of other values).
- [ ] **A. Utilities** (`R/players_utils.R`). Add `.player_key()` and `.translate_key()`. Make the key part of the uniqueness checks (`validate_ids()` or an explicit check).
- [ ] **B. Mappings** (`R/players_reconcile.R`, `R/players_pfr.R`, `R/players_espn.R`)
  - `.reconcile_ids()`: rename `gsis_id` to `key`, logic unchanged. Update the header comment.
  - `.pfr_join()`, `.espn_join()`, `.pfr_fill_ids()`, `.espn_fill_ids()`, `.pfr_check_previous()`, `.espn_check_previous()`: use the key. Drop reason `gsis_not_in_basis` becomes `key_not_in_basis`.
  - `.previous_mapping()`: released mappings only have `gsis_id`. Translate it to the key through basis (a placeholder `gsis_id` already is the `esb_id`). From now on, released mapping files carry `esb_id` and `gsis_id`. The key is still derived.
  - `.manual_reserved_ids()`: translate through the key.
- [ ] **C. Full dataset** (`R/players_build_dataset.R`, `R/players_manual_overwrite.R`)
  - Join PFR and ESPN by key. OTC and NGS stay on `gsis_id`, PFF on `pff_id`, draft on `esb_id`/`pfr_id`.
  - The manual JSON stays keyed by `gsis_id` (Plan 2 changes the format, contributors shouldn't learn a new key twice). Translate to the key on read, replacing `.translate_manual_keys()`.
- [ ] **D. Checks and diff** (`R/players_check.R`, `R/players_diff.R`)
  - `.check_dropped_players()` and `.check_id_changes()` compare by key. The "placeholder moved" exemption goes away.
  - Keep `missing_gsis_id` (every row still has one). Add a check for a missing key.
  - `.check_manual()`: unknown keys and translation through the key.
  - `players_diff()` compares by key and keeps `gsis_id` and name as context.
- [ ] **E. Basis guard** (`R/players_basis.R`). Warn when the `gsis_id` of a key changes between releases (nothing enforces that an `esb_id` never changes; the data says it doesn't).
- [ ] **F. Tests**
  - Give every fixture player in `helper-fixtures.R` and `helper-releases.R` an `esb_id`.
  - Turn the existing placeholder tests into one behavior: a player who gets a `gsis_id` between two runs keeps their PFR/ESPN match and manual entry, and the reconcile report says "kept".
  - One test for a fallback player who later gets an `esb_id`.
- [ ] **G. Docs.** PIPELINE.md (key in "The big picture", step 2 and matching), roxygen of `players_basis_release()`, `players_pfr_release()`, `players_espn_release()`, `players_diff()`, `players_check()`, then `devtools::document()`.
- [ ] **H. Validation**
  1. `devtools::test()` (read the FAIL count).
  2. `Rscript build/pr_check.R`: no ID moves compared with the released data.
  3. `Rscript build/dry_run.R` (needs PFR/OTC secrets): PFR and ESPN reconcile reports show 0 changed or removed matches because of the migration, and `players_diff(released, dry)` shows only normal daily changes.
  4. Before/after on the same inputs: `.previous_mapping()` always loads the live release, so dry run inputs change every night. Run the dry run on master and on the branch on the same day, with cached raw data (`overwrite = FALSE`), and compare all columns of both results (the option of step 0), not only IDs. Expected: no difference.
- [ ] **I. Rollout.** One PR (steps A and D could go first on their own, they don't change results). After merging, start "Update Players Data" manually once with the default `max_change_share`, before the droplet's nightly run. The 5% gate is the safety net: a wrong migration releases nothing.

## Risks

- The first run reads mappings without `esb_id`. A wrong translation trips the 5% reconcile gate: noisy, not silent.
- Assumption: an `esb_id` never changes for a player. Step E makes a violation visible.

## Progress log

- 2026-12-11: plan written.
- 2026-12-11: step 0 added after reviewing the tests (shared fixture `esb_id`s, no test across runs, `players_diff()` only compares IDs).
- 2026-12-11: step 0 done on branch `esb-key-step0-tests` (not committed yet). `new_basis()` derives a unique `esb_id` from `gsis_id` unless one is given (placeholder `gsis_id` = `esb_id`). `local_release_env()` now prefers files written earlier in the same test, like a real dry run. `run_pipeline()` in `helper-releases.R` runs basis, PFR, ESPN and the full dataset; the test "matches and manual IDs survive a new gsis_id and a missing esb_id" runs it twice and covers the fallback player and `expect_named()` (combined into one test). It fails if `.translate_placeholder_gsis()` is a no-op (checked). `players_diff()` got `vars` for other columns. Not yet used in `build/pr_check.R`.

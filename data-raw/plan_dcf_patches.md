# Plan 2: DCF patches instead of the JSON overwrite file

Status: **done** 2026-12-11 (#49, #50, #51, #52). [Plan 1](plan_esb_key.md) is merged, so the file is converted once and keyed by `esb_id`.

## How to work on this plan

Each step can run in a fresh session. Start by reading `AGENTS.md`, `PIPELINE.md`, `.github/CONTRIBUTING.md` and this file. When a step is done, tick its box, add a line to the progress log at the end (date, PR or commit, anything the next session must know), and stop.

## Why

`inst/players_manual_overwrite.json` can only set IDs (`overwrite_ids()`), has no room for a reason or evidence, is easy to break (numbers vs. strings, commas, braces), and obsolete entries are only found by running `players_manual_ids_clean()` by hand. nflfastR (`inst/pbp_patches.dcf`, `R/helper_patch_pbp.R`) and nflverse-games (`inst/fixes.dcf`) use DCF patch files with one record per value, `from`/`to` and a reason. Use them as models.

Findings (2026-12-11): the JSON has 4,369 entries with 152 `pfr_id`, 64 `espn_id`, 1,910 `pff_id`, 3 `otc_id` and 3,607 `nfl_id` values. The `pff_id`/`nfl_id` entries are a bulk import from dynastyprocess (`data-raw/initial_manual_overwrite.R`), not hand-made fixes. Converted 1:1 they would be about 30,000 lines of DCF without a real reason, so they're handled first.

## Goal

- One record per value, with a reason.
- Patches of values other than IDs (birth date, names, ...).
- Obsolete patches are reported automatically.

## Format: `inst/players_patches.dcf`

```
# Lines that start with # are comments. One record per value.
esb_id: CAM123456
column: pfr_id
to: CampDJ01
reason: PFR lists him under a nickname
evidence: https://www.pro-football-reference.com/players/C/CampDJ01.htm

esb_id: SMI654321
column: birth_date
from: 1999-01-01
to: 1998-01-01
reason: wrong date in the NFL roster, team bio has 1998
evidence: https://...
```

- **Key:** exactly one of `esb_id` or `gsis_id`. `gsis_id` is only for players without `esb_id` (fallback key of Plan 1).
- **Required:** `column`, `to`, `reason`. Optional: `from`, `evidence`.
- `to: NA` removes a value (replaces `""`).
- **Allowed columns:** IDs `pfr_id`, `pff_id`, `espn_id`, `otc_id`, `nfl_id`, and an explicit list of other values, e.g. `birth_date`, `display_name`, `first_name`, `last_name`, `common_first_name`, `football_name`, `college_name`, `height`, `weight`. Never `esb_id`, `gsis_id`, `smart_id`.
- **Order:** sorted by key, then column. The reader enforces it.

## Rules for applying patches

- **ID patches:** no `from` (the reader rejects it). Always applied, and the IDs they assign stay reserved in reconcile, as today. If the automatic matching already produces `to`, the patch is obsolete (warning). This replaces `players_manual_ids_clean()`. Reason for the difference to nflfastR: the matching changes every night, so a `from` guard would silently stop applying "final word" fixes.
- **Patches of other values:** `from` required, nflfastR rule. Applied only if the current value equals `from`. If it equals `to`, the patch is obsolete. Otherwise a warning says it doesn't fit.
- **Patches are applied when basis is read, never stored in basis.** The PFR/ESPN matching needs a patched birth date. A basis that contains the patch would make it look obsolete, and `build/pr_check.R` builds from the released basis, so it wouldn't see new patches. Basis stays raw; `.basis_patched()` is used by the matching and `players_build_dataset()`.

## Steps

- [x] **0. Shrink the bulk (separate PR).** Run `players_manual_ids_clean()` (it only downloads, nothing is uploaded) and look at what's left of the `nfl_id`/`pff_id` entries. A few hundred: convert them like the rest. Thousands: keep them as a CSV crosswalk (`inst/players_id_crosswalk.csv`) with the rules of ID patches but no reason. Note the decision in the progress log.
- [x] **1. Reader** `.read_players_patches()`, modeled on nflfastR's `read_pbp_patches()`: abort on repeated fields (count fields, `read.dcf()` silently keeps the last one), unknown fields, missing required fields, invalid key format, columns that aren't allowed, `from` in ID patches, wrong order.
- [x] **2. Applying** `.apply_patches(df, patches)`: both kinds of patch, returns the result per patch (applied, obsolete, doesn't fit). Wire it into `.basis_patched()`, `.manual_reserved_ids()` and `players_build_dataset()`. Keep re-joining draft data after ID patches (`.join_draft()`).
- [x] **3. Checks.** Replace `.check_manual()` with `.check_patches()`.
  - Errors if new: two patches for the same key and column, one ID assigned to two players, invalid ID format, patch not applied.
  - Warnings: obsolete patch, patch that doesn't fit, unknown key.
  - "New" means not in the patch file of the base branch.
- [x] **4. Migration** `data-raw/json_to_dcf.R`: one record per JSON value, key translated from `gsis_id` to `esb_id`, `reason: migrated from players_manual_overwrite.json` (mention dynastyprocess where it applies). Verify that building with the JSON and with the DCF gives an empty `players_diff()`. Then delete the JSON.
- [x] **5. PR check and workflows**
  - `build/pr_check.R` and `.github/workflows/pr_check.yaml` read the base file from `origin/master`. While the base is still JSON (only in the converting PR), convert it with the migration code.
  - Path filter in `.github/workflows/dry_run.yaml`.
  - `pr_comment.yaml` runs from master only (`workflow_run`). Check that it doesn't name the file.
- [x] **6. Exported functions.** `players_manual_overwrite()`, `players_manual_ids_fetch()`, `players_manual_ids_clean()` change or go away. Use the `r-lifecycle` skill, or replace them directly if nobody outside uses them (no callers found in the local repos on 2026-12-11). Update the fallback GitHub URL, `README.md` function list, `devtools::document()`.
- [x] **7. Tests.** Reader errors as snapshots. One end-to-end test with an ID patch and a patch of another value through `local_release_env()`. One test each for obsolete and doesn't-fit. Adapt tests that read the JSON.
- [x] **8. Docs.** CONTRIBUTING ("Fix a wrong or missing ID": format, examples, reason/evidence, how to find the `esb_id`), PIPELINE.md ("Manual overwrites", mermaid diagram), AGENTS.md (rules about the JSON, sorting, `write_json`).
- [x] **9. Validation.** `devtools::test()`. `Rscript build/pr_check.R` on the converting PR: manual effect and difference to the released data are both empty. Patches of other values only show up if `pr_check.R` uses the option of `players_diff()` that compares other columns (Plan 1, step 0). A dry run, because reserved IDs reach the matching.
- [x] **10. Follow-up.** One PR with a real birth date patch to test the whole flow.

## Rollout

Three PRs: (1) step 0, (2) steps 1-7 and 9 with the migration and removal of the JSON, (3) docs if they aren't in (2).

## Progress log

- 2026-12-11: plan written.
- 2026-12-11: step 0. `players_manual_ids_clean()` removed 72 obsolete values (20 `pfr_id`, 52 `espn_id`; 4,369 → 4,304 entries). `build/pr_check.R`: 0 ID changes, only the 14 known `manual_unknown_keys`. The bulk didn't shrink: compared with the released `no_overwrites` data, all 3,607 `nfl_id` and 1,891 of 1,910 `pff_id` values fill gaps the automatic data leaves empty, mostly players whose careers ended before 2016, outside NGS/OTC coverage (6 `pff_id` differ from the automatic value, 13 have an unknown key). **Decision: thousands, so the bulk goes into the CSV crosswalk `inst/players_id_crosswalk.csv`** (columns: key, column, to; rules of ID patches, no reason). Suggested split for step 4: `nfl_id` and `pff_id` values that only fill a gap → crosswalk; everything else (all `pfr_id`, `espn_id`, `otc_id` values, removals, and `pff_id` values that differ from the automatic one) → DCF, so every real fix gets a reason.
- 2026-12-11: #49 merged (step 0).
- 2026-12-11: steps 1-8 on branch `dcf-patches`, one PR. Step 9: `devtools::test()` passes (199), R CMD check clean (the `:=` note in `.mapping_ids()` was there before); `Rscript build/pr_check.R` (base still JSON, converted with `json_to_patches()`): all checks pass, patch effect and difference to the released data both empty, only the 14 known unknown keys. The dry run on the PR is still open. Decisions that differ from or add to the plan:
  - Code in `R/players_patches.R`: `players_patches()` (exported, reads both files), `.read_players_patches()`, `.read_id_crosswalk()`, `.apply_patches()` (attaches `players_patch_results`), `.basis_patched()`, `.patch_reserved_ids()`. `players_manual_overwrite()`, `players_manual_ids_fetch()`, `players_manual_ids_clean()` removed without deprecation (no outside callers). `players_check()` and `players_build_dataset()` take `patches`/`old_patches` instead of `manual_ids`/`old_manual_ids`. The reconcile drop reason is `id_reserved_by_patch` now.
  - Crosswalk columns: `esb_id,gsis_id,column,to` (same keys as the DCF). 5,511 rows (3,607 `nfl_id`, 1,904 `pff_id`, including the 13 `pff_id` with unknown keys). The DCF has 153 records; each reason names the commit that added the value (`git log -S`), with the commit URL as evidence, or the dynastyprocess import.
  - `patch_not_applied` is always an error, like `manual_not_applied` before: otherwise data built without patches would pass with warnings only.
  - Patches that remove an ID are never obsolete: they keep a wrong match from coming back (the old cleanup kept them too; 8 such records).
  - Two patches of a player and column (also a `gsis_id` and an `esb_id` record of the same player) are an error if new; no rule which one wins.
  - Columns of other values: `birth_date`, `display_name`, `common_first_name`, `first_name`, `last_name`, `college_name`, `height`, `weight` (only basis columns; `football_name` isn't in basis).
  - `players_full_no_overwrites` contains the patches of other values (they come with the basis), not the ID patches.
  - `pr_check.R` reads the base files with `git show $PLAYERS_BASE_REF:...` (workflow sets `origin/<base>`). The JSON fallback (sources `data-raw/json_to_dcf.R`) is only needed until this PR is merged: remove it in a follow-up.
  - `data-raw/data_comparison_aj.R` still calls the removed functions (old one-off script, left as is).
- 2026-12-11: #50 opened. Dry run: 0 added/changed/removed IDs. Review round (own review and Ben's): the reader drops `#` lines before `read.dcf()` (it accepts comments only since R 4.6.0; Ben checked the approach on R 4.4.2); empty fields count as missing; the ESPN release test needs the patched basis (no test failed before if the matching read the raw basis); `pr_check.yaml` sets `safe.directory` (before, `git show` failed in the container and the base files were never read in CI, also in #47-#49), and the JSON fallback then gave an empty patch effect in CI too; docs say deleting an obsolete ID patch needs a dry run (it frees the reserved ID); the attribute is `id_patches_applied`. Ben approved b3f3da3.
- 2026-12-11: #50 merged. Follow-up PR removes the JSON fallback from `build/pr_check.R` (master has the patch files now); `data-raw/json_to_dcf.R` stays as a record and stops without the JSON.
- 2026-12-11: #51 merged (JSON fallback removed). Step 10 in #52: `birth_date` patches for Sauce Gardner, Jalen Graham, Zion Logue and Jonas Sanker (confirmed in nflverse/nflverse-rosters#103, ESPN agrees; part of #40, which stays open for 25 unconfirmed players with conflicting roster dates). The dry run showed all four ESPN matches moving to `full_name_dob` with unchanged IDs, the first proof on real data that the matching uses patched values. Basis takes the most common date over roster *rows* (Graham 3:2, the others are ties that go to the older date), so `patch_obsolete` will likely flag Gardner, Logue and Sanker once new roster rows come in. Plan done.

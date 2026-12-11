# Plan 2: DCF patches instead of the JSON overwrite file

Status: done. Obsolete manual IDs removed in #49, patch files and migration in #50, JSON fallback of the PR check removed in #51, first birth date patches in #52, all on 2026-12-11. The migration changed no released value: the data check, the dry run (PFR 23,192 and ESPN 18,085 matches kept) and Ben's independent comparison of all 5,664 values agree.

## Why

`inst/players_manual_overwrite.json` could only set IDs, had no room for a reason or evidence, was easy to break (numbers vs. strings, commas, braces), and obsolete entries were only found by running `players_manual_ids_clean()` by hand. nflfastR (`inst/pbp_patches.dcf`) and nflverse-games (`inst/fixes.dcf`) use DCF patch files with one record per value, `from`/`to` and a reason, and served as models.

## What was built

- `inst/players_patches.dcf`: one record per value with a `reason` (optional `evidence`), keyed by `esb_id` (`gsis_id` only for players without `esb_id`), sorted by key, then column. The migrated records name the commit that added the value. Format and rules: "Fix a wrong or missing value" in [CONTRIBUTING](../.github/CONTRIBUTING.md), "Patches" in [PIPELINE.md](../PIPELINE.md).
- `inst/players_id_crosswalk.csv`: the bulk import from dynastyprocess (3,607 `nfl_id`, 1,904 `pff_id`, mostly players who retired before 2016), which no automatic source provides. Works like ID patches, without reasons. Step 0 showed it can't shrink: nearly all values fill gaps.
- `players_patches()` reads both and aborts on malformed records, e.g. a missing empty line between records (`read.dcf()` silently keeps the last value of a repeated field, nflfastR #661). It drops `#` lines first: `read.dcf()` accepts comments only since R 4.6.0.
- ID patches have no `from`: they are always applied (in `players_build_dataset()`), and their IDs stay reserved in reconcile, because the matching changes every night and a `from` guard would silently stop "final word" fixes. Patches of other values (`birth_date`, names, `college_name`, `height`, `weight`) need `from`, nflfastR rule. They are applied whenever basis is read (`.basis_patched()`), so the matching sees them, but never stored in basis: a patched basis would make them look obsolete, and the PR check builds from the released basis.
- `players_check()`: `patch_*` checks replace `manual_*`. Obsolete patches, patches that don't fit and unknown keys are warnings, so `players_manual_ids_clean()` is gone (with `players_manual_overwrite()` and `players_manual_ids_fetch()`, no outside callers). `patch_not_applied` is always an error, so data built without patches can't pass. Patches that remove an ID are never obsolete: they keep a wrong match from coming back.
- `build/pr_check.R` reads the base patch files from `PLAYERS_BASE_REF` and also diffs the patched columns. `pr_check.yaml` marks the repo as `safe.directory`: before, `git show` failed in the container and the base files were never read in CI (#47-#49 too).

## Things to expect

- An obsolete ID patch may only look obsolete because it reserves its ID in the matching. Deleting one needs a dry run; the warning and CONTRIBUTING say so.
- `patch_obsolete` will likely flag the birth date patches of Sauce Gardner, Zion Logue and Jonas Sanker once new roster rows come in. Basis takes the most common date over roster rows, and for them the old and new date are tied (only Jalen Graham has a 3:2 majority for the old date). Then the records can be deleted.
- `patch_unknown_keys` lists 14 patches of players who are in no roster (13 crosswalk `pff_id`s, 1 `espn_id`). Kept on purpose: they apply once the player shows up.
- `players_full_no_overwrites` contains the patches of other values (they come with the basis), not the ID patches.

## Left open on purpose

- #40: 25 more players have conflicting roster birth dates that aren't confirmed yet.
- `data-raw/json_to_dcf.R` stays as a record of the migration (it stops without the JSON). `data-raw/data_comparison_aj.R` still calls the removed functions (old one-off script).

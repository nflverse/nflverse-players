# Plan 1: `esb_id` as the internal key

Status: done. Tests prepared in #46, refactor in #47, rolled out on 2026-12-11 with no ID changes (PFR 23,192 and ESPN 18,085 matches kept). Unblocks [Plan 2](plan_dcf_patches.md).

## Why

`gsis_id` was the key of the whole pipeline, but many players have none, so basis uses their `esb_id` as a placeholder `gsis_id` (6,068 of 26,513 basis players on 2026-12-11). When a player got a real `gsis_id`, everything keyed by the placeholder had to be moved, which caused several fixes (#25, #41, #42). Every raw roster row has an `esb_id`, and `esb_id` and `gsis_id` map one to one. Only 93 basis players (from the `nflreadr::load_rosters()` supplement, 2020-2026) have no `esb_id`.

## What was built

- The key is derived, never stored: `.player_key(df) = coalesce(esb_id, gsis_id)`. Old releases can produce it too. The public output is unchanged: same columns, same `gsis_id` values, placeholders included.
- `.translate_key()` handles the one remaining transition, a player without `esb_id` who gets one later. It replaces `.translate_placeholder_gsis()`.
- PFR/ESPN matching, reconcile, the full dataset joins, the manual overwrite file, `players_check()` and `players_diff()` use the key. Released mappings now carry `esb_id` next to `gsis_id`. The manual JSON stays keyed by `gsis_id` and is translated on read. See "The player key" in [PIPELINE.md](../PIPELINE.md).
- `players_check()` warns with `gsis_id_changes` when the `gsis_id` of a key changes. Manual entries for one player via placeholder and new `gsis_id` are a warning (the new `gsis_id` wins); the same `gsis_id` listed twice is an error.

## Assumptions to watch

- An `esb_id` never changes for a player. A violation shows up as a dropped player plus an added one in `players_check()`.

## Left open on purpose

- Whether placeholder `gsis_id`s become `NA` in the release: a breaking decision of its own.
- `players_manual_ids_clean()` still joins by `gsis_id`. It works, and Plan 2 replaces it.
- nflfastR could use `esb_id` instead of recoding player IDs to `gsis_id` (nflverse/nflfastR#669).

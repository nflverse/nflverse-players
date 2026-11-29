# Notes for Coding Agents

Read [PIPELINE.md](PIPELINE.md) first. It explains what this package builds and
how data flows from raw sources to the released players dataset.

## Never Upload by Accident

Release functions publish to public GitHub releases that nflverse users load.

- Only run `players_*_release()`, `players_build_dataset(release = TRUE)`,
  `.players_save()`, `.players_upload()` and the raw data functions inside
  `players_dry_run()` (or with `NFLVERSE_PLAYERS_DRY_RUN=true`). Dry runs write
  to `build/dry_run/`.
- Every upload must go through `.players_save()` / `.players_upload()` in
  `R/players_utils.R`. A test fails if any other function calls
  `nflversedata` directly.
- `data-raw/ngs_requests.R` (if present, it's untracked) overwrites
  `R/sysdata.rda`. Don't run it.

## Commands

```sh
Rscript -e 'devtools::test()'          # offline, ~10 s
Rscript -e 'devtools::document()'      # after roxygen changes
Rscript -e 'rcmdcheck::rcmdcheck(args = "--no-manual", error_on = "warning")'
Rscript build/pr_check.R               # data check of the current code + JSON, no secrets
Rscript build/dry_run.R                # full pipeline, needs PFR/OTC secrets
```

`devtools::test()` returns normally when tests fail. Read the `FAIL` count.

## Conventions

- Base pipe `|>`, `\(x)` for one-line lambdas, testthat 3.
- Run `air format` **only on files you changed**. Most of the repo is not
  air-formatted and reformatting it bloats diffs.
- New NSE variables go into `R/silence_nse_notes.R` (sorted).
- Tests run offline and must not depend on released data. Use the fixtures in
  `tests/testthat/helper-fixtures.R`. `local_release_env()` mocks downloads,
  the manual file, the current season and uploads for end-to-end tests of
  release functions.
- Test errors with `expect_snapshot(error = TRUE, ...)`. Keep temp paths out
  of snapshots (wrap noisy calls in `suppressMessages()`).
- `nflapi` and `nflverse.espn` are private and only suggested. Call
  `.check_private_package()` before using them. Never move them to Imports:
  fork PRs could no longer install the package.

## Design Rules

- PFR/ESPN mappings are **reconciled** with the previous release, not rebuilt.
  Don't add code that silently starts from scratch (e.g. when a download
  fails): previous matches would be lost for good.
- In `players_check()`, problems a change introduces are errors, problems that
  were already released are warnings.
- The manual overwrite file `inst/players_manual_overwrite.json` is sorted by
  `gsis_id` descending and written with `jsonlite::write_json(pretty = TRUE)`.
  `""` removes an ID. `players_manual_ids_clean()` drops entries that the
  automated mappings already produce.

## Workflows

- Required status checks on `master`: **"Check in R release"** and **"Check
  players data"**. Renaming these jobs or adding path filters to them blocks
  every merge. Update branch protection at the same time.
- Never run pull request code with secrets automatically (no
  `pull_request_target` with a checkout of the PR). Fork PRs get the
  no-secret data check. The dry run for forks is started manually after code
  review.
- `pr_comment.yaml` uses `workflow_run`, which only runs from the default
  branch. Changes to it can't be tested in the PR that makes them.
- `setup-r-dependencies` resolves all dependencies for its pandoc check, even
  with `dependencies: '"hard"'`. Jobs without a token need pandoc set up
  first or `install-pandoc: false`.

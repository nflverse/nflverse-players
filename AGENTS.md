## This package

<!-- Insert package-specific content here. use_tidy_agents() will preserve this section when updating the rest of the file. -->

Read [PIPELINE.md](PIPELINE.md) first. It explains what this package builds and how data flows from raw sources to the released players dataset.

### Never upload by accident

Release functions publish to public GitHub releases that nflverse users load.

- Only run `players_*_release()`, `players_build_dataset(release = TRUE)`, `.players_save()`, `.players_upload()` and the raw data functions inside `players_dry_run()` (or with `NFLVERSE_PLAYERS_DRY_RUN=true`) unless the user explicitly asks. Dry runs write to `build/dry_run/`.
- Every upload must go through `.players_save()` / `.players_upload()` in `R/players_utils.R`. A test fails if any other function calls `nflversedata` directly.
- `data-raw/ngs_requests.R` (if present, it's untracked) overwrites `R/sysdata.rda`. Don't run it.

### Matching and checks

- PFR/ESPN mappings are reconciled with the previous release, not rebuilt. Don't add code that silently starts from scratch (e.g. when a download fails): previous matches would be lost for good.
- In `players_check()`, problems a change introduces are errors, problems that were already released are warnings.
- Fix single wrong values with a record in `inst/players_patches.dcf`, not with player-specific code in the matching. Read the contribution guide (`.github/CONTRIBUTING.md`) first. One record per value with a reason, keyed by `esb_id` (`gsis_id` only for players without `esb_id`), sorted by key, then column (`players_patches()` aborts otherwise). ID patches have no `from`, patches of other values need one. `to: NA` removes a value. Don't add to `inst/players_id_crosswalk.csv` (bulk import without reasons). Obsolete patches show up as warnings of `players_check()`.
- Show the user which IDs a change moves (`Rscript build/pr_check.R` or `players_diff()`) and let them decide whether the change is intended.

### Private packages

`nflapi` and `nflverse.espn` are private and only suggested. Call `.check_private_package()` before using them. Never move them to Imports: pull requests from forks could no longer install the package.

### Workflows

- Required status checks on `master`: "Check in R release" and "Check players data". Renaming these jobs or adding path filters to them blocks every merge. Update branch protection at the same time.
- Never run pull request code with secrets automatically (no `pull_request_target` with a checkout of the PR). Fork PRs get the no-secret data check. The dry run for forks is started manually after code review.
- `pr_comment.yaml` uses `workflow_run`, which only runs from the default branch. Changes to it can't be tested in the PR that makes them.
- All jobs run in the `ghcr.io/nflverse/r-runner` image (see [nflverse/actions](https://github.com/nflverse/actions)). Packages that every job needs belong in the image's `packages.txt`, not in a job-time install step.

## Package development

### Key commands

```R
# Executing code
devtools::load_all()
code

# Tests (offline, ~10 s)
devtools::test() # all tests
devtools::test(filter = "^{name}") # tests for files starting with {name}
devtools::test_active_file("R/{name}.R") # tests for R/{name}.R
devtools::test_active_file("R/{name}.R", desc = 'blah') # single test with exact description "blah" (no regexp)

# Test coverage
devtools::test_coverage() # all files
devtools::test_coverage_active_file("R/{name}.R") # coverage for R/{name}.R from tests in tests/testthat/test-{name}.R

# Documentation
devtools::document() # redocument package

# Run complete R CMD check
devtools::check()
```

`devtools::test()` returns normally when tests fail. Read the `FAIL` count.

Data checks run outside the tests:

```sh
Rscript build/pr_check.R  # data check of the current code and patch files, no secrets
Rscript build/dry_run.R   # pipeline on real data (basis, PFR, ESPN, full dataset by default), needs the PFR secrets
```

While developing, run only the tests of the R files you change (`devtools::test_active_file()`, or `devtools::test(filter = ...)` for several files). Run the full suite with `devtools::test()` before you push (see Git).

### Running R

There are three possible ways to run code, listed in rough order of desirability:

- If you're running inside Posit Assistant or otherwise have an `executeCode()` tool available, use it to run code in a session that the user can also interact with.

- Otherwise, if an R REPL (e.g. `mcp__r__repl` or `btw::run_r`) is available, use that. Note that `mcp__r__repl` uses a sandbox that blocks network requests and reads/writes outside of the current directory.

- Otherwise, use `Rscript -e "code"`. On Windows, `Rscript -e` can segfault on multiline or complex code; in that case, write it to a temporary `.R` file and run `Rscript path/to/file.R`.

### Code style

- Follow the tidyverse style guide
- Run `air format` on the files you have changed, **not** `air format .`: most of the repo is not air-formatted yet, and reformatting it bloats diffs.
- Run `jarl check` on the files you have created. (notify the user if it isn't available on the local machine)
- Use the base pipe operator (`|>`), not the magrittr pipe (`%>%`).
- Use `\() ...` for single-line anonymous functions. For all other cases, use `function() {...}`.
- Put new column names used in dplyr verbs into `R/silence_nse_notes.R` (sorted).

### Test style

- Tests for `R/{name}.R` go in `tests/testthat/test-{name}.R`.
- Tests run offline and must not depend on released data.
- New behavior needs a test only if no existing test would fail when it breaks. Check first: the end-to-end tests of the release functions (`players_pfr_release()`, `players_espn_release()`, `players_basis_release()`, `players_build_dataset()`) cover most of the pipeline.
- Extend an existing test of the same function before adding a new one, and put a new test next to similar ones. Write one test per behavior, not one per edge case or bug fix.
- Don't compute the expected value with the formula of the code under test (the test passes even if the formula is wrong). Use known values or properties (ordering, bounds, invariants).
- Strive to keep your tests minimal with few comments.
- Never put code in a `test-{name}.R` file outside of a `test_that()` block. Instead, use `tests/testthat/helper-fixtures.R` (small fixtures, `local_release_env()`) or `tests/testthat/helper-releases.R` (fixtures for end-to-end tests of release functions).
- Use `local_release_env()` for end-to-end tests of release functions. It mocks downloads, the patch files, the current season, and fails the test on any upload.
- Avoid `expect_true()` and `expect_false()` in favor of a specific expectation with a better failure message. A few expectations in newer releases that you might not know about are `expect_all_true()`, `expect_all_equal()`, and `expect_r6_class()`.
- When testing errors and warnings:
  - Only use `expect_error()` or `expect_warning()` if the error or warning has a known class.
  - Generally, prefer `expect_snapshot(error = TRUE)` for errors and `expect_snapshot()` for warnings because these allow the user to review the full text of the output.
  - Keep temporary paths out of snapshots (e.g. wrap noisy calls in `suppressMessages()`).
- Avoid the `.package` argument to `local_mocked_bindings()`; this modifies the namespace of another package, which is not good practice. Instead create a mockable version of the function in the current package (see `.current_season()`, `.nflverse_save()` and `.nflverse_upload()` in `R/players_utils.R`). See `?local_mocked_bindings` for more details.

### Documentation

- Every user-facing function should be exported and have roxygen2 documentation.
- Internal functions should not have roxygen documentation.
- Wrap roxygen2 comments to 80 characters.
- Add new exported functions to the function list in `README.md`.
- Always re-document the package after changing a roxygen2 comment.

## Specialized skills

This project uses skills from [posit-dev/skills](https://github.com/posit-dev/skills). Claude Code offers to install them from `.claude/settings.json` when the folder is trusted. Other agents install them with `npx skills add posit-dev/skills --skill <name>`. If a skill named below isn't available, tell the user how to install it instead of working without it.

- Writing or changing tests? Use the `r-testthat` skill (the test style above takes precedence).
- Deprecating, superseding or renaming a function or argument? Use the `r-lifecycle` skill.
- Writing messages, warnings or errors with cli? Use the `r-cli` skill.
- Adding input checking to an existing function or writing a new exported function? Read `usethis::learn_tidy_skill("arg-checking")`.
- Reviewing a change? Use the `critical-code-reviewer` skill, and the `review-testing` skill for its tests.
- Creating a PR or addressing review comments? Use the `pr-create`, `pr-threads-address` and `pr-threads-resolve` skills.

## Git

- If the user asks you to commit, use markdown in the commit message, and don't line wrap.
- If the commit fixes an issue, include `Fixes #num.` on its own line.
- Only push when the user explicitly requests it, and run the full test suite (`devtools::test()`) first. Don't push if a test fails, unless the user decides so.

## Writing

- Use sentence case for headings.
- Use US English.

### Proofreading

If the user asks you to proofread a file, act as an expert proofreader and editor with a deep understanding of clear, engaging, and well-structured writing.

Work paragraph by paragraph, always starting by making a TODO list that includes individual items for each top-level section.

Fix spelling, grammar, and other minor problems without asking the user. Label any unclear, confusing, or ambiguous sentences with a FIXME comment.

Only report what you have changed.

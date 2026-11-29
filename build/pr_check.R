# Data checks for pull requests. Needs no secrets and no private packages, so
# it also runs on pull requests from forks.
#
# Builds the full dataset from the *released* components with the code and the
# manual overwrite file of the pull request, runs players_check() and writes a
# report with
#   1. the check results,
#   2. every ID that the changes of the manual overwrite file change,
#   3. a summary of all differences to the released dataset.
# The script fails if a check fails.
#
# It does not run the PFR and ESPN matching (that needs secrets). Use the
# "Dry Run Players Data" workflow for changes of the matching code.
#
# Environment variables:
#   PLAYERS_BASE_JSON  manual overwrite file of the base branch. Defaults to
#                      `git show origin/master:inst/players_manual_overwrite.json`
#   PLAYERS_CHECK_DIR  output directory (default build/pr_check)
#   GITHUB_STEP_SUMMARY  set by GitHub Actions, the report is appended to it
#
# Run locally with
#   Rscript build/pr_check.R

if (!"nflverse.players" %in% loadedNamespaces()) {
  if (
    file.exists("DESCRIPTION") && requireNamespace("pkgload", quietly = TRUE)
  ) {
    pkgload::load_all(quiet = TRUE)
  } else {
    library(nflverse.players)
  }
}

out_dir <- Sys.getenv("PLAYERS_CHECK_DIR", file.path("build", "pr_check"))
unlink(out_dir, recursive = TRUE)
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

read_manual <- function(file) {
  jsonlite::read_json(file, simplifyVector = TRUE) |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character))
}

base_json <- Sys.getenv("PLAYERS_BASE_JSON", "")
if (base_json == "") {
  base_json <- tempfile(fileext = ".json")
  status <- system2(
    "git",
    c("show", "origin/master:inst/players_manual_overwrite.json"),
    stdout = base_json,
    stderr = FALSE
  )
  if (!identical(status, 0L)) base_json <- ""
}
old_manual <- if (base_json != "" && file.exists(base_json)) {
  read_manual(base_json)
}
manual <- nflverse.players::players_manual_ids_fetch()

cli::cli_h1("Build dataset from released components")
old <- nflverse.players::players_download("full", local_first = FALSE)
new <- nflverse.players::players_build_dataset(
  release = FALSE,
  manual_ids = manual,
  check = FALSE
)

check <- nflverse.players::players_check(
  new,
  old = old,
  manual_ids = manual,
  old_manual_ids = old_manual
)

cli::cli_h1("Checks")
nflverse.players::players_check_report(check)

# The effect of the changes of the manual overwrite file: build the same data
# with the base version of the file and compare.
manual_effect <- if (!is.null(old_manual)) {
  base <- nflverse.players::players_build_dataset(
    release = FALSE,
    manual_ids = old_manual,
    check = FALSE
  ) |>
    suppressMessages()
  nflverse.players::players_diff(base, new)
}
released_diff <- nflverse.players::players_diff(old, new)

utils::write.csv(
  released_diff,
  file.path(out_dir, "released_diff.csv"),
  row.names = FALSE,
  na = ""
)
if (!is.null(manual_effect)) {
  utils::write.csv(
    manual_effect,
    file.path(out_dir, "manual_overwrite_effect.csv"),
    row.names = FALSE,
    na = ""
  )
}

md_table <- function(df, max_rows = 100) {
  if (nrow(df) == 0) {
    return("_none_")
  }
  shown <- utils::head(df, max_rows)
  # a "|" in a value would end the table cell
  shown[] <- lapply(shown, \(x) {
    gsub("|", "\\|", ifelse(is.na(x), "", as.character(x)), fixed = TRUE)
  })
  c(
    paste0("| ", paste(names(shown), collapse = " | "), " |"),
    paste0("|", strrep("---|", ncol(shown))),
    apply(shown, 1, \(r) paste0("| ", paste(r, collapse = " | "), " |")),
    if (nrow(df) > max_rows) {
      paste0(
        "\n_",
        nrow(df) - max_rows,
        " more rows in the workflow artifact._"
      )
    }
  )
}

errors <- sum(check$status == "error")
report <- c(
  "## Players data check",
  "",
  if (errors > 0) {
    paste0(":x: **", errors, " check(s) failed.**")
  } else {
    ":white_check_mark: **All checks passed.**"
  },
  "",
  nflverse.players::players_check_markdown(check),
  "",
  "### Effect of the manual overwrite changes",
  "",
  if (is.null(manual_effect)) {
    "_Base version of the manual overwrite file not available._"
  } else {
    md_table(manual_effect)
  },
  "",
  "### Differences to the released dataset",
  "",
  "Built from the released components, i.e. this includes code changes of",
  "this pull request but not changes of the PFR/ESPN matching.",
  "",
  md_table(nflverse.players::players_diff_summary(released_diff))
)
writeLines(report, file.path(out_dir, "report.md"))
summary_file <- Sys.getenv("GITHUB_STEP_SUMMARY", "")
if (summary_file != "") {
  cat(report, file = summary_file, sep = "\n", append = TRUE)
}
cli::cli_alert_info("Report written to {.path {out_dir}}")

nflverse.players::players_check_abort(check)
cli::cli_alert_success("All checks passed.")

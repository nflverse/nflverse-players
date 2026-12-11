# Data checks for pull requests. Needs no secrets and no private packages, so
# it also runs on pull requests from forks.
#
# Builds the full dataset from the *released* components with the code and the
# patch files of the pull request, runs players_check() and writes a report
# with
#   1. the check results,
#   2. every value that the changes of the patch files change,
#   3. a summary of all differences to the released dataset.
# The script fails if a check fails.
#
# It does not run the PFR and ESPN matching (that needs secrets). Use the
# "Dry Run Players Data" workflow for changes of the matching code.
#
# Environment variables:
#   PLAYERS_BASE_REF   git ref of the base branch, the patch files are read
#                      from it (default origin/master)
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

# A file of the base branch, NULL if it doesn't exist there
base_ref <- Sys.getenv("PLAYERS_BASE_REF", "origin/master")
git_show <- function(path) {
  file <- tempfile(fileext = paste0(".", tools::file_ext(path)))
  err <- tempfile()
  status <- system2(
    "git",
    c("show", paste0(base_ref, ":", path)),
    stdout = file,
    stderr = err
  )
  if (identical(status, 0L)) {
    return(file)
  }
  # e.g. the file doesn't exist on the base branch, or git refuses the repo
  # (safe.directory)
  cli::cli_alert_warning(
    "Can't read {.file {path}} of {.val {base_ref}}: \\
    {paste(readLines(err), collapse = ' ')}"
  )
  NULL
}

base_dcf <- git_show("inst/players_patches.dcf")
base_json <- if (is.null(base_dcf)) {
  git_show("inst/players_manual_overwrite.json")
}
old_patches <- if (!is.null(base_dcf)) {
  nflverse.players::players_patches(
    base_dcf,
    git_show("inst/players_id_crosswalk.csv")
  )
} else if (!is.null(base_json)) {
  # Only in the pull request that converts the manual overwrite JSON to the
  # patch files (remove after it is merged)
  options(json_to_dcf.functions_only = TRUE)
  source(file.path("data-raw", "json_to_dcf.R"), local = TRUE)
  json_to_patches(
    base_json,
    nflverse.players::players_download("basis", local_first = FALSE)
  )
}
patches <- nflverse.players::players_patches()

cli::cli_h1("Build dataset from released components")
old <- nflverse.players::players_download("full", local_first = FALSE)
new <- nflverse.players::players_build_dataset(
  release = FALSE,
  patches = patches,
  check = FALSE
)

check <- nflverse.players::players_check(
  new,
  old = old,
  patches = patches,
  old_patches = old_patches
)

cli::cli_h1("Checks")
nflverse.players::players_check_report(check)

# The effect of the changes of the patch files: build the same data with the
# base version of the files and compare. Patches of other values than IDs are
# compared too.
patch_vars <- names(nflverse.players:::.patch_value_columns())
patch_effect <- if (!is.null(old_patches)) {
  base <- nflverse.players::players_build_dataset(
    release = FALSE,
    patches = old_patches,
    check = FALSE
  ) |>
    suppressMessages()
  nflverse.players::players_diff(base, new, vars = patch_vars)
}
released_diff <- nflverse.players::players_diff(old, new, vars = patch_vars)

utils::write.csv(
  released_diff,
  file.path(out_dir, "released_diff.csv"),
  row.names = FALSE,
  na = ""
)
if (!is.null(patch_effect)) {
  utils::write.csv(
    patch_effect,
    file.path(out_dir, "patch_effect.csv"),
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
  "### Effect of the patch changes",
  "",
  if (is.null(patch_effect)) {
    "_Base version of the patch files not available._"
  } else {
    md_table(patch_effect)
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

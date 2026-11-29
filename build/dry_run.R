# End-to-end dry run of the players pipeline. Nothing is uploaded.
#
# Runs the selected component releases and the full dataset build with real
# data, writes all results to the dry-run directory, and compares the new
# dataset with the released one.
#
# Environment variables:
#   NFLVERSE_PLAYERS_DRY_RUN       output directory (default build/dry_run)
#   NFLVERSE_PLAYERS_DRY_RUN_STEPS comma separated components to rebuild
#                                  (default "basis,pfr,espn"). Components that
#                                  are not rebuilt are loaded from the release.
#                                  Possible values: basis, pfr, espn, otc, pff,
#                                  draft, ngs
#   PLAYERS_PFR_BASE, SCRAPEOPS_API_KEY  required for pfr
#   PLAYERS_OTC_PLAYERID_ENDPOINT, PLAYERS_OTC_API_KEY  required for otc
#
# Run locally with
#   Rscript build/dry_run.R
# or from an R session with pkgload::load_all() and source("build/dry_run.R")

if (!"nflverse.players" %in% loadedNamespaces()) {
  # CI installs the package; devtools/pkgload is only needed locally
  if (
    file.exists("DESCRIPTION") && requireNamespace("pkgload", quietly = TRUE)
  ) {
    pkgload::load_all(quiet = TRUE)
  } else {
    library(nflverse.players)
  }
}

dry_run_dir <- Sys.getenv("NFLVERSE_PLAYERS_DRY_RUN", "")
if (dry_run_dir %in% c("", "true", "1")) {
  dry_run_dir <- file.path("build", "dry_run")
}

steps <- Sys.getenv("NFLVERSE_PLAYERS_DRY_RUN_STEPS", "basis,pfr,espn") |>
  strsplit(",") |>
  unlist() |>
  trimws()
steps <- rlang::arg_match(
  steps,
  c("basis", "pfr", "espn", "otc", "pff", "draft", "ngs"),
  multiple = TRUE
)
# basis first, mappings depend on it
steps <- intersect(
  c("basis", "otc", "pff", "draft", "ngs", "pfr", "espn"),
  steps
)

# Components of an earlier dry run would be used as "previous" mappings and as
# build inputs. Start clean so the run compares against the released data.
unlink(
  file.path(dry_run_dir, c("players_components", "players", "reports")),
  recursive = TRUE
)
report_dir <- file.path(dry_run_dir, "reports")
dir.create(report_dir, recursive = TRUE, showWarnings = FALSE)

old_full <- nflverse.players::players_download("full", local_first = FALSE)
started <- Sys.time()
nflverse.players::players_dry_run(dir = dry_run_dir, {
  for (step in steps) {
    cli::cli_h1("Dry run: {step}")
    switch(
      step,
      basis = nflverse.players::players_basis_release(overwrite = TRUE),
      pfr = nflverse.players::players_pfr_release(),
      espn = nflverse.players::players_espn_release(),
      otc = nflverse.players::players_otc_release(),
      pff = nflverse.players::players_pff_release(overwrite = TRUE),
      draft = nflverse.players::players_draft_release(overwrite = TRUE),
      ngs = nflverse.players::players_ngs_release(overwrite = TRUE)
    )
    # a step that silently saved nothing would compare released data with
    # itself and pass
    component <- file.path(
      dry_run_dir,
      "players_components",
      paste0("players_", step, ".rds")
    )
    if (!file.exists(component) || file.mtime(component) < started) {
      cli::cli_abort(
        "Dry run step {.val {step}} didn't save {.path {component}}."
      )
    }
  }

  cli::cli_h1("Dry run: full dataset")
  # release = TRUE runs the release gate. If it fails, build again without
  # release to write the reports.
  build <- tryCatch(
    list(
      data = nflverse.players::players_build_dataset(
        release = TRUE,
        old = old_full
      ),
      error = NULL
    ),
    error = function(e) list(data = NULL, error = e)
  )
  build_error <- build$error
  new_full <- build$data
  if (is.null(new_full)) {
    new_full <- nflverse.players::players_build_dataset(
      release = FALSE,
      old = old_full
    )
  }
})

cli::cli_h1("Compare with released data")
diff <- nflverse.players::players_diff(old_full, new_full)
summary <- nflverse.players::players_diff_summary(diff)
utils::write.csv(
  diff,
  file.path(report_dir, "players_full_diff.csv"),
  row.names = FALSE,
  na = ""
)
utils::write.csv(
  summary,
  file.path(report_dir, "players_full_diff_summary.csv"),
  row.names = FALSE
)

check <- attr(new_full, "players_check")
nflverse.players::players_check_report(check)
cli::cli_alert_info("Rows: released {nrow(old_full)}, dry run {nrow(new_full)}")
print(summary)

reconcile <- list.files(
  report_dir,
  "_reconcile_report\\.csv$",
  full.names = TRUE
)
reconcile_md <- unlist(lapply(reconcile, function(f) {
  r <- utils::read.csv(f)
  counts <- table(factor(r$status, c("kept", "added", "changed", "removed")))
  sprintf(
    "| %s | %s | %s | %s | %s |",
    sub("_reconcile_report.csv", "", basename(f)),
    counts[["kept"]],
    counts[["added"]],
    counts[["changed"]],
    counts[["removed"]]
  )
}))
report <- c(
  "## Players dry run",
  "",
  paste("Steps:", paste(steps, collapse = ", ")),
  paste0("Rows: released ", nrow(old_full), ", dry run ", nrow(new_full)),
  "",
  nflverse.players::players_check_markdown(check),
  "",
  if (length(reconcile_md) > 0) {
    c(
      "### Reconcile",
      "",
      "| Mapping | Kept | Added | Changed | Removed |",
      "|---|---:|---:|---:|---:|",
      reconcile_md,
      ""
    )
  },
  "Full reports are in the workflow artifact."
)
writeLines(report, file.path(report_dir, "summary.md"))
summary_file <- Sys.getenv("GITHUB_STEP_SUMMARY", "")
if (summary_file != "") {
  cat(report, file = summary_file, sep = "\n", append = TRUE)
}
cli::cli_alert_info("Reports written to {.path {report_dir}}")

if (!is.null(build_error)) {
  cli::cli_abort("The release gate failed.", parent = build_error)
}
cli::cli_alert_success("Dry run passed all checks.")

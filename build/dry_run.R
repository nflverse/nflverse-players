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
  }

  cli::cli_h1("Dry run: full dataset")
  new_full <- nflverse.players::players_build_dataset(release = TRUE)
})

cli::cli_h1("Compare with released data")
old_full <- nflverse.players::players_download("full", local_first = FALSE)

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

check <- nflverse.players::players_validate(new_full, verbose = TRUE)
duplicated <- grep("^duplicated_", names(attributes(check)), value = TRUE)

cli::cli_alert_info("Rows: released {nrow(old_full)}, dry run {nrow(new_full)}")
print(summary)
cli::cli_alert_info("Reports written to {.path {report_dir}}")

if (length(duplicated) > 0) {
  cli::cli_abort("Dry run created duplicated IDs: {.val {duplicated}}")
}
cli::cli_alert_success("Dry run finished without duplicated IDs.")

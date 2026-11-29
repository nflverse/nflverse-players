#' Download Players Components
#'
#' Downloads players component files from the release tag `players_components`
#' of the nflverse-players repo. In dry-run mode (see [players_dry_run()]),
#' files that were written locally by a previous dry-run step are preferred
#' over released files.
#'
#' @param type One of `"full"`, `"basis"`, `"pfr"`, `"pff"`, `"otc"`, `"espn"`, `"draft"`, `"ngs"`, `"no_overwrites"`
#' @param local_first If `TRUE` (the default) and dry-run mode is active, a
#'   local file is used if it exists.
#'
#' @return A dataframe with players data
#' @export
players_download <- function(
  type = c(
    "full",
    "basis",
    "pfr",
    "otc",
    "pff",
    "espn",
    "draft",
    "ngs",
    "no_overwrites"
  ),
  local_first = TRUE
) {
  type <- rlang::arg_match(type)
  available_files <- c(
    "basis" = "players_basis.rds",
    "pfr" = "players_pfr.rds",
    "otc" = "players_otc.rds",
    "pff" = "players_pff.rds",
    "espn" = "players_espn.rds",
    "draft" = "players_draft.rds",
    "ngs" = "players_ngs.rds",
    "full" = "players_full.rds",
    "no_overwrites" = "players_full_no_overwrites.rds"
  )
  load_file <- available_files[[type]]

  dry_run_dir <- .dry_run_dir()
  local_file <- if (!is.null(dry_run_dir)) {
    file.path(dry_run_dir, "players_components", load_file)
  }
  if (isTRUE(local_first) && !is.null(local_file) && file.exists(local_file)) {
    cli::cli_alert_info(
      "Dry run: loading {.val {type}} from {.path {local_file}}"
    )
    out <- readRDS(local_file)
  } else {
    load_from <- file.path(
      "https://github.com/nflverse/nflverse-players/releases/download/players_components",
      load_file,
      fsep = "/"
    )
    out <- nflreadr::rds_from_url(load_from)
  }

  out |>
    .convert_ids() |>
    strip_nflverse_attributes()
}

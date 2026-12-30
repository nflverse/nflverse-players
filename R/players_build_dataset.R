#' Release Full Players Dataset
#'
#' Download all components of the players dataset and combine them to the full
#' dataset. The function runs [players_check()] and compares the result with the
#' released dataset. Nothing is released if a check fails.
#' Currently, the following components will be joined:
#' \itemize{
#'  \item{Basis data, containing basic player info and `gsis_id`}
#'  \item{PFR data, adding `pfr_id` (joined by `esb_id`, or `gsis_id` for
#'  players without `esb_id`)}
#'  \item{ESPN data, adding `espn_id` (joined like PFR data)}
#'  \item{OTC data, adding overthecap player IDs (`otc_id`) and `pff_id`
#'  (joined by `gsis_id`, or `nfl_id` if OTC has no `gsis_id`)}
#'  \item{PFF data, adding `pff_position` and `pff_status`}
#'  \item{Draft data, joined by `esb_id` (2008+ drafts) or `pfr_id` (older
#'  drafts)}
#'  \item{NGS data, adding `nfl_id` and NGS player info}
#' }
#'
#' Use [players_dry_run()] to build the dataset with `release = TRUE` without
#' uploading anything.
#'
#' @param release If `TRUE`, the function will upload the full dataset to the
#' release tag `players_components` of the nflverse-players and nflverse-data
#' repos. Aborts without uploading anything if a check fails.
#' @param old Released players data to compare with. If `NULL` and `release` is
#' `TRUE`, the released dataset is downloaded. Aborts if it can't be loaded.
#' @param patches Patches of single values, see [players_patches()].
#' @param check If `FALSE`, skip [players_check()]. Only possible if `release`
#' is `FALSE`.
#'
#' @return The full players dataset invisibly. The check results are attached
#' in the attribute `"players_check"`.
#' @export
players_build_dataset <- function(
  release = FALSE,
  old = NULL,
  patches = players_patches(),
  check = TRUE
) {
  if (isTRUE(release) && !isTRUE(check)) {
    cli::cli_abort("Can't release without checks.")
  }
  basis <- .basis_patched(patches, keep_results = TRUE)
  value_results <- attr(basis, "players_patch_results")
  attr(basis, "players_patch_results") <- NULL

  pfr <- players_download("pfr") |>
    .mapping_ids(basis, "pfr_id")

  pff <- players_download("pff") |>
    remove_duplicated("pff_id")

  espn <- players_download("espn") |>
    .mapping_ids(basis, "espn_id")

  draft <- players_download("draft") |>
    .draft_prepare()

  ngs <- players_download("ngs")

  otc <- players_download("otc") |>
    .otc_prepare(ngs)

  players_no_overwrites <- basis |>
    dplyr::mutate(key = .player_key(basis)) |>
    dplyr::left_join(pfr, by = "key") |>
    dplyr::left_join(espn, by = "key") |>
    dplyr::select(-key) |>
    dplyr::left_join(
      otc |> dplyr::select(gsis_id, pff_id, otc_id),
      by = "gsis_id"
    ) |>
    dplyr::left_join(
      pff |> dplyr::select(pff_id, pff_position, pff_status),
      by = "pff_id"
    ) |>
    .join_draft(draft) |>
    dplyr::left_join(
      ngs,
      by = "gsis_id"
    ) |>
    dplyr::relocate(nfl_id, pfr_id, pff_id, otc_id, espn_id, .after = esb_id) |>
    dplyr::relocate(short_name, football_name, suffix, .after = last_name) |>
    dplyr::relocate(college_conference, .after = college_name) |>
    dplyr::relocate(
      ngs_status,
      ngs_status_short_description,
      .after = status
    ) |>
    dplyr::relocate(ngs_position_group, ngs_position, .after = position) |>
    .convert_ids()

  players_full <- .apply_patches(players_no_overwrites, .id_patches(patches))
  patch_results <- dplyr::bind_rows(
    value_results,
    attr(players_full, "players_patch_results")
  )
  players_full <- players_full |>
    fix_headshot_url() |>
    # ID patches can change pfr_ids. Draft data is joined by pfr_id (pre 2008)
    # so we have to join it again. .join_draft() drops existing draft
    # variables first to avoid stale draft data of the old pfr_id.
    .join_draft(draft) |>
    dplyr::arrange(last_name, first_name, gsis_id) |>
    .convert_ids()
  attr(players_full, "id_patches_applied") <- TRUE
  attr(players_full, "players_patch_results") <- patch_results

  if (!isTRUE(check)) {
    return(invisible(players_full))
  }

  if (isTRUE(release) && is.null(old)) {
    old <- .released_for_check("full")
  }
  check_result <- players_check(
    players_full,
    old = old,
    patches = patches
  )
  attr(players_full, "players_check") <- check_result

  if (!isTRUE(release)) {
    problems <- check_result[check_result$status != "pass", ]
    if (nrow(problems) > 0) {
      players_check_report(problems)
    }
    if (any(check_result$status == "error")) {
      cli::cli_alert_warning(
        "Dataset fails {sum(check_result$status == 'error')} check{?s}. It \\
        can't be released."
      )
    }
    return(invisible(players_full))
  }

  # Nothing is uploaded if a check fails
  .players_check_gate(check_result, "Full dataset")

  upload_no_overwrites(players_no_overwrites, release = TRUE)
  cli::cli_alert_info(
    "Release full dataset to the {.pkg players_components} \\
    tag in the {.pkg nflverse/nflverse-players} repo"
  )
  # Release to nflverse-players repo
  .players_save(
    players_full,
    file_name = "players_full",
    nflverse_type = "nflverse Players Data",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )
  # Release to nflverse-data repo
  .players_save(
    players_full,
    file_name = "players",
    nflverse_type = "nflverse Players Data",
    release_tag = "players",
    file_types = c("rds", "csv", "parquet", "csv.gz"),
    repo = "nflverse/nflverse-data"
  )

  invisible(players_full)
}

# Player keys and IDs of a released PFR or ESPN mapping. IDs that the mapping
# lists more than once are dropped.
.mapping_ids <- function(mapping, basis, id_col) {
  tibble::tibble(
    key = .mapping_key(mapping, basis),
    !!id_col := as.character(mapping[[id_col]])
  ) |>
    remove_duplicated(id_col)
}

# Draft data has mixed IDs: 2008+ drafts are listed by esb_id (from the NFL
# API), older drafts by pfr_id (scraped from PFR).
.draft_prepare <- function(draft) {
  draft |>
    dplyr::filter(!is.na(join_id)) |>
    # Bo Jackson and Craig Erickson got drafted twice and we need to avoid
    # duplicates. So we consider the later draft as actual draft
    dplyr::slice_max(draft_year, by = join_id, with_ties = FALSE) |>
    dplyr::mutate(
      draft_team = nflreadr::clean_team_abbrs(draft_team)
    )
}

# Join draft data by esb_id (preferred) and pfr_id. Existing draft variables
# are dropped first, so the result only depends on the current IDs.
.join_draft <- function(players, draft) {
  draft_vars <- setdiff(names(draft), "join_id")
  players <- players |> dplyr::select(-tidyselect::any_of(draft_vars))

  by_esb <- players |>
    dplyr::select(gsis_id, join_id = esb_id) |>
    dplyr::inner_join(draft, by = "join_id")
  by_pfr <- players |>
    dplyr::filter(!gsis_id %in% by_esb$gsis_id) |>
    dplyr::select(gsis_id, join_id = pfr_id) |>
    dplyr::inner_join(draft, by = "join_id")

  matched <- dplyr::bind_rows(by_esb, by_pfr) |>
    dplyr::select(-join_id) |>
    dplyr::distinct(gsis_id, .keep_all = TRUE)

  dplyr::left_join(players, matched, by = "gsis_id")
}

# OTC rows with the gsis_id to join them by. Rows without gsis_id get it through
# the nfl_id (gsis_it_id in OTC data), but only if no other row has the same
# IDs: OTC sometimes gives the IDs of a player to a namesake as well.
.otc_prepare <- function(otc, ngs) {
  by_gsis_id <- otc |>
    dplyr::filter(!is.na(gsis_id)) |>
    # otc has some duplicates IDs. We have to remove them here
    remove_duplicated("gsis_id") |>
    # remove_duplicated() would drop rows without pff_id. A row that shares its
    # pff_id with a row without gsis_id is kept, by_nfl_id drops the other one.
    dplyr::filter(is.na(pff_id) | dplyr::n() == 1, .by = pff_id)

  by_nfl_id <- otc |>
    dplyr::filter(dplyr::n() == 1, .by = gsis_it_id) |>
    dplyr::filter(is.na(pff_id) | dplyr::n() == 1, .by = pff_id) |>
    dplyr::filter(is.na(gsis_id)) |>
    dplyr::select(-gsis_id) |>
    dplyr::inner_join(
      ngs |>
        remove_duplicated("nfl_id") |>
        dplyr::select(gsis_id, gsis_it_id = nfl_id),
      by = "gsis_it_id",
      na_matches = "never"
    ) |>
    dplyr::filter(!gsis_id %in% otc$gsis_id)

  dplyr::bind_rows(by_gsis_id, by_nfl_id)
}

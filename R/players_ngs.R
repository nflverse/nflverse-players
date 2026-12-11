#' Release Players NGS File
#'
#' This function downloads raw ngs player files from the release tag `raw_ngs`
#' in the nflverse-players repo, and summarizes the data (uses the latest season
#' of each player) to the players ngs dataset. Raw players data are saved locally.
#' Set argument `overwrite` to `TRUE` to always download the latest data.
#' The function finishes by releasing the players ngs data to the release tag
#' `players_components` of the nflverse-players repo.
#'
#' @param overwrite If `TRUE` overwrites all existing raw ngs files in the
#' directory `./build/raw_ngs`.
#'
#' @return Returns the players ngs dataset invisibly
#'
#' @export
players_ngs_release <- function(overwrite = !interactive()) {
  raw_players_files <- .ngs_download_raw_players(overwrite = overwrite)
  raw_players <- purrr::map(raw_players_files, readRDS) |>
    data.table::rbindlist(fill = TRUE) |>
    janitor::clean_names()

  ngs_players <- raw_players |>
    # NGS sends some missing gsis IDs as "". They would form one group in
    # slice_max() and could take the nfl_id of a player (nflverse-rosters#97)
    dplyr::mutate(gsis_id = dplyr::na_if(gsis_id, "")) |>
    dplyr::filter(!is.na(gsis_id), !is.na(gsis_it_id)) |>
    dplyr::slice_max(season, n = 1, by = gsis_id, with_ties = FALSE) |>
    dplyr::select(
      gsis_id,
      nfl_id = gsis_it_id,
      short_name,
      football_name,
      suffix,
      ngs_position,
      ngs_position_group,
      ngs_status = status,
      ngs_status_short_description = status_short_description,
      college_conference
    ) |>
    dplyr::arrange(gsis_id) |>
    remove_duplicated("nfl_id")

  data.table::setDF(ngs_players)

  .players_save(
    ngs_players,
    file_name = "players_ngs",
    nflverse_type = "Players NGS Data",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  invisible(ngs_players)
}

#' Release NGS Players Files
#'
#' This function releases raw ngs players files to a release in the nflverse-players
#' repo. This function is intended to update the most recent season in order
#' to get up to date ngs player information.
#'
#' @param seasons The seasons for which to release ngs players files
#'
#' @export
.ngs_release_raw_players <- function(seasons) {
  # CREATE TEMPORARY DIRECTORY FOR NGS PLAYERS
  file_dir <- file.path("build", "raw_ngs")
  .ensure_dir(file_dir)

  file_paths <- purrr::map_chr(
    seasons,
    .ngs_save_raw_players,
    file_dir = file_dir,
    .progress = TRUE
  )

  file_paths <- stats::na.omit(file_paths)

  .players_upload(
    file_paths,
    tag = "raw_ngs",
    repo = "nflverse/nflverse-players"
  )

  invisible(TRUE)
}

.ngs_download_raw_players <- function(overwrite = !interactive()) {
  .download_release_files(
    tag = "raw_ngs",
    prefix = "ngs_players_",
    seasons = seq(2016, .current_season()),
    dir = "raw_ngs",
    overwrite = overwrite
  )
}

.ngs_save_raw_players <- function(season, file_dir) {
  reqs <- purrr::map(
    .x = teams$team_id,
    .f = .create_team_roster_request,
    season = season
  )

  raw_resps <- httr2::req_perform_parallel(reqs)

  players_ngs <- httr2::resps_successes(raw_resps) |>
    purrr::map(function(x) {
      out <- x |>
        httr2::resp_body_json(simplifyVector = TRUE) |>
        getElement("teamPlayers") |>
        tibble::as_tibble()
      out <- if (length(out)) out else NULL
      out
    }) |>
    purrr::list_rbind()

  # API RETURNS EMPTY DATA INSTEAD OF A FAILURE. SO WE HAVE TO QUIT HERE IF THE
  # DATAFRAME IS EMPTY
  if (nrow(players_ngs) == 0) {
    cli::cli_alert_warning(
      "Couldn't find {.val {season}} NGS roster data. Exiting."
    )
    return(invisible(NA_character_))
  }

  # THE FILENAME SHOULD INCLUDE THE SEASON
  # WHEN SEASON == NULL, THE API WILL RETURN CURRENT SEASON
  # SO WE HAVE TO REPLACE NULL VALUES WITH THE CURRENT SEASON FOR THE FILENAME
  file_name <- paste0("ngs_players_", season, ".rds")
  file_path <- file.path(file_dir, file_name)
  saveRDS(players_ngs, file_path)

  # WE RETURN FILEPATH HERE BECAUSE THERE WILL BE A LOOP OVER SEASONS
  return(file_path)
}

.ngs_is_valid_season <- function(season) {
  season %in% seq(2016, .current_season())
}

.create_team_roster_request <- function(season, team_id) {
  .check_private_package("nflapi")
  nflapi::init_ngs_request() |>
    httr2::req_url_path_append("roster", "current") |>
    httr2::req_url_query(
      teamId = team_id,
      season = season,
      status = "ALL"
    ) |>
    httr2::req_retry(max_tries = 3L)
}

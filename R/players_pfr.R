#' Release Players PFR ID Mapping
#'
#' This function loads PFR player IDs and the players basis dataset
#' (see [players_basis_release]) and tries to join as many PFR IDs as possible.
#' Currently the function tries to join by
#' \itemize{
#'  \item{Name and Rookie Season}
#'  \item{Name}
#'  \item{First, Last}
#' }
#' Joining is done in the order given and the function cleans the names prior
#' to joins with [nflreadr::clean_player_names()]. Every candidate match must
#' pass an era check: the seasons of the player in the basis data and on PFR
#' must overlap (with a tolerance of two seasons). This prevents matching a
#' player with an older or younger namesake.
#'
#' The function finishes by releasing a PFR ID to player mapping to the release
#' tag `players_components` of the nflverse-players repo.
#'
#' @details
#' Please note that you have to set the environment variable `"PLAYERS_PFR_BASE"`
#' to the nflverse PFR ID source url. If it is unset, the underlying function
#' will error.
#' The underlying join function prints messages of join status. You can suppress
#' the messages by setting `options(players_pfr_join.verbose = FALSE)`.
#'
#' @param mode One of
#' \describe{
#'  \item{`"reconcile"`}{(the default) Match all players from scratch and merge
#'  the result with the previously released mapping. Previous matches are kept
#'  unless they fail the plausibility checks or conflict with a stronger
#'  match. See the section "Reconcile" below.}
#'  \item{`"rebuild"`}{Use the fresh matches only. Previous matches are
#'  dropped if the current logic can't reproduce them.}
#' }
#' Defaults to `"rebuild"` if the environment variable `"PLAYERS_PFR_REBUILD"`
#' is `"true"`.
#'
#' @param players_pfr_source A source URL where we load the PFR players base from.
#' Set the environment variable `"PLAYERS_PFR_BASE"` to control the behavior.
#'
#' @section Reconcile:
#' Previously released matches are re-checked with the same rules as fresh
#' matches. They are dropped if the player isn't part of the basis data
#' anymore, if the PFR ID doesn't exist in the source anymore, or if the
#' seasons don't overlap. Fresh and previous matches are then merged so that
#' every player and every PFR ID is used once at most. Stronger matches
#' (name and rookie season) beat weaker matches (name only). On equal strength,
#' previous matches win. The returned data carries a report of all changes in
#' the attribute `"reconcile_report"`.
#'
#' Players are identified by their `esb_id` (or `gsis_id` if they have no
#' `esb_id`), so a match is kept when a player without `gsis_id` gets one.
#' The released mapping lists `gsis_id` and `esb_id`.
#'
#' @return Returns the players PFR dataset invisibly
#' @export
players_pfr_release <- function(
  mode = .id_mode("PLAYERS_PFR_REBUILD"),
  players_pfr_source = Sys.getenv("PLAYERS_PFR_BASE")
) {
  mode <- rlang::arg_match(mode, c("reconcile", "rebuild"))

  # LOAD PFR ID SOURCE. THE DATASOURCE LIVES IN
  # THE ENVIRONMENT VARIABLE "PLAYERS_PFR_BASE"
  pfr_basis <- .pfr_basis_load(load_from = players_pfr_source)

  # THE BASIS NEVER CONTAINS MANUAL OVERWRITES. IF IT DID,
  # `players_manual_ids_clean()` WOULD MARK OVERWRITES AS OBSOLETE.
  players_basis <- players_download("basis")
  if (!is.null(attr(players_basis, "manual_overwrite"))) {
    cli::cli_abort(
      "Your basis data contains manual overwrites. \\
                   This messes up the complete logic. Please fix."
    )
  }

  fresh <- .pfr_match(players_basis, pfr_basis)

  previous <- .previous_mapping(
    "pfr",
    "pfr_id",
    "pfr_match_method",
    players_basis,
    required = mode == "reconcile"
  )
  .check_source_coverage(previous$id, pfr_basis$pfr_id, "PFR")
  previous$drop_reason <- .pfr_check_previous(
    previous,
    players_basis,
    pfr_basis
  )

  reconciled <- .reconcile_ids(
    fresh = fresh |> dplyr::select(key, id = pfr_id, method = pfr_match_method),
    previous = previous,
    keep_previous = mode == "reconcile",
    reserved = .manual_reserved_ids("pfr_id", players_basis)
  )
  reconciled$report <- .report_with_gsis(reconciled$report, players_basis)
  .reconcile_report_summary(reconciled$report, "PFR")
  .save_reconcile_report(reconciled$report, "pfr")
  .check_reconcile_changes(reconciled$report, "PFR")

  # THE MAPPING LISTS GSIS ID, ESB ID AND PFR ID (AND HOW THEY WERE MATCHED)
  pfr_mapping <- .mapping_release(
    reconciled$mapping,
    players_basis,
    id_col = "pfr_id",
    method_col = "pfr_match_method"
  )

  .players_save(
    pfr_mapping,
    file_name = "players_pfr",
    nflverse_type = "Players PFR Mapping",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  attr(pfr_mapping, "reconcile_report") <- reconciled$report
  invisible(pfr_mapping)
}

.pfr_basis_load <- function(load_from = Sys.getenv("PLAYERS_PFR_BASE")) {
  if (load_from == "") {
    cli::cli_abort(
      "No valid url provided in arg {.arg load_from}. \\
                   Do you need to run {.run Sys.setenv(\"PLAYERS_PFR_BASE\")}?"
    )
  }
  undercover_response <- load_from |>
    undercover::scrapeops_request(
      scrapeops_options = list(optimize_request = "TRUE"),
      retry_delay = 5L,
      retry_times = 7L
    )
  attr(undercover_response, "response") |>
    httr::content(as = "text") |>
    .pfr_basis_parse()
}

.pfr_basis_parse <- function(text) {
  data.table::fread(text = text, showProgress = FALSE, header = FALSE) |>
    tibble::as_tibble() |>
    dplyr::select(
      pfr_id = V1,
      full_name = V2,
      years = V3,
      is_active = V4
    ) |>
    dplyr::mutate(
      dplyr::across(tidyselect::where(is.character), \(x) dplyr::na_if(x, "")),
      years = as.character(years)
    ) |>
    tidyr::separate_wider_delim(
      years,
      "-",
      names = c("rookie_season", "latest_season"),
      too_few = "align_start"
    ) |>
    dplyr::mutate(
      full_name = nflreadr::clean_player_names(full_name),
      rookie_season = suppressWarnings(as.integer(rookie_season)),
      latest_season = suppressWarnings(as.integer(latest_season)),
      is_active = as.integer(is_active)
    )
}

# Run all join steps on a basis table and return a one-to-one mapping.
.pfr_match <- function(
  players_basis,
  pfr_basis,
  current_season = .current_season()
) {
  players_basis |>
    dplyr::mutate(
      key = .player_key(players_basis),
      pfr_id = NA_character_,
      pfr_match_method = NA_character_
    ) |>
    .pfr_join(
      pfr_basis,
      by = "name_rookie_season",
      current_season = current_season
    ) |>
    .pfr_join(pfr_basis, by = "name", current_season = current_season) |>
    .pfr_join(pfr_basis, by = "first_last", current_season = current_season) |>
    remove_duplicated("pfr_id") |>
    dplyr::select(key, gsis_id, pfr_id, pfr_match_method) |>
    strip_nflverse_attributes() |>
    tibble::as_tibble()
}

.pfr_join <- function(
  players_basis,
  pfr_basis,
  by = c("name_rookie_season", "name", "first_last"),
  verbose = getOption("players_pfr_join.verbose", TRUE),
  current_season = .current_season()
) {
  by <- rlang::arg_match(by)
  if (!"pfr_match_method" %in% names(players_basis)) {
    players_basis$pfr_match_method <- NA_character_
  }

  name_source <- if (by == "first_last") {
    paste(players_basis$first_name, players_basis$last_name)
  } else {
    players_basis$display_name
  }
  players_basis$join_name <- nflreadr::clean_player_names(
    name_source,
    lowercase = TRUE
  )

  # WE HAVE TO AVOID MATCHING IDs THAT HAVE BEEN MATCHED IN PREVIOUS JOINS
  # THAT'S WHY WE UPDATE PFR_BASIS HERE TO LIST ONLY UNMATCHED PFR_IDs
  pfr_candidates <- pfr_basis |>
    dplyr::filter(!pfr_id %in% players_basis$pfr_id) |>
    dplyr::transmute(
      pfr_id,
      join_name = nflreadr::clean_player_names(full_name, lowercase = TRUE),
      pfr_rookie_season = rookie_season,
      pfr_latest_season = latest_season,
      pfr_is_active = is_active
    )

  joined <- players_basis |>
    dplyr::filter(!is.na(key), is.na(pfr_id), !is.na(join_name)) |>
    dplyr::select(join_name, key, rookie_season, last_season) |>
    dplyr::inner_join(
      pfr_candidates,
      by = "join_name",
      relationship = "many-to-many"
    ) |>
    dplyr::filter(
      by != "name_rookie_season" |
        dplyr::coalesce(rookie_season == pfr_rookie_season, FALSE)
    ) |>
    # THE ERA CHECK HAS TO RUN BEFORE AMBIGUITY CHECKS. OTHERWISE AN IMPLAUSIBLE
    # NAMESAKE WOULD BLOCK THE CORRECT MATCH
    dplyr::filter(
      .pfr_plausible(
        rookie_season = rookie_season,
        last_season = last_season,
        pfr_rookie_season = pfr_rookie_season,
        pfr_latest_season = pfr_latest_season,
        pfr_is_active = pfr_is_active,
        current_season = current_season
      )
    ) |>
    # A MATCH IS ONLY VALID IF IT IS UNIQUE IN BOTH DIRECTIONS
    remove_duplicated("key") |>
    remove_duplicated("pfr_id")

  if (isTRUE(verbose)) {
    cli::cli_alert_info(
      "The join by {.val {by}} resolved \\
      {cli::no(nrow(joined))}/{cli::no(nrow(pfr_candidates))} \\
      PFR player ID{?s}."
    )
  }

  id_vec <- joined$pfr_id |> rlang::set_names(joined$key)

  players_basis$join_name <- NULL
  .pfr_fill_ids(players_basis, id_vec, method = by)
}

.pfr_fill_ids <- function(players_basis, id_vec, method = NA_character_) {
  if (!"pfr_match_method" %in% names(players_basis)) {
    players_basis$pfr_match_method <- NA_character_
  }
  players_basis |>
    dplyr::mutate(
      fill = is.na(pfr_id) & key %in% names(id_vec),
      pfr_id = dplyr::if_else(fill, unname(id_vec[key]), pfr_id),
      pfr_match_method = dplyr::if_else(fill, method, pfr_match_method),
      fill = NULL
    )
}

# Do the seasons of a basis player and a PFR player overlap?
# The basis starts in 1974 (first available roster). Players with an earlier
# career have rookie_season 1974 in the basis but the overlap check still works
# because their PFR career reaches into 1974.
# Unknown PFR seasons pass the check unless PFR flags the player as active but
# the basis player is gone for years.
.pfr_plausible <- function(
  rookie_season,
  last_season,
  pfr_rookie_season,
  pfr_latest_season,
  pfr_is_active,
  current_season,
  tolerance = 2L
) {
  active <- pfr_is_active %in% 1L
  pfr_end <- dplyr::coalesce(
    pfr_latest_season,
    dplyr::if_else(active, as.integer(current_season), pfr_rookie_season)
  )
  overlap <- pfr_rookie_season <= last_season + tolerance &
    pfr_end >= rookie_season - tolerance
  active_conflict <- active &
    !is.na(last_season) &
    last_season < current_season - tolerance

  dplyr::if_else(
    is.na(pfr_rookie_season),
    !active_conflict,
    dplyr::coalesce(overlap, TRUE)
  )
}

.pfr_check_previous <- function(
  previous,
  players_basis,
  pfr_basis,
  current_season = .current_season()
) {
  checked <- previous |>
    dplyr::left_join(
      players_basis |>
        dplyr::transmute(
          key = .player_key(players_basis),
          rookie_season,
          last_season
        ),
      by = "key"
    ) |>
    dplyr::left_join(
      pfr_basis |>
        dplyr::select(
          id = pfr_id,
          pfr_rookie_season = rookie_season,
          pfr_latest_season = latest_season,
          pfr_is_active = is_active
        ) |>
        dplyr::distinct(id, .keep_all = TRUE),
      by = "id"
    ) |>
    dplyr::mutate(
      plausible = .pfr_plausible(
        rookie_season,
        last_season,
        pfr_rookie_season,
        pfr_latest_season,
        pfr_is_active,
        current_season
      )
    )

  dplyr::case_when(
    !checked$key %in% .player_key(players_basis) ~ "key_not_in_basis",
    !checked$id %in% pfr_basis$pfr_id ~ "id_not_in_source",
    !checked$plausible ~ "implausible_era",
    TRUE ~ NA_character_
  )
}

#' Release Players ESPN ID Mapping
#'
#' This function loads ESPN player IDs and the players basis dataset
#' (see [players_basis_release]) and tries to join as many ESPN IDs as possible.
#' Currently the function tries to join by
#' \itemize{
#'  \item{Full name and date of birth}
#'  \item{Last name and date of birth}
#'  \item{Full name and jersey number}
#'  \item{Full name and weight}
#'  \item{First name and date of birth}
#'  \item{Full name}
#' }
#' Joining is done in the order given and the function cleans the names prior
#' to joins with [nflreadr::clean_player_names()]. Every candidate match must
#' pass a plausibility check: if both sources list a date of birth, they must
#' agree, and the ESPN date of birth must fit the seasons of the basis player.
#' This prevents matching a player with an older or younger namesake.
#'
#' The function finishes by releasing an ESPN ID to player mapping to the release
#' tag `players_components` of the nflverse-players repo.
#'
#' @details
#' The underlying join function prints messages of join status. You can suppress
#' the messages by setting `options(players_espn_join.verbose = FALSE)`.
#'
#' @param mode One of `"reconcile"` (the default) or `"rebuild"`. Defaults to
#'   `"rebuild"` if the environment variable `"PLAYERS_ESPN_REBUILD"` is
#'   `"true"`. See [players_pfr_release()] for details.
#'
#' @inheritSection players_pfr_release Reconcile
#'
#' @return Returns the players ESPN dataset invisibly
#' @export
players_espn_release <- function(mode = .id_mode("PLAYERS_ESPN_REBUILD")) {
  mode <- rlang::arg_match(mode, c("reconcile", "rebuild"))

  # LOAD ESPN ID SOURCE. WE CLEAN IDS BECAUSE ESPN LISTS SOME PLAYERS WITH
  # MULTIPLE IDS
  espn_raw <- .espn_basis_load() |>
    dplyr::mutate(espn_id = as.character(espn_id))
  espn_basis <- .espn_clean_basis(espn_raw)

  players_basis <- players_download("basis")
  if (!is.null(attr(players_basis, "manual_overwrite"))) {
    cli::cli_abort(
      "Your basis data contains manual overwrites. \\
                   This messes up the complete logic. Please fix."
    )
  }

  fresh <- .espn_match(players_basis, espn_basis)

  previous <- .previous_mapping(
    "espn",
    "espn_id",
    "espn_match_method",
    players_basis,
    required = mode == "reconcile"
  )
  # .espn_clean_basis() drops duplicated ESPN IDs on purpose. Previous matches
  # to those IDs are dropped as "id_not_in_source", so we check coverage
  # against the raw ESPN data.
  .check_source_coverage(previous$id, espn_raw$espn_id, "ESPN")
  previous$drop_reason <- .espn_check_previous(
    previous,
    players_basis,
    espn_basis
  )

  reconciled <- .reconcile_ids(
    fresh = fresh |>
      dplyr::select(key, id = espn_id, method = espn_match_method),
    previous = previous,
    keep_previous = mode == "reconcile",
    reserved = .manual_reserved_ids("espn_id", players_basis)
  )
  reconciled$report <- .report_with_gsis(reconciled$report, players_basis)
  .reconcile_report_summary(reconciled$report, "ESPN")
  .save_reconcile_report(reconciled$report, "espn")
  .check_reconcile_changes(reconciled$report, "ESPN")

  # THE MAPPING LISTS GSIS ID, ESB ID AND ESPN ID (AND HOW THEY WERE MATCHED)
  espn_mapping <- .mapping_release(
    reconciled$mapping,
    players_basis,
    id_col = "espn_id",
    method_col = "espn_match_method"
  )

  .players_save(
    espn_mapping,
    file_name = "players_espn",
    nflverse_type = "Players ESPN Mapping",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  attr(espn_mapping, "reconcile_report") <- reconciled$report
  invisible(espn_mapping)
}

# Raw ESPN Players Data (no joins) ----------------------------------------

#' Release ESPN Players File
#'
#' This function releases raw ESPN players data to a release in the nflverse-players
#' repo. It fetches one table with all available athletes from the ESPN API,
#' compares the returned data with the currently saved data, updates existing
#' rows and inserts new rows as needed.
#'
#' @export
.espn_release_raw_players <- function() {
  .check_private_package("nflverse.espn")
  cli::cli_progress_step("Query ESPN players data")
  resp <- tryCatch(
    nflverse.espn::espn_athletes(),
    httr2_http_404 = function(cnd) data.frame()
  )

  # API RETURNS EMPTY DATA INSTEAD OF A FAILURE. SO WE HAVE TO QUIT HERE IF THE
  # DATAFRAME IS EMPTY
  if (nrow(resp) == 0) {
    cli::cli_alert_warning("Couldn't find espn players data. Exiting.")
    return(invisible(FALSE))
  }

  new_players_espn <- .espn_prepare_raw(resp)

  cli::cli_progress_step("Download latest data and compare with new data")

  # WE DO NOT WANT TO LOSE OLDER DATA IF ESPN AT SOME POINT DECIDES TO
  # RETURN LESS DATA OR MESS WITH US. THAT'S WHY WE DOWNLOAD THE CURRENT RELEASE
  # AND UPDATE EXISTING ROWS, OR INSERT NEW ROWS. THIS MAKES SURE WE DON'T LOSE
  # OLDER DATA THAT IS NOT RETURNED BY THE API ANYMORE
  current_players_espn <- .espn_basis_load() |>
    strip_nflverse_attributes() |>
    data.table::setDF()

  if (nrow(current_players_espn) == 0) {
    cli::cli_progress_done()
    cli::cli_alert_warning(
      "Couldn't download current espn players data. Exiting."
    )
    return(invisible(FALSE))
  }

  to_release <- .espn_upsert_raw(current_players_espn, new_players_espn)

  if (identical(to_release, current_players_espn)) {
    cli::cli_progress_done()
    cli::cli_alert_info("No new data. Exit without upload.")
    return(invisible(FALSE))
  }

  # NOTE:
  # THIS IS RAW DATA. ESPN LISTS SOME PLAYERS WITH MULTIPLE IDS.
  # WE TAKE CARE ABOUT THESE CASES IN `.espn_clean_basis` TO BE ABLE TO LEAVE
  # RAW DATA AS IS.
  .players_save(
    to_release,
    file_name = "espn_players_basis",
    nflverse_type = "Raw Players ESPN Data",
    release_tag = "raw_espn",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  invisible(TRUE)
}

.espn_prepare_raw <- function(resp) {
  resp |>
    # WE REALLY DON'T NEED THOSE IDS
    dplyr::select(-tidyselect::any_of(c("uid", "guid", "slug"))) |>
    # THE RESPONSE INCLUDES SOME NON PLAYER ROWS WE DON'T NEED
    dplyr::filter(!grepl("\\[|\\]|Team", display_name, perl = TRUE)) |>
    # WE WANT TO JOIN BY DATE OF BIRTH AND MAKE SURE WE HAVE IT AS A DATE OBJECT
    dplyr::mutate(dob = as.Date(date_of_birth)) |>
    dplyr::distinct(espn_id, .keep_all = TRUE) |>
    as.data.frame()
}

# UPSERT
# UPDATES EXISTING ROWS IN `current` AND INSERTS NEW ROWS IN `new` THAT DON'T
# EXIST IN `current`. NEW COLUMNS RETURNED BY THE API (LIKE `slug` IN 2026)
# WOULD BREAK `rows_upsert()`, SO WE DROP THEM WITH A MESSAGE.
.espn_upsert_raw <- function(current, new) {
  new_cols <- setdiff(names(new), names(current))
  if (length(new_cols) > 0) {
    cli::cli_alert_warning(
      "ESPN returned new variable{?s} {.val {new_cols}}. Dropping {?it/them}."
    )
  }
  new <- new[, intersect(names(new), names(current)), drop = FALSE]
  dplyr::rows_upsert(current, new, by = "espn_id")
}

# Join ESPN Players Data --------------------------------------------------

.espn_basis_load <- function() {
  nflreadr::rds_from_url(
    "https://github.com/nflverse/nflverse-players/releases/download/raw_espn/espn_players_basis.rds"
  )
}

# Run all join steps on a basis table and return a one-to-one mapping.
.espn_match <- function(
  players_basis,
  espn_basis,
  current_season = .current_season()
) {
  players_basis |>
    dplyr::mutate(
      key = .player_key(players_basis),
      espn_id = NA_character_,
      espn_match_method = NA_character_
    ) |>
    .espn_join(
      espn_basis,
      by = "full_name_dob",
      current_season = current_season
    ) |>
    .espn_join(
      espn_basis,
      by = "last_name_dob",
      current_season = current_season
    ) |>
    .espn_join(
      espn_basis,
      by = "full_name_jersey",
      current_season = current_season
    ) |>
    .espn_join(
      espn_basis,
      by = "full_name_weight",
      current_season = current_season
    ) |>
    .espn_join(
      espn_basis,
      by = "first_name_dob",
      current_season = current_season
    ) |>
    .espn_join(espn_basis, by = "full_name", current_season = current_season) |>
    remove_duplicated("espn_id") |>
    dplyr::select(key, gsis_id, espn_id, espn_match_method) |>
    strip_nflverse_attributes() |>
    tibble::as_tibble()
}

.espn_join <- function(
  players_basis,
  espn_basis,
  by = c(
    "full_name_dob",
    "last_name_dob",
    "full_name_jersey",
    "first_name_dob",
    "full_name_weight",
    "full_name"
  ),
  verbose = getOption("players_espn_join.verbose", TRUE),
  current_season = .current_season()
) {
  by <- rlang::arg_match(by)
  if (!"espn_match_method" %in% names(players_basis)) {
    players_basis$espn_match_method <- NA_character_
  }

  name_var <- switch(
    by,
    "last_name_dob" = c("last_name", "last_name"),
    "first_name_dob" = c("first_name", "first_name"),
    c("display_name", "full_name")
  )
  players_basis$join_name <- nflreadr::clean_player_names(
    players_basis[[name_var[1]]],
    lowercase = TRUE
  )

  # WE HAVE TO AVOID MATCHING IDs THAT HAVE BEEN MATCHED IN PREVIOUS JOINS
  # THAT'S WHY WE UPDATE ESPN_BASIS HERE TO LIST ONLY UNMATCHED ESPN_IDs
  espn_candidates <- espn_basis |>
    dplyr::filter(!espn_id %in% players_basis$espn_id) |>
    dplyr::transmute(
      espn_id,
      join_name = nflreadr::clean_player_names(
        .data[[name_var[2]]],
        lowercase = TRUE
      ),
      espn_dob = as.Date(dob),
      espn_jersey = as.character(jersey),
      espn_weight = as.integer(round(weight)),
      espn_active = if ("active" %in% names(espn_basis)) active else NA,
      espn_experience = if ("experience_years" %in% names(espn_basis)) {
        experience_years
      } else {
        NA_integer_
      }
    )

  extra_key <- switch(
    by,
    "full_name_dob" = ,
    "last_name_dob" = ,
    "first_name_dob" = c("birth_date" = "espn_dob"),
    "full_name_jersey" = c("jersey_number" = "espn_jersey"),
    "full_name_weight" = c("weight" = "espn_weight"),
    character()
  )

  candidates <- players_basis |>
    dplyr::filter(!is.na(key), is.na(espn_id), !is.na(join_name)) |>
    dplyr::transmute(
      join_name,
      key,
      rookie_season,
      last_season,
      birth_date = as.Date(birth_date),
      jersey_number = as.character(jersey_number),
      weight = as.integer(weight)
    )
  if (length(extra_key) > 0) {
    candidates <- candidates |> dplyr::filter(!is.na(.data[[names(extra_key)]]))
  }

  joined <- candidates |>
    dplyr::inner_join(
      espn_candidates,
      by = "join_name",
      relationship = "many-to-many"
    )
  if (length(extra_key) > 0) {
    joined <- joined |>
      dplyr::filter(
        dplyr::coalesce(
          .data[[names(extra_key)]] == .data[[extra_key[[1]]]],
          FALSE
        )
      )
  }

  joined <- joined |>
    # THE PLAUSIBILITY CHECK HAS TO RUN BEFORE AMBIGUITY CHECKS. OTHERWISE AN
    # IMPLAUSIBLE NAMESAKE WOULD BLOCK THE CORRECT MATCH
    dplyr::filter(
      .espn_plausible(
        birth_date,
        espn_dob,
        rookie_season,
        last_season,
        espn_active,
        espn_experience,
        current_season
      )
    ) |>
    # A MATCH IS ONLY VALID IF IT IS UNIQUE IN BOTH DIRECTIONS
    remove_duplicated("key") |>
    remove_duplicated("espn_id")

  if (isTRUE(verbose)) {
    cli::cli_alert_info(
      "The join by {.val {by}} resolved \\
      {cli::no(nrow(joined))}/{cli::no(nrow(espn_candidates))} \\
      ESPN player ID{?s}."
    )
  }

  id_vec <- joined$espn_id |> rlang::set_names(joined$key)

  players_basis$join_name <- NULL
  .espn_fill_ids(players_basis, id_vec, method = by)
}

.espn_fill_ids <- function(players_basis, id_vec, method = NA_character_) {
  if (!"espn_match_method" %in% names(players_basis)) {
    players_basis$espn_match_method <- NA_character_
  }
  players_basis |>
    dplyr::mutate(
      fill = is.na(espn_id) & key %in% names(id_vec),
      espn_id = dplyr::if_else(fill, unname(id_vec[key]), espn_id),
      espn_match_method = dplyr::if_else(fill, method, espn_match_method),
      fill = NULL
    )
}

# Is an ESPN record plausible for a basis player?
# 1. If both dates of birth are known, they must not be more than
#    `dob_tolerance_days` (5 years) apart. Dates of birth are noisy: ESPN dates
#    are often one day off, years have typos (same month and day are accepted),
#    and many NFL dates are January 1st placeholders. A namesake from another
#    era is decades apart and also caught by the next check.
# 2. The ESPN date of birth must fit the seasons of the basis player: at least
#    19 years old in the last season and at most 42 years old in the rookie
#    season. The basis starts in 1974 so rookie seasons of 1974 are truncated
#    and not checked for the upper limit.
# 3. ESPN lists the player as an active rookie (experience 0 or 1) but the
#    basis player has been gone for years. ESPN's `active` flag alone is not
#    reliable (retired stars are sometimes active), so we combine it with
#    experience.
.espn_plausible <- function(
  birth_date,
  espn_dob,
  rookie_season,
  last_season,
  espn_active = NA,
  espn_experience = NA,
  current_season = .current_season(),
  dob_tolerance_days = 1826
) {
  birth_date <- as.Date(birth_date)
  espn_dob <- as.Date(espn_dob)
  espn_year <- as.integer(format(espn_dob, "%Y"))
  same_month_day <- format(birth_date, "%m-%d") == format(espn_dob, "%m-%d")

  dob_conflict <- !is.na(birth_date) &
    !is.na(espn_dob) &
    abs(as.numeric(birth_date - espn_dob)) > dob_tolerance_days &
    !same_month_day %in% TRUE

  age_last <- last_season - espn_year
  age_rookie <- rookie_season - espn_year
  # with matching month and day, the year is probably a typo and the age
  # check would be misleading
  age_conflict <- !is.na(espn_year) &
    !same_month_day %in% TRUE &
    ((!is.na(age_last) & age_last < 19L) |
      (!is.na(age_rookie) & age_rookie > 42L & rookie_season > 1974L))

  rookie_conflict <- espn_active %in%
    TRUE &
    espn_experience %in% 0:1 &
    !is.na(last_season) &
    last_season < current_season - 2L

  !(dob_conflict | age_conflict | rookie_conflict)
}

.espn_check_previous <- function(
  previous,
  players_basis,
  espn_basis,
  current_season = .current_season()
) {
  checked <- previous |>
    dplyr::left_join(
      players_basis |>
        dplyr::transmute(
          key = .player_key(players_basis),
          birth_date,
          rookie_season,
          last_season
        ),
      by = "key"
    ) |>
    dplyr::left_join(
      espn_basis |>
        dplyr::transmute(
          id = as.character(espn_id),
          espn_dob = as.Date(dob),
          espn_active = active,
          espn_experience = experience_years
        ) |>
        dplyr::distinct(id, .keep_all = TRUE),
      by = "id"
    ) |>
    dplyr::mutate(
      plausible = .espn_plausible(
        birth_date,
        espn_dob,
        rookie_season,
        last_season,
        espn_active,
        espn_experience,
        current_season
      )
    )

  dplyr::case_when(
    !checked$key %in% .player_key(players_basis) ~ "key_not_in_basis",
    !checked$id %in% espn_basis$espn_id ~ "id_not_in_source",
    !checked$plausible ~ "implausible_dob_or_era",
    TRUE ~ NA_character_
  )
}

# ESPN LISTS SOME PLAYERS WITH MULTIPLE IDS (SAME NAME AND DATE OF BIRTH).
# MOSTLY, ONE OF THEM IS A BARE RECORD (IDs AROUND 3998000-3999999 WITHOUT
# JERSEY AND EXPERIENCE). WE KEEP THE RECORD WITH THE MOST INFORMATION AND
# PREFER THE LOWER ID ON TIES (E.G. DAVANTE ADAMS IS 16800, NOT 2589699).
# RECORDS WITHOUT DATE OF BIRTH ARE NEVER COLLAPSED BECAUSE WE CAN'T TELL IF
# THEY ARE THE SAME PERSON.
.espn_clean_basis <- function(espn_basis) {
  espn_basis <- tibble::as_tibble(espn_basis)
  no_dob <- espn_basis |> dplyr::filter(is.na(dob))
  with_dob <- espn_basis |>
    dplyr::filter(!is.na(dob)) |>
    dplyr::mutate(
      clean_name = tolower(full_name),
      info = (!is.na(experience_years)) + (!is.na(jersey)),
      id_num = suppressWarnings(as.numeric(espn_id))
    ) |>
    dplyr::arrange(dplyr::desc(info), id_num) |>
    dplyr::distinct(clean_name, dob, .keep_all = TRUE) |>
    dplyr::select(-clean_name, -info, -id_num)

  dplyr::bind_rows(with_dob, no_dob) |>
    dplyr::arrange(suppressWarnings(as.numeric(espn_id)))
}

# ESPN Utils --------------------------------------------------------------

.espn_is_valid_season <- function(season) {
  season %in% seq(2004, .current_season())
}

.espn_team_ids <- tibble::tribble(
  ~id , ~name ,
  22L , "ARI" ,
   1L , "ATL" ,
  33L , "BAL" ,
   2L , "BUF" ,
  29L , "CAR" ,
   3L , "CHI" ,
   4L , "CIN" ,
   5L , "CLE" ,
   6L , "DAL" ,
   7L , "DEN" ,
   8L , "DET" ,
   9L , "GB"  ,
  34L , "HOU" ,
  11L , "IND" ,
  30L , "JAX" ,
  12L , "KC"  ,
  24L , "LAC" ,
  14L , "LA"  ,
  13L , "LV"  ,
  15L , "MIA" ,
  16L , "MIN" ,
  17L , "NE"  ,
  18L , "NO"  ,
  19L , "NYG" ,
  20L , "NYJ" ,
  21L , "PHI" ,
  23L , "PIT" ,
  26L , "SEA" ,
  25L , "SF"  ,
  27L , "TB"  ,
  10L , "TEN" ,
  28L , "WAS"
) |>
  tibble::deframe()

.espn_position_ids <- tibble::tribble(
  ~id , ~name ,
    1 , "QB"  ,
    2 , "RB"  ,
    3 , "WR"  ,
    4 , "TE"  ,
    5 , "K"   ,
    7 , "P"   ,
    9 , "DT"  ,
   10 , "DE"  ,
   11 , "LB"  ,
   12 , "CB"  ,
   13 , "S"   ,
   14 , "HC"  ,
   16 , "DST"
) |>
  tibble::deframe()

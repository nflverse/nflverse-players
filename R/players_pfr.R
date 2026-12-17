#' Release Players PFR ID Mapping
#'
#' This function loads PFR player IDs and the players basis dataset
#' (see [players_basis_release]) and tries to join as many PFR IDs as possible.
#' Currently the function tries to join by
#' \itemize{
#'  \item{Name, rookie season and last season (tells apart players of the same
#'  name and era)}
#'  \item{Name and Rookie Season}
#'  \item{Name}
#'  \item{First, Last}
#'  \item{Last name, a compatible first name (a nickname, e.g. Jim and James,
#'  or initials) and a rookie season that differs by one season at most}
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

  # BASIS WITH PATCHES OF OTHER VALUES THAN IDS (E.G. BIRTH DATES)
  patches <- players_patches()
  players_basis <- .basis_patched(patches)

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
    reserved = .patch_reserved_ids("pfr_id", players_basis, patches)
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
      by = "name_seasons",
      current_season = current_season
    ) |>
    .pfr_join(
      pfr_basis,
      by = "name_rookie_season",
      current_season = current_season
    ) |>
    .pfr_join(pfr_basis, by = "name", current_season = current_season) |>
    .pfr_join(pfr_basis, by = "first_last", current_season = current_season) |>
    .pfr_join(
      pfr_basis,
      by = "name_variant",
      current_season = current_season
    ) |>
    remove_duplicated("pfr_id") |>
    dplyr::select(key, gsis_id, pfr_id, pfr_match_method) |>
    strip_nflverse_attributes() |>
    tibble::as_tibble()
}

.pfr_join <- function(
  players_basis,
  pfr_basis,
  by = c(
    "name_seasons",
    "name_rookie_season",
    "name",
    "first_last",
    "name_variant"
  ),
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
  # Name variants are joined by last name and compared by first name below
  if (by == "name_variant") {
    players_basis$join_name <- .pfr_last_word(players_basis$last_name)
  }
  first_names <- .pfr_basis_first_names(players_basis)

  # WE HAVE TO AVOID MATCHING IDs THAT HAVE BEEN MATCHED IN PREVIOUS JOINS
  # THAT'S WHY WE UPDATE PFR_BASIS HERE TO LIST ONLY UNMATCHED PFR_IDs
  pfr_candidates <- pfr_basis |>
    dplyr::filter(!pfr_id %in% players_basis$pfr_id) |>
    dplyr::transmute(
      pfr_id,
      join_name = if (by == "name_variant") {
        .pfr_last_word(full_name)
      } else {
        nflreadr::clean_player_names(full_name, lowercase = TRUE)
      },
      pfr_first_name = .pfr_first_word(full_name),
      pfr_rookie_season = rookie_season,
      pfr_latest_season = latest_season,
      pfr_is_active = is_active
    )

  joined <- players_basis |>
    dplyr::mutate(first_names = first_names) |>
    dplyr::filter(!is.na(key), is.na(pfr_id), !is.na(join_name)) |>
    dplyr::select(join_name, first_names, key, rookie_season, last_season) |>
    dplyr::inner_join(
      pfr_candidates,
      by = "join_name",
      relationship = "many-to-many"
    ) |>
    dplyr::filter(
      .pfr_join_condition(
        by = by,
        rookie_season = rookie_season,
        last_season = last_season,
        pfr_rookie_season = pfr_rookie_season,
        pfr_latest_season = pfr_latest_season,
        first_names = first_names,
        pfr_first_name = pfr_first_name
      )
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
    remove_duplicated("pfr_id") |>
    # A name variant also needs the same rookie season (give or take one). This
    # runs after the ambiguity checks, so every plausible namesake still blocks
    # the match.
    dplyr::filter(
      by != "name_variant" |
        dplyr::coalesce(abs(rookie_season - pfr_rookie_season) <= 1L, FALSE)
    )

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

# Conditions of a join round besides the joined name
.pfr_join_condition <- function(
  by,
  rookie_season,
  last_season,
  pfr_rookie_season,
  pfr_latest_season,
  first_names,
  pfr_first_name
) {
  # PFR lists a single season without latest season
  pfr_last <- dplyr::coalesce(pfr_latest_season, pfr_rookie_season)
  out <- switch(
    by,
    name_seasons = rookie_season == pfr_rookie_season &
      last_season == pfr_last,
    name_rookie_season = rookie_season == pfr_rookie_season,
    name_variant = purrr::map2_lgl(first_names, pfr_first_name, \(x, y) {
      any(.pfr_first_names_compatible(x, y))
    }),
    rep(TRUE, length(rookie_season))
  )
  dplyr::coalesce(out, FALSE)
}

# Lowercase first word of each of a player's first names in the basis data
# (display name, first name, and common first name if available)
.pfr_basis_first_names <- function(players_basis) {
  common <- players_basis[["common_first_name"]]
  if (is.null(common)) {
    common <- rep(NA_character_, nrow(players_basis))
  }
  purrr::pmap(
    list(
      .pfr_first_word(players_basis$display_name),
      .pfr_first_word(players_basis$first_name),
      .pfr_first_word(common)
    ),
    \(...) unique(stats::na.omit(c(...)))
  )
}

.pfr_first_word <- function(x) {
  x <- nflreadr::clean_player_names(x, lowercase = TRUE)
  x <- gsub("[^a-z]", "", sub(" .*", "", x))
  dplyr::if_else(is.na(x) | x == "", NA_character_, x)
}

.pfr_last_word <- function(x) {
  x <- nflreadr::clean_player_names(x, lowercase = TRUE)
  x <- sub(".* ", "", x)
  dplyr::if_else(is.na(x) | x == "", NA_character_, x)
}

# Can two first names (lowercase letters only) belong to the same player?
# Yes if they start alike (Dave, David), one is a nickname of the other (Jim,
# James), one is initials with the same first letter (TJ, Trevor), or they
# differ by one letter (Johnathan, Jonathan).
.pfr_first_names_compatible <- function(a, b) {
  canonical <- function(x) dplyr::coalesce(unname(.pfr_nicknames[x]), x)
  initials <- function(x, y) nchar(x) == 2L & startsWith(y, substr(x, 1, 1))
  out <- startsWith(a, substr(b, 1, 3)) |
    startsWith(a, b) |
    startsWith(b, a) |
    canonical(a) == canonical(b) |
    initials(a, b) |
    initials(b, a) |
    (nchar(a) >= 4L & nchar(b) >= 4L & .pfr_edit_distance(a, b) <= 1)
  dplyr::coalesce(out, FALSE)
}

.pfr_edit_distance <- function(a, b) {
  n <- max(length(a), length(b))
  as.numeric(mapply(utils::adist, rep_len(a, n), rep_len(b, n)))
}

# Nicknames and the first name they are short for
.pfr_nicknames <- c(
  al = "albert",
  alex = "alexander",
  andy = "andrew",
  ben = "benjamin",
  bill = "william",
  billy = "william",
  bob = "robert",
  bobby = "robert",
  charlie = "charles",
  chris = "christopher",
  chuck = "charles",
  dan = "daniel",
  danny = "daniel",
  dave = "david",
  dick = "richard",
  don = "donald",
  drew = "andrew",
  eddie = "edwin",
  fred = "frederick",
  gene = "eugene",
  greg = "gregory",
  hank = "henry",
  jake = "jacob",
  jamie = "james",
  jeff = "jeffrey",
  jerry = "gerald",
  jim = "james",
  jimmy = "james",
  joe = "joseph",
  john = "jonathan",
  jon = "jonathan",
  josh = "joshua",
  ken = "kenneth",
  kenny = "kenneth",
  larry = "lawrence",
  matt = "matthew",
  mick = "michael",
  mike = "michael",
  nate = "nathan",
  nick = "nicholas",
  pat = "patrick",
  pete = "peter",
  phil = "philip",
  ray = "raymond",
  rich = "richard",
  rick = "richard",
  ricky = "richard",
  rob = "robert",
  ron = "ronald",
  ronnie = "ronald",
  sam = "samuel",
  sid = "sidney",
  steve = "steven",
  stevie = "steven",
  ted = "theodore",
  teddy = "theodore",
  tim = "timothy",
  tom = "thomas",
  tommy = "thomas",
  tony = "anthony",
  walt = "walter",
  will = "william",
  zac = "zachary",
  zach = "zachary"
)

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

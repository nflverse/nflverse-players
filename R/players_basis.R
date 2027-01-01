#' Release Players Basis File
#'
#' This function downloads raw roster files from the release tag `raw_roster`
#' in the nflverse-players repo, and summarizes the data (uses the latest season
#' of each player) to the players basis dataset. Raw rosters are saved locally.
#' Set argument `overwrite` to `TRUE` to always download the latest data.
#' The function finishes by releasing the players basis data to the release tag
#' `players_components` of the nflverse-players repo.
#'
#' @param overwrite If `TRUE` overwrites all existing raw roster files in the
#' directory `./build/raw_roster`.
#' @param supplement_rosters If `TRUE` (the default), players that are listed
#' in [nflreadr::load_rosters()] but missing in the raw roster files are added.
#' The raw roster files miss some players (mostly offseason and camp players),
#' which means their IDs can't be matched and a namesake might get them instead.
#'
#' Players without `gsis_id` in the raw roster files get the `gsis_id` that the
#' raw NGS files (release tag `raw_ngs`) list for their `esb_id`. Otherwise
#' their `esb_id` serves as placeholder `gsis_id`.
#'
#' Other components identify players by their `esb_id` (or `gsis_id` if they
#' have no `esb_id`), so nothing is lost when a placeholder `gsis_id` is
#' replaced. [players_check()] warns if a player's `gsis_id` changes in any
#' other way.
#'
#' @return Returns the players basis dataset invisibly
#'
#' @export
players_basis_release <- function(
  overwrite = !interactive(),
  supplement_rosters = TRUE
) {
  raw_roster_files <- .basis_download_raw_roster(overwrite = overwrite)
  roster <- purrr::map(raw_roster_files, readRDS) |>
    purrr::list_rbind()
  ngs_ids <- .basis_ngs_gsis_ids(overwrite = overwrite)

  if (isTRUE(supplement_rosters)) {
    roster <- .basis_supplement_rosters(roster, ngs_ids = ngs_ids)
  }

  basis <- .basis_summarise(roster, ngs_ids = ngs_ids)
  .report_birth_date_conflicts(roster, basis, ngs_ids = ngs_ids)

  # Don't release a basis that lost players or lists players twice (#25)
  players_check(basis, old = .released_for_check("basis")) |>
    .players_check_gate("Basis")

  .players_save(
    basis,
    file_name = "players_basis",
    nflverse_type = "Players Basis",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  invisible(basis)
}

.basis_summarise <- function(roster, ngs_ids = NULL) {
  roster |>
    dplyr::mutate(
      # many rookies are missing gsis_ids during the offseason but most of them
      # already got assigned esb_ids. We overwrite missing gsis_ids here to avoid
      # dropping rookies. As soon as they are assigned gsis_ids they will be used,
      # also for older seasons where the gsis_id is missing (#25).
      player_gsis_id = .basis_resolve_gsis(
        player_gsis_id,
        player_esb_id,
        season,
        ngs_ids = ngs_ids
      )
    ) |>
    dplyr::filter(!is.na(player_gsis_id)) |>
    dplyr::mutate(
      # don't rely on row order (files can be cached locally or downloaded)
      rookie_season = min(season),
      # we saw some rare problems where the birth date of the final season
      # was wrong (#26). That's why we use mode on birth date here.
      player_birth_date = nflreadr::stat_mode(player_birth_date, na.rm = TRUE),
      .by = player_gsis_id
    ) |>
    dplyr::slice_max(
      tibble::tibble(season, dplyr::desc(player_status)),
      n = 1,
      by = player_gsis_id,
      with_ties = FALSE
    ) |>
    dplyr::mutate(
      dplyr::across(
        tidyselect::where(is.list),
        \(x) purrr::map_chr(x, \(y) paste(unlist(y), collapse = "; "))
      )
    ) |>
    dplyr::rename_with(\(x) gsub("player_", "", x)) |>
    dplyr::select(
      gsis_id,
      display_name,
      common_first_name,
      first_name,
      last_name,
      esb_id,
      smart_id = id,
      birth_date,
      position_group,
      position,
      height,
      weight,
      headshot,
      college_name = college_names,
      jersey_number,
      rookie_season,
      last_season = season,
      latest_team = team_abbreviation,
      status,
      years_of_experience = nfl_experience
    ) |>
    dplyr::mutate(
      latest_team = nflreadr::clean_team_abbrs(latest_team),
      dplyr::across(c(esb_id, smart_id), \(x) dplyr::na_if(x, ""))
    ) |>
    dplyr::arrange(dplyr::desc(last_season), gsis_id)
}

# Lists players with more than one birth date in the rosters in the summary of
# the workflow run, and in a dry run also in the reports directory. It's only
# information, so a problem here must not stop the release.
.report_birth_date_conflicts <- function(roster, basis, ngs_ids = NULL) {
  tryCatch(
    {
      conflicts <- .birth_date_conflicts(roster, basis, ngs_ids = ngs_ids)
      cli::cli_alert_info(
        "{nrow(conflicts)} player{?s} {?has/have} more than one birth date in \\
        the rosters, {sum(is.na(conflicts$patch))} without a patch."
      )
      dir <- .dry_run_dir()
      if (!is.null(dir)) {
        out_dir <- .ensure_dir(file.path(dir, "reports"))
        path <- file.path(out_dir, "birth_date_conflicts.csv")
        utils::write.csv(conflicts, path, row.names = FALSE, na = "")
      }
      summary_file <- Sys.getenv("GITHUB_STEP_SUMMARY", "")
      if (summary_file != "" && nrow(conflicts) > 0) {
        cat(
          .birth_date_conflicts_markdown(conflicts),
          file = summary_file,
          sep = "\n",
          append = TRUE
        )
      }
    },
    error = function(e) {
      msg <- paste(
        "Couldn't list conflicting birth dates. Error:",
        conditionMessage(e)
      )
      cli::cli_alert_warning("{msg}")
      if (Sys.getenv("GITHUB_ACTIONS") == "true") {
        # an annotation has to be a single line
        cat("::warning::", gsub("\\s+", " ", msg), "\n", sep = "")
      }
    }
  )
  invisible()
}

# The basis uses the most common date of all roster rows (a player can have
# several rows per season), so new rows can change it, above all after a tie.
.birth_date_conflicts <- function(
  roster,
  basis,
  ngs_ids = NULL,
  patches = players_patches()
) {
  dates <- roster |>
    dplyr::mutate(
      gsis_id = .basis_resolve_gsis(
        player_gsis_id,
        player_esb_id,
        season,
        ngs_ids = ngs_ids
      )
    ) |>
    dplyr::filter(!is.na(gsis_id), !is.na(player_birth_date)) |>
    dplyr::summarise(
      n = dplyr::n(),
      seasons = paste(sort(unique(season)), collapse = ", "),
      .by = c(gsis_id, player_birth_date)
    ) |>
    dplyr::filter(dplyr::n() > 1, .by = gsis_id) |>
    dplyr::arrange(player_birth_date) |>
    dplyr::summarise(
      # rows that the most common date is ahead of the second
      lead = -diff(sort(n, decreasing = TRUE)[1:2]),
      tie = lead == 0,
      roster_dates = paste0(
        player_birth_date,
        " (",
        n,
        "x: ",
        seasons,
        ")",
        collapse = "; "
      ),
      .by = gsis_id
    )

  results <- basis |>
    .apply_patches(patches[patches$column == "birth_date", ]) |>
    attr("players_patch_results")
  basis |>
    dplyr::mutate(
      patch = paste0(results$to, " (", results$status, ")")[
        match(.player_key(basis), results$key)
      ]
    ) |>
    dplyr::select(gsis_id, esb_id, display_name, birth_date, patch) |>
    dplyr::inner_join(dates, by = "gsis_id") |>
    # players without a patch first, they may need one, and the closest counts
    # first, as they can change the most easily
    dplyr::arrange(!is.na(patch), lead, gsis_id) |>
    dplyr::select(-lead)
}

.birth_date_conflicts_markdown <- function(conflicts) {
  cell <- function(x) .md_escape(dplyr::coalesce(x, ""))
  c(
    "### Players with more than one birth date in the rosters",
    "",
    "The basis has the most common date of all roster rows, before patches.",
    "",
    "| gsis_id | esb_id | Player | Basis | Patch | Tie | Dates (rows: seasons) |",
    "|---|---|---|---|---|---|---|",
    sprintf(
      "| %s | %s | %s | %s | %s | %s | %s |",
      conflicts$gsis_id,
      cell(conflicts$esb_id),
      cell(conflicts$display_name),
      conflicts$birth_date,
      cell(conflicts$patch),
      ifelse(conflicts$tie, "yes", ""),
      conflicts$roster_dates
    ),
    ""
  )
}

# Fill missing gsis IDs. If the same esb_id has a gsis_id in any season, that
# gsis_id is used (latest season wins if the NFL ever changed it). Next comes
# the gsis_id that NGS lists for the esb_id (`ngs_ids`, see
# .basis_ngs_gsis_ids()): NGS knows gsis IDs of some players that are missing
# in the raw rosters, e.g. international practice squad players who were cut
# before their gsis_id showed up there. Otherwise the esb_id serves as
# placeholder.
.basis_resolve_gsis <- function(gsis_id, esb_id, season, ngs_ids = NULL) {
  known <- !is.na(gsis_id) & !is.na(esb_id)
  lookup <- tibble::tibble(
    esb_id = esb_id[known],
    gsis_id = gsis_id[known],
    season = season[known]
  ) |>
    dplyr::slice_max(season, n = 1, by = esb_id, with_ties = FALSE)
  ngs_lookup <- .basis_ngs_lookup(ngs_ids, roster_gsis = gsis_id)
  lookup <- rlang::set_names(lookup$gsis_id, lookup$esb_id)

  dplyr::coalesce(
    gsis_id,
    unname(lookup[esb_id]),
    unname(ngs_lookup[esb_id]),
    esb_id
  )
}

# esb_id -> gsis_id lookup from NGS. Only valid IDs, the latest season per
# esb_id, and no gsis_id that the raw rosters already use (they win) or that
# NGS gives to more than one esb_id.
.basis_ngs_lookup <- function(ngs_ids, roster_gsis = character()) {
  if (is.null(ngs_ids) || nrow(ngs_ids) == 0) {
    return(character())
  }
  ngs <- ngs_ids |>
    dplyr::filter(
      grepl("^00-\\d{7}$", gsis_id),
      grepl("^[A-Z]{3}\\d{6}$", esb_id),
      !gsis_id %in% roster_gsis
    ) |>
    dplyr::slice_max(season, n = 1, by = esb_id, with_ties = FALSE) |>
    dplyr::filter(dplyr::n() == 1, .by = gsis_id)
  rlang::set_names(ngs$gsis_id, ngs$esb_id)
}

# esb_id/gsis_id pairs of the raw NGS files. Continues without them (and
# placeholders stay) if they can't be loaded.
.basis_ngs_gsis_ids <- function(overwrite = !interactive()) {
  tryCatch(
    {
      files <- .ngs_download_raw_players(overwrite = overwrite)
      purrr::map(files, function(file) {
        raw <- janitor::clean_names(readRDS(file))
        if (!all(c("season", "esb_id", "gsis_id") %in% names(raw))) {
          return(NULL)
        }
        tibble::tibble(
          season = as.integer(raw$season),
          esb_id = dplyr::na_if(as.character(raw$esb_id), ""),
          gsis_id = dplyr::na_if(as.character(raw$gsis_id), "")
        )
      }) |>
        purrr::list_rbind() |>
        dplyr::filter(!is.na(esb_id), !is.na(gsis_id)) |>
        dplyr::distinct()
    },
    error = function(e) {
      cli::cli_alert_warning(
        "Couldn't load NGS gsis IDs. Continue without them. \\
        Error: {conditionMessage(e)}"
      )
      NULL
    }
  )
}

# Convert nflreadr rosters to the raw roster format and add players whose
# gsis_id is missing in the raw roster data. Players already present in the raw
# roster data are never touched.
.basis_supplement_rosters <- function(
  roster,
  seasons = seq(1999, .current_season()),
  load = nflreadr::load_rosters,
  ngs_ids = NULL
) {
  supplement <- tryCatch(
    load(seasons),
    error = function(e) {
      cli::cli_alert_warning(
        "Couldn't load nflreadr rosters. Continue without supplement. \\
        Error: {conditionMessage(e)}"
      )
      NULL
    }
  )
  if (is.null(supplement) || nrow(supplement) == 0) {
    return(roster)
  }

  known_gsis <- .basis_resolve_gsis(
    roster$player_gsis_id,
    roster$player_esb_id,
    roster$season,
    ngs_ids = ngs_ids
  )
  known_esb <- roster$player_esb_id[!is.na(roster$player_esb_id)]

  position_groups <- roster |>
    dplyr::filter(!is.na(player_position), !is.na(player_position_group)) |>
    dplyr::count(player_position, player_position_group) |>
    dplyr::slice_max(n, n = 1, by = player_position, with_ties = FALSE)
  position_groups <- rlang::set_names(
    position_groups$player_position_group,
    position_groups$player_position
  )

  add <- supplement |>
    tibble::as_tibble() |>
    # nflreadr uses "" for missing esb_ids
    dplyr::mutate(esb_id = dplyr::na_if(esb_id, "")) |>
    dplyr::filter(
      grepl("^00-\\d{7}$", gsis_id),
      !gsis_id %in% known_gsis,
      # a player with a known esb_id is already in the raw rosters, maybe with
      # a different gsis_id. We trust the raw rosters in that case.
      is.na(esb_id) | !esb_id %in% known_esb
    ) |>
    dplyr::distinct(gsis_id, season, .keep_all = TRUE)

  if (nrow(add) == 0) {
    return(roster)
  }

  converted <- tibble::tibble(
    season = as.integer(add$season),
    team_abbreviation = add$team,
    # nflreadr smart_ids are not reliable (e.g. the Janke twins share one)
    player_id = NA_character_,
    player_college_names = as.list(add$college),
    player_display_name = add$full_name,
    player_birth_date = as.character(add$birth_date),
    player_first_name = add$first_name,
    player_common_first_name = dplyr::coalesce(
      add$football_name,
      add$first_name
    ),
    player_esb_id = add$esb_id,
    player_gsis_id = add$gsis_id,
    player_headshot = add$headshot_url,
    player_height = as.integer(add$height),
    player_jersey_number = as.character(add$jersey_number),
    player_last_name = add$last_name,
    player_nfl_experience = as.integer(add$years_exp),
    player_position = add$position,
    player_position_group = unname(position_groups[add$position]),
    player_status = add$status,
    player_weight = as.integer(add$weight)
  )

  cli::cli_alert_info(
    "Adding {dplyr::n_distinct(converted$player_gsis_id)} player{?s} from \\
    {.fun nflreadr::load_rosters} that {?is/are} missing in the raw rosters."
  )

  dplyr::bind_rows(roster, converted)
}

#' Release Roster Files
#'
#' This function releases raw roster files to a release in the nflverse-players
#' repo. These files serve as base for players data. This function is intended to
#' update the most recent season in order to get up to date teams and status data.
#'
#' @param seasons The seasons for which to release roster files
#'
#' @export
.basis_release_raw_roster <- function(seasons) {
  .check_private_package("nflapi")
  roster_dir <- .ensure_dir(file.path(getwd(), "build", "raw_roster"))

  file_paths <- purrr::map_chr(
    seasons,
    function(s, roster_dir) {
      save_to <- file.path(roster_dir, paste0("raw_roster_", s, ".rds"))
      r <- nflapi::nflapi_roster(s) |> nflapi::nflapi_roster_parse()
      saveRDS(r, save_to)
      save_to
    },
    roster_dir = roster_dir,
    .progress = TRUE
  )

  .players_upload(
    file_paths,
    tag = "raw_roster",
    repo = "nflverse/nflverse-players"
  )

  invisible(TRUE)
}

.basis_download_raw_roster <- function(overwrite = !interactive()) {
  .download_release_files(
    tag = "raw_roster",
    prefix = "raw_roster_",
    seasons = seq(1974, .current_season()),
    overwrite = overwrite
  )
}

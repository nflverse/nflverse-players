# Fixtures for end-to-end tests of release functions. Use them with
# local_release_env().

# players_pfr_release() -------------------------------------------------------

pfr_release_basis <- function() {
  dplyr::bind_rows(
    new_basis(),
    new_basis(
      gsis_id = "00-0020895",
      display_name = "Chris Smith",
      first_name = "Chris",
      last_name = "Smith",
      rookie_season = 2002L,
      last_season = 2002L
    ),
    new_basis(
      gsis_id = "00-0038661",
      display_name = "Chris Smith",
      first_name = "Chris",
      last_name = "Smith",
      rookie_season = 2023L,
      last_season = 2026L
    ),
    new_basis(
      gsis_id = "00-0000005",
      display_name = "Bob Jones",
      first_name = "Bob",
      last_name = "Jones",
      rookie_season = 2010L,
      last_season = 2012L
    )
  )
}

pfr_release_source <- function() {
  dplyr::bind_rows(
    new_pfr_basis(),
    new_pfr_basis(
      pfr_id = "SmitCh06",
      full_name = "Chris Smith",
      rookie_season = 2024L,
      latest_season = NA_integer_,
      is_active = 1L
    ),
    # only an earlier run could match him (different first name)
    new_pfr_basis(
      pfr_id = "JoneRo00",
      full_name = "Roy Jones",
      rookie_season = 2010L,
      latest_season = 2012L
    )
  )
}

# The last release gave the rookie's ID to a veteran namesake
pfr_release_previous <- function() {
  tibble::tibble(
    gsis_id = c("00-0000001", "00-0020895", "00-0000005"),
    pfr_id = c("DoexJo00", "SmitCh06", "JoneRo00"),
    pfr_match_method = c("name_rookie_season", NA, NA)
  )
}

run_pfr_release <- function(mode = "reconcile") {
  local_mocked_bindings(.pfr_basis_load = function(...) pfr_release_source())
  suppressMessages(players_pfr_release(mode = mode))
}

# players_espn_release() ------------------------------------------------------

espn_release_basis <- function() {
  dplyr::bind_rows(
    new_basis(),
    new_basis(
      gsis_id = "00-0026836",
      display_name = "Kenneth Harris",
      first_name = "Kenneth",
      last_name = "Harris",
      birth_date = NA,
      jersey_number = NA,
      weight = NA,
      rookie_season = 2009L,
      last_season = 2009L
    ),
    new_basis(
      gsis_id = "00-0041320",
      display_name = "Kenneth Harris",
      first_name = "Kenneth",
      last_name = "Harris",
      birth_date = "2003-02-02",
      rookie_season = 2026L,
      last_season = 2026L
    )
  )
}

espn_release_source <- function() {
  dplyr::bind_rows(
    new_espn_basis(),
    new_espn_basis(
      espn_id = "4685970",
      full_name = "Kenneth Harris",
      first_name = "Kenneth",
      last_name = "Harris",
      dob = as.Date("2003-02-02"),
      active = TRUE,
      experience_years = 0L
    )
  )
}

# players_build_dataset() -----------------------------------------------------

new_draft <- function() {
  tibble::tibble(
    join_id = c("AnthCh20", "ESB000002"),
    draft_year = c(1974L, 2010L),
    draft_round = c(15L, 1L),
    draft_pick = c(366L, 5L),
    draft_team = c("LAC", "NYJ")
  )
}

build_components <- function() {
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0000384",
      display_name = "Charles Anthony",
      first_name = "Charles",
      last_name = "Anthony",
      esb_id = "ANT099322",
      smart_id = NA,
      rookie_season = 1996L,
      last_season = 1996L
    ),
    new_basis(
      gsis_id = "ANT103822",
      display_name = "Charles Anthony",
      first_name = "Charles",
      last_name = "Anthony",
      esb_id = "ANT103822",
      smart_id = NA,
      rookie_season = 1974L,
      last_season = 1974L
    )
  ) |>
    dplyr::mutate(
      position = "LB",
      status = "RET",
      college_name = "USC",
      headshot = NA_character_
    )
  list(
    basis = basis,
    pfr = tibble::tibble(gsis_id = "00-0000384", pfr_id = "AnthCh20"),
    espn = tibble::tibble(gsis_id = "00-0000384", espn_id = "1001"),
    pff = tibble::tibble(
      pff_id = character(),
      pff_position = character(),
      pff_status = character()
    ),
    otc = tibble::tibble(
      gsis_id = character(),
      gsis_it_id = character(),
      pff_id = character(),
      otc_id = character()
    ),
    draft = new_draft(),
    ngs = tibble::tibble(
      gsis_id = "00-0000384",
      nfl_id = "40001",
      short_name = "C.Anthony",
      football_name = "Charles",
      suffix = NA_character_,
      college_conference = "Pac-12",
      ngs_status = "RET",
      ngs_status_short_description = "Retired",
      ngs_position_group = "LB",
      ngs_position = "LB"
    )
  )
}

# Two runs of the whole pipeline ----------------------------------------------

# A rookie who gets his gsis_id between two runs and a player without esb_id
# (from the nflreadr roster supplement). Only the previous mappings know their
# PFR and ESPN IDs: today's matching can't reproduce them.
pipeline_roster <- function(rookie_gsis_id = NA_character_) {
  dplyr::bind_rows(
    new_raw_roster(
      season = 2026L,
      player_id = "00000000-0000-0000-0000-000000000002",
      player_display_name = "Paschal Ekeji",
      player_first_name = "Paschal",
      player_common_first_name = "Paschal",
      player_last_name = "Ekeji",
      player_birth_date = "2003-03-03",
      player_esb_id = "EKE080143",
      player_gsis_id = rookie_gsis_id
    ),
    new_raw_roster(
      season = 2025L,
      player_id = "00000000-0000-0000-0000-000000000003",
      player_esb_id = NA_character_,
      player_gsis_id = "00-0036806"
    )
  )
}

pipeline_pfr_source <- function() {
  dplyr::bind_rows(
    new_pfr_basis(
      pfr_id = "EkejPa00",
      full_name = "Pat Ekeji",
      rookie_season = 2026L,
      latest_season = NA_integer_,
      is_active = 1L
    ),
    new_pfr_basis(
      pfr_id = "DoexJo01",
      full_name = "Johnny Doe",
      rookie_season = 2020L,
      latest_season = 2025L
    )
  )
}

pipeline_espn_source <- function() {
  dplyr::bind_rows(
    new_espn_basis(
      espn_id = "4700001",
      full_name = "Pat Ekeji",
      first_name = "Pat",
      last_name = "Ekeji",
      dob = as.Date(NA),
      experience_years = 0L,
      active = TRUE
    ),
    new_espn_basis(
      espn_id = "4400002",
      full_name = "Johnny Doe",
      first_name = "Johnny",
      dob = as.Date(NA)
    )
  )
}

# Released components before the first run, keyed by the rookie's placeholder
pipeline_released <- function() {
  basis <- .basis_summarise(pipeline_roster())
  list(
    basis = basis,
    full = basis,
    pfr = tibble::tibble(
      gsis_id = c("EKE080143", "00-0036806"),
      pfr_id = c("EkejPa00", "DoexJo01"),
      pfr_match_method = NA_character_
    ),
    espn = tibble::tibble(
      gsis_id = c("EKE080143", "00-0036806"),
      espn_id = c("4700001", "4400002"),
      espn_match_method = NA_character_
    )
  )
}

# Runs the basis, PFR, ESPN and full dataset releases with `released` as the
# released components. Returns the components this run releases and the
# reconcile reports.
run_pipeline <- function(roster, released, patches = new_patches()) {
  components <- build_components()
  components[names(released)] <- released
  dir <- local_release_env(components, patches = patches)
  path <- withr::local_tempfile(fileext = ".rds")
  saveRDS(roster, path)
  local_mocked_bindings(
    .basis_download_raw_roster = function(...) path,
    .pfr_basis_load = function(...) pipeline_pfr_source(),
    .espn_basis_load = function() pipeline_espn_source()
  )

  suppressMessages({
    players_basis_release(supplement_rosters = FALSE)
    pfr <- players_pfr_release(mode = "reconcile")
    espn <- players_espn_release(mode = "reconcile")
    players_build_dataset(release = TRUE)
  })

  list(
    basis = read_dry_run(dir, "players_components", "players_basis"),
    pfr = read_dry_run(dir, "players_components", "players_pfr"),
    espn = read_dry_run(dir, "players_components", "players_espn"),
    full = read_dry_run(dir, "players_components", "players_full"),
    pfr_report = attr(pfr, "reconcile_report"),
    espn_report = attr(espn, "reconcile_report")
  )
}

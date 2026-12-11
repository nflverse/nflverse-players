# Constructors for small offline fixtures. Defaults describe a single valid
# player; tests override what they need.

fixture <- function(defaults, ...) {
  tibble::as_tibble(utils::modifyList(defaults, list(...)))
}

# Without an explicit `esb_id`, every player gets their own, derived from the
# gsis_id: "00-0000001" gets "DOE000001", a placeholder gsis_id is the esb_id.
new_basis <- function(...) {
  basis <- fixture(
    list(
      gsis_id = "00-0000001",
      display_name = "John Doe",
      first_name = "John",
      last_name = "Doe",
      esb_id = NA_character_,
      smart_id = "00000000-0000-0000-0000-000000000001",
      birth_date = "1990-05-05",
      jersey_number = "10",
      weight = 200L,
      rookie_season = 2012L,
      last_season = 2015L
    ),
    ...
  )
  if (!"esb_id" %in% names(list(...))) {
    basis$esb_id <- ifelse(
      startsWith(basis$gsis_id, "00-"),
      paste0("DOE", substr(basis$gsis_id, 5, 10)),
      basis$gsis_id
    )
  }
  basis
}

new_pfr_basis <- function(...) {
  fixture(
    list(
      pfr_id = "DoexJo00",
      full_name = "John Doe",
      rookie_season = 2012L,
      latest_season = 2015L,
      is_active = 0L
    ),
    ...
  )
}

new_espn_basis <- function(...) {
  fixture(
    list(
      espn_id = "1001",
      full_name = "John Doe",
      first_name = "John",
      last_name = "Doe",
      dob = as.Date("1990-05-05"),
      jersey = "10",
      weight = 200,
      experience_years = 3L,
      active = FALSE
    ),
    ...
  )
}

new_raw_roster <- function(...) {
  fixture(
    list(
      season = 2020L,
      team_abbreviation = "NYJ",
      player_id = "00000000-0000-0000-0000-000000000001",
      player_college_names = list("State"),
      player_display_name = "John Doe",
      player_birth_date = "1990-05-05",
      player_first_name = "John",
      player_common_first_name = "John",
      player_esb_id = "DOE000001",
      player_gsis_id = "00-0000001",
      player_headshot = NA_character_,
      player_height = 72L,
      player_jersey_number = "10",
      player_last_name = "Doe",
      player_nfl_experience = 1L,
      player_position = "QB",
      player_position_group = "QB",
      player_status = "ACT",
      player_weight = 200L
    ),
    ...
  )
}

new_previous <- function(
  gsis_id,
  id,
  method = NA_character_,
  drop_reason = NA_character_
) {
  tibble::tibble(
    gsis_id = gsis_id,
    id = id,
    method = method,
    drop_reason = drop_reason
  )
}

new_fresh <- function(gsis_id, id, method) {
  tibble::tibble(gsis_id = gsis_id, id = id, method = method)
}

quiet_joins <- function(env = parent.frame()) {
  withr::local_options(
    players_pfr_join.verbose = FALSE,
    players_espn_join.verbose = FALSE,
    .local_envir = env
  )
}

expect_no_duplicated_ids <- function(data) {
  check <- suppressMessages(players_validate(data))
  duplicated_attrs <- grep(
    "^duplicated_",
    names(attributes(check)),
    value = TRUE
  )
  expect_equal(duplicated_attrs, character())
}

new_manual <- function(...) {
  if (...length() == 0) {
    return(tibble::tibble(
      gsis_id = character(),
      espn_id = character(),
      pfr_id = character(),
      pff_id = character(),
      otc_id = character(),
      nfl_id = character()
    ))
  }
  fixture(
    list(
      gsis_id = NA_character_,
      espn_id = NA_character_,
      pfr_id = NA_character_,
      pff_id = NA_character_,
      otc_id = NA_character_,
      nfl_id = NA_character_
    ),
    ...
  )
}

# Offline release environment for end-to-end tests of release functions:
# - players_download() returns the given components (and errors for others).
#   Like in a real dry run, files that an earlier release function of the
#   same test wrote are preferred unless `local_first = FALSE`.
# - the manual overwrite file is replaced by `manual`
# - the current season is fixed so that tests don't depend on the date
# - dry-run mode writes to a temporary directory and any attempt to upload
#   fails the test
# Returns the dry-run directory.
local_release_env <- function(
  components = list(),
  manual = new_manual(),
  current_season = 2026L,
  env = parent.frame()
) {
  dir <- withr::local_tempdir(.local_envir = env)
  testthat::local_mocked_bindings(
    players_download = function(type, local_first = TRUE) {
      file <- if (type == "no_overwrites") "full_no_overwrites" else type
      local_file <- file.path(
        dir,
        "players_components",
        paste0("players_", file, ".rds")
      )
      if (isTRUE(local_first) && file.exists(local_file)) {
        return(readRDS(local_file))
      }
      if (!type %in% names(components)) {
        stop("No released component ", type)
      }
      components[[type]]
    },
    players_manual_ids_fetch = function() manual,
    .basis_ngs_gsis_ids = function(...) NULL,
    .current_season = function() current_season,
    .nflverse_save = function(...) stop("Tried to upload!"),
    .nflverse_upload = function(...) stop("Tried to upload!"),
    .env = env
  )
  withr::local_options(
    nflverse.players.dry_run = dir,
    players_pfr_join.verbose = FALSE,
    players_espn_join.verbose = FALSE,
    .local_envir = env
  )
  dir
}

read_dry_run <- function(dir, tag, file) {
  readRDS(file.path(dir, tag, paste0(file, ".rds")))
}

# players_check() -------------------------------------------------------------

check_status <- function(check, name, id = NA_character_) {
  row <- check[check$check == name & (is.na(id) | check$id_type %in% id), ]
  stopifnot(nrow(row) == 1)
  row$status
}

new_players <- function(...) {
  fixture(
    list(
      gsis_id = c("00-0000001", "00-0000002", "00-0000003"),
      display_name = c("A", "B", "C"),
      esb_id = c("AAA000001", "BBB000002", "CCC000003"),
      pfr_id = c("DoexJo00", "RoexJi00", NA),
      espn_id = c("1", "2", NA)
    ),
    ...
  )
}

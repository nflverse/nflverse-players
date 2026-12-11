test_that(".basis_resolve_gsis() uses a later gsis_id for placeholder rows", {
  out <- .basis_resolve_gsis(
    gsis_id = c(NA, "00-0040793", NA),
    esb_id = c("EKE080143", "EKE080143", "BEA416041"),
    season = c(2025L, 2026L, 2026L)
  )
  expect_equal(out, c("00-0040793", "00-0040793", "BEA416041"))
})

test_that(".basis_resolve_gsis() takes gsis IDs from NGS if the rosters have none", {
  ngs_ids <- tibble::tibble(
    season = c(2026L, 2026L, 2026L, 2026L, 2026L),
    esb_id = c("BAR591037", "EKE080143", "DOE000001", "AAA000001", "BBB000002"),
    gsis_id = c(
      "00-0040789",
      "00-0000009",
      "00-0040793",
      "00-0000005",
      "00-0000005"
    )
  )
  out <- .basis_resolve_gsis(
    gsis_id = c(NA, NA, "00-0040793", NA, NA, NA),
    esb_id = c(
      "BAR591037",
      "EKE080143",
      "EKE080143",
      "DOE000001",
      "AAA000001",
      "CCC000003"
    ),
    season = c(2025L, 2025L, 2026L, 2025L, 2025L, 2025L),
    ngs_ids = ngs_ids
  )
  # NGS fills BAR591037. The roster gsis_id wins for EKE080143. NGS can't
  # give a gsis_id the rosters use (DOE000001) or one it gives to two players
  # (AAA000001).
  expect_equal(
    out,
    c(
      "00-0040789",
      "00-0040793",
      "00-0040793",
      "DOE000001",
      "AAA000001",
      "CCC000003"
    )
  )
})

test_that(".basis_summarise() lists a player once after he got a gsis_id (#25)", {
  roster <- dplyr::bind_rows(
    new_raw_roster(
      season = 2026L,
      player_gsis_id = "00-0040793",
      player_esb_id = "EKE080143",
      player_status = "DEV"
    ),
    new_raw_roster(
      season = 2025L,
      player_gsis_id = NA,
      player_esb_id = "EKE080143",
      player_status = "DEV"
    )
  )
  basis <- .basis_summarise(roster)
  expect_equal(basis$gsis_id, "00-0040793")
  expect_equal(basis$rookie_season, 2025L)
  expect_equal(basis$last_season, 2026L)
})

test_that(".basis_summarise() returns one row per player even with ties", {
  roster <- dplyr::bind_rows(
    new_raw_roster(team_abbreviation = "NYJ"),
    new_raw_roster(team_abbreviation = "NYG")
  )
  expect_equal(nrow(.basis_summarise(roster)), 1)
})

test_that(".basis_supplement_rosters() adds missing players only", {
  roster <- new_raw_roster()
  rosters <- tibble::tibble(
    season = c(2020L, 2023L, 2024L, 2023L),
    team = c("NYJ", "IND", "IND", "DET"),
    smart_id = NA_character_,
    college = c("State", "Alabama", "Alabama", "Texas"),
    full_name = c(
      "John Doe",
      "Emil Ekiyor Jr.",
      "Emil Ekiyor Jr.",
      "Known Esb"
    ),
    birth_date = as.Date("2000-01-22"),
    first_name = c("John", "Emil", "Emil", "Known"),
    football_name = NA_character_,
    esb_id = c("DOE000001", "EKI782506", "EKI782506", "DOE000001"),
    gsis_id = c("00-0000001", "00-0038432", "00-0038432", "00-0099999"),
    headshot_url = NA_character_,
    height = 75L,
    jersey_number = 60L,
    last_name = c("Doe", "Ekiyor", "Ekiyor", "Esb"),
    years_exp = 0L,
    position = "QB",
    status = "ACT",
    weight = 320L
  )
  out <- suppressMessages(
    .basis_supplement_rosters(roster, seasons = 2020:2024, load = \(seasons) {
      rosters
    })
  )
  expect_equal(unique(out$player_gsis_id), c("00-0000001", "00-0038432"))
  expect_equal(out$player_position_group, c("QB", "QB", "QB"))

  basis <- .basis_summarise(out)
  ekiyor <- basis[basis$gsis_id == "00-0038432", ]
  expect_equal(ekiyor$rookie_season, 2023L)
  expect_equal(ekiyor$last_season, 2024L)
  expect_equal(ekiyor$college_name, "Alabama")
})

test_that(".basis_supplement_rosters() continues if rosters can't be loaded", {
  roster <- new_raw_roster()
  out <- suppressMessages(
    .basis_supplement_rosters(roster, seasons = 2020, load = \(seasons) {
      stop("offline")
    })
  )
  expect_identical(out, roster)
})

test_that(".basis_supplement_rosters() treats blank esb_ids as missing", {
  rosters <- tibble::tibble(
    season = 2021L,
    team = "NYJ",
    smart_id = NA_character_,
    college = "State",
    full_name = "Cary Angeline",
    birth_date = as.Date("1998-07-01"),
    first_name = "Cary",
    football_name = NA_character_,
    esb_id = "",
    gsis_id = "00-0036806",
    headshot_url = NA_character_,
    height = 78L,
    jersey_number = 80L,
    last_name = "Angeline",
    years_exp = 0L,
    position = "TE",
    status = "ACT",
    weight = 250L
  )
  out <- suppressMessages(
    .basis_supplement_rosters(
      new_raw_roster(),
      seasons = 2021,
      load = \(seasons) rosters
    )
  )
  basis <- .basis_summarise(out)
  expect_equal(basis$esb_id[basis$gsis_id == "00-0036806"], NA_character_)
})

test_that("players_basis_release() refuses to release duplicated players", {
  roster <- new_raw_roster()
  dir <- local_release_env(list(basis = .basis_summarise(roster)))
  # the same player twice with different gsis_ids
  local_mocked_bindings(
    .basis_download_raw_roster = function(...) {
      path <- withr::local_tempfile(
        fileext = ".rds",
        .local_envir = parent.frame(3)
      )
      saveRDS(
        dplyr::bind_rows(roster, new_raw_roster(player_gsis_id = "00-0000002")),
        path
      )
      path
    }
  )

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_basis_release(supplement_rosters = FALSE))
  )
  expect_false(dir.exists(file.path(dir, "players_components")))
})

test_that("players_basis_release() releases a valid basis", {
  roster <- new_raw_roster()
  dir <- local_release_env(list(basis = .basis_summarise(roster)))
  path <- withr::local_tempfile(fileext = ".rds")
  saveRDS(dplyr::bind_rows(roster, new_raw_roster(season = 2021L)), path)
  local_mocked_bindings(.basis_download_raw_roster = function(...) path)

  suppressMessages(players_basis_release(supplement_rosters = FALSE))

  saved <- read_dry_run(dir, "players_components", "players_basis")
  expect_equal(saved$gsis_id, "00-0000001")
  expect_equal(saved$last_season, 2021L)
})

test_that("players_basis_release() releases nothing without the released basis", {
  dir <- local_release_env()
  path <- withr::local_tempfile(fileext = ".rds")
  saveRDS(new_raw_roster(), path)
  local_mocked_bindings(.basis_download_raw_roster = function(...) path)

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_basis_release(supplement_rosters = FALSE))
  )
  expect_false(dir.exists(file.path(dir, "players_components")))
})

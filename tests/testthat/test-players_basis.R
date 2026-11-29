test_that(".basis_resolve_gsis() uses a later gsis_id for placeholder rows", {
  out <- .basis_resolve_gsis(
    gsis_id = c(NA, "00-0040793", NA),
    esb_id = c("EKE080143", "EKE080143", "BEA416041"),
    season = c(2025L, 2026L, 2026L)
  )
  expect_equal(out, c("00-0040793", "00-0040793", "BEA416041"))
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

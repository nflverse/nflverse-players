test_that(".espn_plausible() checks date of birth and era", {
  cases <- tibble::tribble(
    ~case                        , ~birth_date  , ~espn_dob    , ~rookie , ~last , ~expected ,
    "player_1978_espn_born_2003" , NA           , "2003-02-02" , 1978L   , 1978L , FALSE     ,
    "dob_11_years_apart"         , "1986-03-03" , "1975-02-02" , 2009L   , 2010L , FALSE     ,
    "january_1st_placeholder"    , "1985-01-01" , "1985-01-25" , 2009L   , 2010L , TRUE      ,
    "nothing_known"              , NA           , NA           , 2000L   , 2001L , TRUE      ,
    "rookie_season_1974_cutoff"  , "1927-09-17" , "1927-09-17" , 1974L   , 1975L , TRUE      ,
    "rookie_2009_espn_born_1950" , NA           , "1950-01-01" , 2009L   , 2010L , FALSE     ,
    "year_typo_same_month_day"   , "1959-02-01" , "1951-02-01" , 1984L   , 1999L , TRUE      ,
    "dob_2_years_apart"          , "1985-05-14" , "1983-03-05" , 2008L   , 2013L , TRUE      ,
    "year_typo_fails_age_check"  , "1975-07-18" , "1979-07-18" , 1997L   , 1997L , TRUE
  )
  plausible <- .espn_plausible(
    birth_date = cases$birth_date,
    espn_dob = as.Date(cases$espn_dob),
    rookie_season = cases$rookie,
    last_season = cases$last,
    current_season = 2026L
  )
  expect_equal(
    rlang::set_names(plausible, cases$case),
    rlang::set_names(cases$expected, cases$case)
  )
})

test_that(".espn_plausible() rejects active ESPN rookies for former players", {
  plausible <- .espn_plausible(
    birth_date = NA,
    espn_dob = as.Date(NA),
    rookie_season = c(1978L, 2026L, 2009L, 2009L),
    last_season = c(1978L, 2026L, 2023L, 2009L),
    espn_active = c(TRUE, TRUE, TRUE, TRUE),
    espn_experience = c(0L, 0L, 15L, NA),
    current_season = 2026L
  )
  expect_equal(plausible, c(FALSE, TRUE, TRUE, TRUE))
})

test_that(".espn_clean_basis() keeps the most complete record and the lower ID", {
  espn_basis <- dplyr::bind_rows(
    new_espn_basis(
      espn_id = "16800",
      full_name = "Davante Adams",
      dob = as.Date("1992-12-24")
    ),
    new_espn_basis(
      espn_id = "2589699",
      full_name = "Davante Adams",
      dob = as.Date("1992-12-24")
    ),
    new_espn_basis(
      espn_id = "1754",
      full_name = "Akili Smith",
      dob = as.Date("1975-08-21")
    ),
    new_espn_basis(
      espn_id = "3999905",
      full_name = "Akili Smith",
      dob = as.Date("1975-08-21"),
      jersey = NA,
      experience_years = NA
    )
  )
  expect_setequal(.espn_clean_basis(espn_basis)$espn_id, c("16800", "1754"))
})

test_that(".espn_clean_basis() never collapses records without date of birth", {
  espn_basis <- dplyr::bind_rows(
    new_espn_basis(espn_id = "1", full_name = "T.J. Carter", dob = as.Date(NA)),
    new_espn_basis(espn_id = "2", full_name = "T.J. Carter", dob = as.Date(NA))
  )
  expect_setequal(.espn_clean_basis(espn_basis)$espn_id, c("1", "2"))
})

test_that(".espn_match() gives a rookie's ID to the rookie, not the veteran", {
  quiet_joins()
  basis <- dplyr::bind_rows(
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
  espn_basis <- new_espn_basis(
    espn_id = "4685970",
    full_name = "Kenneth Harris",
    first_name = "Kenneth",
    last_name = "Harris",
    dob = as.Date("2003-02-02")
  )
  matched <- .espn_match(basis, espn_basis, current_season = 2026L)
  expect_equal(matched$gsis_id, "00-0041320")
  expect_equal(matched$espn_match_method, "full_name_dob")
})

test_that(".espn_match() uses ESPN's rookie status if dates of birth are missing", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "THO581952",
      display_name = "James Thompson",
      first_name = "James",
      last_name = "Thompson",
      birth_date = "1953-01-09",
      jersey_number = NA,
      weight = NA,
      rookie_season = 1978L,
      last_season = 1978L
    ),
    new_basis(
      gsis_id = "00-0041363",
      display_name = "James Thompson Jr.",
      first_name = "James",
      last_name = "Thompson",
      birth_date = "2002-08-29",
      jersey_number = NA,
      weight = NA,
      rookie_season = 2026L,
      last_season = 2026L
    )
  )
  espn_basis <- new_espn_basis(
    espn_id = "4693371",
    full_name = "James Thompson Jr.",
    first_name = "James",
    last_name = "Thompson",
    dob = as.Date(NA),
    jersey = NA,
    active = TRUE,
    experience_years = 0L
  )
  matched <- .espn_match(basis, espn_basis, current_season = 2026L)
  expect_equal(matched$gsis_id, "00-0041363")
})

test_that(".espn_match() doesn't match a veteran when the rookie is missing", {
  quiet_joins()
  basis <- new_basis(
    gsis_id = "THO581952",
    display_name = "James Thompson",
    first_name = "James",
    last_name = "Thompson",
    birth_date = NA,
    jersey_number = NA,
    weight = NA,
    rookie_season = 1978L,
    last_season = 1978L
  )
  espn_basis <- new_espn_basis(
    espn_id = "4693371",
    full_name = "James Thompson",
    first_name = "James",
    last_name = "Thompson",
    dob = as.Date("2003-02-02")
  )
  expect_equal(nrow(.espn_match(basis, espn_basis, current_season = 2026L)), 0)
})

test_that(".espn_match() matches by jersey and weight", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(gsis_id = "00-0000001", birth_date = NA, weight = NA),
    new_basis(
      gsis_id = "00-0000002",
      display_name = "Jim Roe",
      first_name = "Jim",
      last_name = "Roe",
      birth_date = NA,
      jersey_number = NA,
      weight = 250L
    )
  )
  espn_basis <- dplyr::bind_rows(
    new_espn_basis(espn_id = "1", dob = as.Date(NA)),
    new_espn_basis(
      espn_id = "2",
      full_name = "Jim Roe",
      first_name = "Jim",
      last_name = "Roe",
      dob = as.Date(NA),
      jersey = "99",
      weight = 250
    )
  )
  matched <- .espn_match(basis, espn_basis, current_season = 2026L)
  expect_equal(matched$espn_id, c("1", "2"))
  expect_equal(
    matched$espn_match_method,
    c("full_name_jersey", "full_name_weight")
  )
})

test_that(".espn_upsert_raw() drops new variables and upserts by espn_id", {
  current <- data.frame(espn_id = c("1", "2"), full_name = c("A", "B"))
  new <- data.frame(
    espn_id = c("2", "3"),
    full_name = c("B2", "C"),
    slug = c("b", "c")
  )
  out <- suppressMessages(.espn_upsert_raw(current, new))
  expect_equal(out$espn_id, c("1", "2", "3"))
  expect_equal(out$full_name, c("A", "B2", "C"))
  expect_named(out, c("espn_id", "full_name"))
})

test_that(".espn_check_previous() explains why a previous match is dropped", {
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0000001",
      birth_date = "1960-01-01",
      rookie_season = 1982L,
      last_season = 1984L
    ),
    new_basis(gsis_id = "00-0000002"),
    new_basis(gsis_id = "00-0000003")
  )
  espn_basis <- dplyr::bind_rows(
    new_espn_basis(espn_id = "16800", dob = as.Date("1992-12-24")),
    new_espn_basis(espn_id = "1001")
  )
  previous <- new_previous(
    gsis_id = c("00-0000001", "00-0000002", "00-0000003", "00-9999999"),
    id = c("16800", "1001", "404", "1001")
  )

  reasons <- .espn_check_previous(
    previous,
    basis,
    espn_basis,
    current_season = 2026L
  )

  expect_equal(
    reasons,
    c("implausible_dob_or_era", NA, "id_not_in_source", "gsis_not_in_basis")
  )
})

test_that(".espn_prepare_raw() drops non-player rows and parses dates", {
  resp <- data.frame(
    espn_id = c("1", "1", "2", "3"),
    uid = "u",
    guid = "g",
    slug = "s",
    display_name = c("John Doe", "John Doe", "[Team] Jets", "Jets Team"),
    date_of_birth = c("1990-05-05T07:00Z", "1990-05-05T07:00Z", NA, NA)
  )

  out <- .espn_prepare_raw(resp)

  expect_equal(out$espn_id, "1")
  expect_equal(out$dob, as.Date("1990-05-05"))
  expect_named(out, c("espn_id", "display_name", "date_of_birth", "dob"))
})

# players_espn_release() end to end -----------------------------------------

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

test_that("players_espn_release() moves a wrongly matched ID to the rookie", {
  withr::local_envvar(PLAYERS_MAX_CHANGE_SHARE = "1")
  dir <- local_release_env(list(
    basis = espn_release_basis(),
    espn = tibble::tibble(
      gsis_id = c("00-0000001", "00-0026836"),
      espn_id = c("1001", "4685970"),
      espn_match_method = c("full_name_dob", NA)
    )
  ))
  local_mocked_bindings(.espn_basis_load = function() espn_release_source())

  out <- suppressMessages(players_espn_release(mode = "reconcile"))

  saved <- read_dry_run(dir, "players_components", "players_espn")
  expect_named(saved, c("gsis_id", "espn_id", "espn_match_method"))
  expect_equal(
    saved[c("gsis_id", "espn_id")],
    tibble::tibble(
      gsis_id = c("00-0000001", "00-0041320"),
      espn_id = c("1001", "4685970")
    )
  )
  report <- attr(out, "reconcile_report")
  expect_equal(report$status[report$gsis_id == "00-0026836"], "removed")
})

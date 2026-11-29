test_that(".espn_plausible() checks date of birth and era", {
  plausible <- .espn_plausible(
    birth_date = c(
      NA,
      "1986-03-03",
      "1985-01-01",
      NA,
      "1927-09-17",
      NA,
      "1959-02-01",
      "1985-05-14",
      "1975-07-18"
    ),
    espn_dob = as.Date(c(
      "2003-02-02",
      "1975-02-02",
      "1985-01-25",
      NA,
      "1927-09-17",
      "1950-01-01",
      "1951-02-01",
      "1983-03-05",
      "1979-07-18"
    )),
    rookie_season = c(
      1978L,
      2009L,
      2009L,
      2000L,
      1974L,
      2009L,
      1984L,
      2008L,
      1997L
    ),
    last_season = c(
      1978L,
      2010L,
      2010L,
      2001L,
      1975L,
      2010L,
      1999L,
      2013L,
      1997L
    ),
    current_season = 2026L
  )
  # 1978 player with an ESPN record born 2003
  # dates of birth 11 years apart
  # basis date of birth is a January 1st placeholder, close enough
  # nothing known
  # rookie season truncated by the first roster in 1974
  # 2009 rookie with an ESPN record born 1950
  # typo in the year (same month and day)
  # dates of birth 2 years apart (noisy data, still the same player)
  # typo in the year that would fail the age check
  expect_equal(
    plausible,
    c(FALSE, FALSE, TRUE, TRUE, TRUE, FALSE, TRUE, TRUE, TRUE)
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

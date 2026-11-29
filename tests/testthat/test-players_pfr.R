test_that(".pfr_plausible() rejects namesakes from another era", {
  plausible <- .pfr_plausible(
    rookie_season = c(2009L, 2023L, 1974L, 2010L, 1980L, 2002L),
    last_season = c(2010L, 2025L, 1976L, 2012L, 1980L, 2002L),
    pfr_rookie_season = c(1964L, 2024L, 1968L, NA, NA, 2024L),
    pfr_latest_season = c(1969L, NA, 1976L, NA, NA, NA),
    pfr_is_active = c(0L, 1L, 0L, 0L, 1L, 1L),
    current_season = 2026L
  )
  # Mike Reilly 2009 vs Mike Reilly 1964-69
  # Chris Smith rookie roster 2023, first PFR season 2024
  # career that started before the first roster in 1974
  # unknown PFR seasons
  # unknown PFR seasons but PFR says active while basis player is long gone
  # Chris Smith 2002 vs active Chris Smith since 2024
  expect_equal(plausible, c(FALSE, TRUE, TRUE, TRUE, FALSE, FALSE))
})

test_that(".pfr_plausible() treats unknown basis seasons as plausible", {
  plausible <- .pfr_plausible(NA_integer_, NA_integer_, 1990L, 1995L, 0L, 2026L)
  expect_equal(plausible, TRUE)
})

test_that(".pfr_match() doesn't give an old namesake's ID to a modern player", {
  quiet_joins()
  basis <- new_basis(
    gsis_id = "00-0026567",
    display_name = "Mike Reilly",
    first_name = "Mike",
    last_name = "Reilly",
    rookie_season = 2009L,
    last_season = 2010L
  )
  pfr_basis <- new_pfr_basis(
    pfr_id = "ReilMi20",
    full_name = "Mike Reilly",
    rookie_season = 1964L,
    latest_season = 1969L
  )
  expect_equal(nrow(.pfr_match(basis, pfr_basis, current_season = 2026L)), 0)
})

test_that(".pfr_match() prefers name and rookie season", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "ANT103822",
      display_name = "Charles Anthony",
      first_name = "Charles",
      last_name = "Anthony",
      rookie_season = 1974L,
      last_season = 1974L
    ),
    new_basis(
      gsis_id = "00-0000384",
      display_name = "Charles Anthony",
      first_name = "Charles",
      last_name = "Anthony",
      rookie_season = 1996L,
      last_season = 1996L
    )
  )
  pfr_basis <- new_pfr_basis(
    pfr_id = "AnthCh20",
    full_name = "Charles Anthony",
    rookie_season = 1974L,
    latest_season = NA_integer_
  )
  matched <- .pfr_match(basis, pfr_basis, current_season = 2026L)
  expect_equal(matched$gsis_id, "ANT103822")
  expect_equal(matched$pfr_match_method, "name_rookie_season")
})

test_that(".pfr_match() doesn't let an implausible namesake block the right match", {
  quiet_joins()
  basis <- dplyr::bind_rows(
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
      last_season = 2025L
    )
  )
  pfr_basis <- new_pfr_basis(
    pfr_id = "SmitCh06",
    full_name = "Chris Smith",
    rookie_season = 2024L,
    latest_season = NA_integer_,
    is_active = 1L
  )
  matched <- .pfr_match(basis, pfr_basis, current_season = 2026L)
  expect_equal(matched$gsis_id, "00-0038661")
  expect_equal(matched$pfr_id, "SmitCh06")
})

test_that(".pfr_match() drops ambiguous matches", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0000001",
      rookie_season = 2012L,
      last_season = 2014L
    ),
    new_basis(
      gsis_id = "00-0000002",
      rookie_season = 2013L,
      last_season = 2015L
    )
  )
  pfr_basis <- new_pfr_basis(rookie_season = 2011L, latest_season = 2015L)
  expect_equal(nrow(.pfr_match(basis, pfr_basis, current_season = 2026L)), 0)
})

test_that(".pfr_basis_parse() parses seasons", {
  text <- "ReilMi20,Mike Reilly,1964-1969,0\nAnthCh20,Charles Anthony,1974,0\nEkejPa00,Paschal Ekeji,,1"
  parsed <- .pfr_basis_parse(text)
  expect_equal(parsed$rookie_season, c(1964L, 1974L, NA))
  expect_equal(parsed$latest_season, c(1969L, NA, NA))
  expect_equal(parsed$is_active, c(0L, 0L, 1L))
})

test_that(".pfr_check_previous() explains why a previous match is dropped", {
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0000001",
      rookie_season = 2009L,
      last_season = 2010L
    ),
    new_basis(
      gsis_id = "00-0000002",
      rookie_season = 2012L,
      last_season = 2015L
    ),
    new_basis(
      gsis_id = "00-0000003",
      rookie_season = 2012L,
      last_season = 2015L
    )
  )
  pfr_basis <- dplyr::bind_rows(
    new_pfr_basis(
      pfr_id = "OldxPl00",
      rookie_season = 1964L,
      latest_season = 1969L
    ),
    new_pfr_basis(pfr_id = "GoodPl00")
  )
  previous <- new_previous(
    gsis_id = c("00-0000001", "00-0000002", "00-0000003", "00-9999999"),
    id = c("OldxPl00", "GoodPl00", "GoneId00", "GoodPl00")
  )
  reasons <- .pfr_check_previous(
    previous,
    basis,
    pfr_basis,
    current_season = 2026L
  )
  expect_equal(
    reasons,
    c("implausible_era", NA, "id_not_in_source", "gsis_not_in_basis")
  )
})

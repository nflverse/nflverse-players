test_that(".pfr_plausible() rejects namesakes from another era", {
  cases <- tibble::tribble(
    ~case                      , ~rookie , ~last , ~pfr_rookie , ~pfr_last , ~active , ~expected ,
    "reilly_2009_vs_1964"      , 2009L   , 2010L , 1964L       , 1969L     , 0L      , FALSE     ,
    "smith_roster_2023_pfr_24" , 2023L   , 2025L , 2024L       , NA        , 1L      , TRUE      ,
    "career_before_1974"       , 1974L   , 1976L , 1968L       , 1976L     , 0L      , TRUE      ,
    "unknown_pfr_seasons"      , 2010L   , 2012L , NA          , NA        , 0L      , TRUE      ,
    "unknown_but_active"       , 1980L   , 1980L , NA          , NA        , 1L      , FALSE     ,
    "smith_2002_vs_active"     , 2002L   , 2002L , 2024L       , NA        , 1L      , FALSE
  )
  plausible <- .pfr_plausible(
    rookie_season = cases$rookie,
    last_season = cases$last,
    pfr_rookie_season = cases$pfr_rookie,
    pfr_latest_season = cases$pfr_last,
    pfr_is_active = cases$active,
    current_season = 2026L
  )
  expect_equal(
    rlang::set_names(plausible, cases$case),
    rlang::set_names(cases$expected, cases$case)
  )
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
  expect_equal(matched$pfr_match_method, "name_seasons")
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

test_that(".pfr_match() tells apart players of the same name by their seasons", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0001886",
      display_name = "Chad Brown",
      rookie_season = 1993L,
      last_season = 1995L
    ),
    new_basis(
      gsis_id = "00-0001887",
      display_name = "Chad Brown",
      rookie_season = 1993L,
      last_season = 2007L
    )
  )
  pfr_basis <- new_pfr_basis(
    pfr_id = c("BrowCh04", "BrowCh20"),
    full_name = "Chad Brown",
    rookie_season = 1993L,
    latest_season = c(2007L, 1995L)
  )
  matched <- .pfr_match(basis, pfr_basis, current_season = 2026L)
  expect_equal(
    rlang::set_names(matched$pfr_id, matched$gsis_id),
    c("00-0001886" = "BrowCh20", "00-0001887" = "BrowCh04")
  )
  expect_all_equal(matched$pfr_match_method, "name_seasons")
})

test_that(".pfr_match() matches a nickname but not another first name", {
  quiet_joins()
  basis <- dplyr::bind_rows(
    new_basis(
      gsis_id = "00-0003390",
      display_name = "Jim Covert",
      first_name = "James",
      last_name = "Covert",
      rookie_season = 1983L,
      last_season = 1991L
    ),
    new_basis(
      gsis_id = "00-0037740",
      display_name = "Jordan Williams",
      first_name = "Jordan",
      last_name = "Williams",
      rookie_season = 2022L,
      last_season = 2022L
    )
  )
  pfr_basis <- new_pfr_basis(
    pfr_id = c("CoveJi00", "WillJo16"),
    full_name = c("Jimbo Covert", "Jonah Williams"),
    rookie_season = c(1983L, 2021L),
    latest_season = c(1990L, 2022L)
  )
  matched <- .pfr_match(basis, pfr_basis, current_season = 2026L)
  expect_equal(matched$gsis_id, "00-0003390")
  expect_equal(matched$pfr_id, "CoveJi00")
  expect_equal(matched$pfr_match_method, "name_variant")
})

test_that(".pfr_first_names_compatible() accepts nicknames and initials", {
  cases <- tibble::tribble(
    ~a          , ~b         , ~expected ,
    "dave"      , "david"    , TRUE      ,
    "jim"       , "james"    , TRUE      ,
    "irv"       , "irvin"    , TRUE      ,
    "tj"        , "trevor"   , TRUE      ,
    "johnathan" , "jonathan" , TRUE      ,
    "jordan"    , "jonah"    , FALSE     ,
    "josh"      , "jason"    , FALSE     ,
    "cliff"     , "chris"    , FALSE     ,
    "raghib"    , "rocket"   , FALSE
  )
  expect_equal(
    .pfr_first_names_compatible(cases$a, cases$b),
    cases$expected
  )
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
    key = c("DOE000001", "DOE000002", "DOE000003", "DOE999999"),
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
    c("implausible_era", NA, "id_not_in_source", "key_not_in_basis")
  )
})

# players_pfr_release() end to end ------------------------------------------

test_that("players_pfr_release() moves a wrongly matched ID to the rookie", {
  withr::local_envvar(PLAYERS_MAX_CHANGE_SHARE = "1")
  dir <- local_release_env(list(
    basis = pfr_release_basis(),
    pfr = pfr_release_previous()
  ))

  out <- run_pfr_release()

  saved <- read_dry_run(dir, "players_components", "players_pfr")
  expect_named(saved, c("gsis_id", "esb_id", "pfr_id", "pfr_match_method"))
  expect_equal(
    saved[c("gsis_id", "pfr_id")],
    tibble::tibble(
      gsis_id = c("00-0000001", "00-0000005", "00-0038661"),
      pfr_id = c("DoexJo00", "JoneRo00", "SmitCh06")
    )
  )
  report <- attr(out, "reconcile_report")
  veteran <- report[report$gsis_id == "00-0020895", ]
  expect_equal(veteran$status, "removed")
  expect_equal(veteran$reason, "implausible_era")
  expect_true(file.exists(file.path(
    dir,
    "reports",
    "pfr_reconcile_report.csv"
  )))
})

test_that("players_pfr_release() rebuild mode drops matches it can't reproduce", {
  withr::local_envvar(PLAYERS_MAX_CHANGE_SHARE = "1")
  local_release_env(list(
    basis = pfr_release_basis(),
    pfr = pfr_release_previous()
  ))

  out <- run_pfr_release(mode = "rebuild")

  expect_equal(out$gsis_id, c("00-0000001", "00-0038661"))
  report <- attr(out, "reconcile_report")
  expect_equal(report$reason[report$gsis_id == "00-0000005"], "rebuild")
})

test_that("players_pfr_release() never matches an ID that a patch assigns", {
  withr::local_envvar(PLAYERS_MAX_CHANGE_SHARE = "1")
  local_release_env(
    list(basis = pfr_release_basis(), pfr = pfr_release_previous()),
    patches = new_patches(gsis_id = "00-0000005", to = "DoexJo00")
  )

  out <- run_pfr_release()

  expect_false("DoexJo00" %in% out$pfr_id[out$gsis_id != "00-0000005"])
  report <- attr(out, "reconcile_report")
  expect_equal(
    report$reason[report$gsis_id == "00-0000001"],
    "id_reserved_by_patch"
  )
})

test_that("players_pfr_release() refuses to reconcile without the previous mapping", {
  local_release_env(list(basis = pfr_release_basis()))
  local_mocked_bindings(.pfr_basis_load = function(...) pfr_release_source())

  expect_snapshot(error = TRUE, players_pfr_release(mode = "reconcile"))
})

test_that("players_pfr_release() rebuilds without the previous mapping", {
  local_release_env(list(basis = pfr_release_basis()))

  out <- run_pfr_release(mode = "rebuild")

  expect_equal(out$pfr_id, c("DoexJo00", "SmitCh06"))
})

test_that("players_pfr_release() refuses to release large changes", {
  withr::local_envvar(PLAYERS_MAX_CHANGE_SHARE = "0.05")
  dir <- local_release_env(list(
    basis = pfr_release_basis(),
    pfr = pfr_release_previous()
  ))
  local_mocked_bindings(.pfr_basis_load = function(...) pfr_release_source())

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_pfr_release(mode = "reconcile"))
  )
  expect_false(file.exists(file.path(dir, "players_components")))
})

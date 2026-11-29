new_draft <- function() {
  tibble::tibble(
    join_id = c("AnthCh20", "ESB000002"),
    draft_year = c(1974L, 2010L),
    draft_round = c(15L, 1L),
    draft_pick = c(366L, 5L),
    draft_team = c("LAC", "NYJ")
  )
}

test_that(".join_draft() removes stale draft data after a pfr_id changed", {
  players <- tibble::tibble(
    gsis_id = c("00-0000384", "ANT103822"),
    esb_id = c("ANT099322", "ANT103822"),
    pfr_id = c("AnthCh20", NA)
  )
  joined <- .join_draft(players, new_draft())
  expect_equal(joined$draft_year, c(1974L, NA))

  # a manual overwrite moves the pfr_id to the right player
  joined$pfr_id <- c(NA, "AnthCh20")
  rejoined <- .join_draft(joined, new_draft())
  expect_equal(rejoined$draft_year, c(NA, 1974L))
  expect_equal(rejoined$draft_pick, c(NA, 366L))
})

test_that(".join_draft() prefers esb_id over pfr_id", {
  draft <- dplyr::bind_rows(
    new_draft(),
    tibble::tibble(
      join_id = "PlayPl00",
      draft_year = 2009L,
      draft_round = 7L,
      draft_pick = 250L,
      draft_team = "DET"
    )
  )
  players <- tibble::tibble(
    gsis_id = "A",
    esb_id = "ESB000002",
    pfr_id = "PlayPl00"
  )
  joined <- .join_draft(players, draft)
  expect_equal(joined$draft_year, 2010L)
  expect_equal(nrow(joined), 1)
})

test_that(".draft_prepare() keeps the later draft of players drafted twice", {
  draft <- tibble::tibble(
    join_id = c("JackBo00", "JackBo00", NA),
    draft_year = c(1986L, 1987L, 1990L),
    draft_round = 1L,
    draft_pick = 1L,
    draft_team = c("TB", "RAI", "NYJ")
  )
  prepared <- .draft_prepare(draft)
  expect_equal(prepared$draft_year, 1987L)
  expect_equal(prepared$draft_team, "LV")
})

test_that(".draft_date_range() covers late drafts", {
  range <- .draft_date_range(2014)
  expect_contains(range, as.Date(c("2014-04-23", "2014-05-08", "2014-05-10")))
})

# players_build_dataset() end to end ----------------------------------------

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

test_that("players_build_dataset() releases overwritten IDs with matching draft data", {
  components <- build_components()
  components$full <- components$basis
  dir <- local_release_env(
    components,
    manual = new_manual(
      gsis_id = c("00-0000384", "ANT103822"),
      pfr_id = c("", "AnthCh20")
    )
  )

  out <- suppressMessages(players_build_dataset(release = TRUE))

  released <- read_dry_run(dir, "players_components", "players_full")
  expect_equal(released, out, ignore_attr = TRUE)
  expect_equal(released$pfr_id, c(NA, "AnthCh20"))
  expect_equal(released$draft_year, c(NA, 1974L))
  no_overwrites <- read_dry_run(
    dir,
    "players_components",
    "players_full_no_overwrites"
  )
  expect_equal(
    no_overwrites$pfr_id[no_overwrites$gsis_id == "00-0000384"],
    "AnthCh20"
  )
  expect_true(file.exists(file.path(dir, "players", "players.rds")))
})

test_that("players_build_dataset() releases nothing if a check fails", {
  components <- build_components()
  components$full <- components$basis
  # assigns an ESPN ID that is already matched to another player
  dir <- local_release_env(
    components,
    manual = new_manual(gsis_id = "ANT103822", espn_id = "1001")
  )

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_build_dataset(release = TRUE))
  )
  expect_false(dir.exists(file.path(dir, "players_components")))
  expect_false(dir.exists(file.path(dir, "players")))
})

test_that("players_build_dataset() can't release without checks", {
  expect_snapshot(
    error = TRUE,
    players_build_dataset(release = TRUE, check = FALSE)
  )
})

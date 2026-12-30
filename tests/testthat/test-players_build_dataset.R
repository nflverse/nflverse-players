test_that(".join_draft() removes stale draft data after a pfr_id changed", {
  players <- tibble::tibble(
    gsis_id = c("00-0000384", "ANT103822"),
    esb_id = c("ANT099322", "ANT103822"),
    pfr_id = c("AnthCh20", NA)
  )
  joined <- .join_draft(players, new_draft())
  expect_equal(joined$draft_year, c(1974L, NA))

  # an ID patch moves the pfr_id to the right player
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

test_that("players_build_dataset() releases patched values with matching draft data", {
  components <- build_components()
  components$full <- components$basis
  dir <- local_release_env(
    components,
    patches = new_patches(
      esb_id = c("ANT099322", "ANT103822", "ANT103822"),
      column = c("pfr_id", "birth_date", "pfr_id"),
      from = c(NA, "1990-05-05", NA),
      to = c(NA, "1951-03-01", "AnthCh20")
    )
  )

  out <- suppressMessages(players_build_dataset(release = TRUE))

  released <- read_dry_run(dir, "players_components", "players_full")
  expect_equal(released, out, ignore_attr = TRUE)
  expect_equal(released$pfr_id, c(NA, "AnthCh20"))
  expect_equal(released$birth_date, c("1990-05-05", "1951-03-01"))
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

test_that("players_build_dataset() keeps OTC rows without gsis_id or pff_id", {
  components <- build_components()
  components$ngs <- dplyr::bind_rows(
    components$ngs,
    tibble::tibble(gsis_id = "ANT103822", nfl_id = "40002")
  )
  # rows 2 and 3 share an nfl_id, so row 3 must not be linked
  components$otc <- tibble::tibble(
    otc_id = c("1", "2", "3"),
    gsis_id = c(NA, "ANT103822", NA),
    gsis_it_id = c("40001", "40002", "40002"),
    pff_id = c("11", NA, "12")
  )
  local_release_env(components, patches = new_patches())

  out <- suppressMessages(players_build_dataset(check = FALSE))

  expect_equal(out$gsis_id, c("00-0000384", "ANT103822"))
  expect_equal(out$otc_id, c("1", "2"))
  expect_equal(out$pff_id, c("11", NA))
})

test_that("players_build_dataset() releases no attributes of checks and patches", {
  components <- build_components()
  components$full <- components$basis
  attr(components$full, "players_check") <- "check of the previous release"
  dir <- local_release_env(
    components,
    patches = new_patches(
      esb_id = "ANT103822",
      column = "birth_date",
      from = "1990-05-05",
      to = "1951-03-01"
    )
  )

  out <- suppressMessages(players_build_dataset(release = TRUE))

  plain <- c("names", "row.names", "class")
  released <- read_dry_run(dir, "players", "players")
  expect_setequal(names(attributes(released)), plain)
  row_attrs <- lapply(attr(out, "players_check")$rows, \(r) {
    names(attributes(r))
  })
  expect_in(unlist(row_attrs), plain)
})

test_that("players_build_dataset() releases nothing if a check fails", {
  components <- build_components()
  components$full <- components$basis
  # assigns an ESPN ID that is already matched to another player
  dir <- local_release_env(
    components,
    patches = new_patches(esb_id = "ANT103822", column = "espn_id", to = "1001")
  )

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_build_dataset(release = TRUE))
  )
  expect_false(dir.exists(file.path(dir, "players_components")))
  expect_false(dir.exists(file.path(dir, "players")))
})

test_that("players_build_dataset() releases nothing without the released dataset", {
  dir <- local_release_env(build_components())

  expect_snapshot(
    error = TRUE,
    suppressMessages(players_build_dataset(release = TRUE))
  )
  expect_false(dir.exists(file.path(dir, "players_components")))
})

test_that("players_build_dataset() can't release without checks", {
  expect_snapshot(
    error = TRUE,
    players_build_dataset(release = TRUE, check = FALSE)
  )
})

test_that("matches and patched IDs survive a new gsis_id and a missing esb_id", {
  patches <- new_patches(esb_id = "EKE080143", column = "nfl_id", to = "40099")
  first <- run_pipeline(pipeline_roster(), pipeline_released(), patches)
  second <- run_pipeline(
    pipeline_roster(rookie_gsis_id = "00-0040793"),
    first[c("basis", "pfr", "espn", "full")],
    patches
  )

  expect_named(
    second$full,
    c(
      "gsis_id",
      "display_name",
      "common_first_name",
      "first_name",
      "last_name",
      "short_name",
      "football_name",
      "suffix",
      "esb_id",
      "nfl_id",
      "pfr_id",
      "pff_id",
      "otc_id",
      "espn_id",
      "smart_id",
      "birth_date",
      "position_group",
      "position",
      "ngs_position_group",
      "ngs_position",
      "height",
      "weight",
      "headshot",
      "college_name",
      "college_conference",
      "jersey_number",
      "rookie_season",
      "last_season",
      "latest_team",
      "status",
      "ngs_status",
      "ngs_status_short_description",
      "years_of_experience",
      "pff_position",
      "pff_status",
      "draft_year",
      "draft_round",
      "draft_pick",
      "draft_team"
    )
  )
  expect_equal(
    second$full[c("gsis_id", "esb_id", "pfr_id", "espn_id", "nfl_id")],
    tibble::tibble(
      gsis_id = c("00-0036806", "00-0040793"),
      esb_id = c(NA, "EKE080143"),
      pfr_id = c("DoexJo01", "EkejPa00"),
      espn_id = c("4400002", "4700001"),
      nfl_id = c(NA, "40099")
    ),
    ignore_attr = TRUE
  )
  expect_all_equal(second$pfr_report$status, "kept")
  expect_all_equal(second$espn_report$status, "kept")
})

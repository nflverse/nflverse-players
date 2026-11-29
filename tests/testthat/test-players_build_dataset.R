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

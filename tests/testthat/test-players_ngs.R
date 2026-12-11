test_that("players_ngs_release() ignores rows with empty gsis_id", {
  dir <- local_release_env()
  raw <- data.frame(
    season = c(2025L, 2026L),
    gsisId = c("", "00-0040789"),
    gsisItId = c(58805L, 58805L),
    shortName = "D.Barnett",
    footballName = "Dante",
    suffix = NA_character_,
    ngsPosition = NA_character_,
    ngsPositionGroup = NA_character_,
    status = c("RES", "CUT"),
    statusShortDescription = c("Reserve", "Ex/Internat"),
    collegeConference = "Centennial Conference",
    stringsAsFactors = FALSE
  )
  path <- withr::local_tempfile(fileext = ".rds")
  saveRDS(raw, path)
  local_mocked_bindings(.ngs_download_raw_players = function(...) path)

  suppressMessages(players_ngs_release())

  saved <- read_dry_run(dir, "players_components", "players_ngs")
  expect_equal(saved$gsis_id, "00-0040789")
  expect_equal(saved$nfl_id, 58805L)
  expect_equal(saved$ngs_status, "CUT")
})

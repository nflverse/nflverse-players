# These tests check the released data and the manual overwrite file. They need
# internet access. In dry-run mode (see players_dry_run()), components written
# by local dry-run steps are checked instead of released files.

test_that("basis data is not duplicated", {
  skip_if_offline()
  expect_no_duplicated_ids(players_download("basis"))
})

test_that("pfr data is not duplicated", {
  skip_if_offline()
  expect_no_duplicated_ids(players_download("pfr"))
})

test_that("pff data is not duplicated", {
  skip_if_offline()
  expect_no_duplicated_ids(players_download("pff"))
})

test_that("espn data is not duplicated", {
  skip_if_offline()
  expect_no_duplicated_ids(players_download("espn"))
})

test_that("ngs data is not duplicated", {
  skip_if_offline()
  expect_no_duplicated_ids(players_download("ngs"))
})

test_that("manual overwrite is not duplicated", {
  expect_no_duplicated_ids(players_manual_ids_fetch())
})

test_that("manual overwrite does not create duplicates", {
  skip_if_offline()
  data <- players_download("no_overwrites") |>
    players_manual_overwrite()
  expect_no_duplicated_ids(data)
})

test_that("manual overwrite is clean", {
  skip_if_offline()
  manual_ids <- players_manual_ids_fetch()
  cleaned <- players_manual_ids_clean(manual_ids)
  expect_identical(cleaned, manual_ids)
})

test_that("complete dataset is not duplicated", {
  skip_if_offline()
  data <- suppressMessages(players_build_dataset(release = FALSE))
  expect_no_duplicated_ids(data)
})

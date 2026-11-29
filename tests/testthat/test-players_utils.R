test_that("remove_duplicated() drops all rows of duplicated and missing IDs", {
  df <- tibble::tibble(
    gsis_id = c("A", "B", "C", "D", "E"),
    pfr_id = c("1", "1", "2", NA, "")
  )
  expect_equal(remove_duplicated(df, "pfr_id")$gsis_id, "C")
})

test_that("players_validate() detects duplicated esb_ids and smart_ids (#25)", {
  df <- tibble::tibble(
    gsis_id = c("00-0040793", "EKE080143"),
    esb_id = "EKE080143",
    smart_id = "3200454b",
    pfr_id = c(NA, "EkejPa00")
  )
  check <- suppressMessages(players_validate(df))
  expect_equal(nrow(players_validate_extract_duplicated(check, "esb_id")), 2)
  expect_equal(nrow(players_validate_extract_duplicated(check, "smart_id")), 2)
})

test_that("players_validate() passes clean data", {
  expect_no_duplicated_ids(new_basis())
})

test_that(".dry_run_dir() reads options and environment variables", {
  withr::local_options(nflverse.players.dry_run = NULL)
  withr::local_envvar(NFLVERSE_PLAYERS_DRY_RUN = "")
  expect_null(.dry_run_dir())

  withr::local_envvar(NFLVERSE_PLAYERS_DRY_RUN = "true")
  expect_equal(.dry_run_dir(), file.path("build", "dry_run"))

  withr::local_options(nflverse.players.dry_run = "some/dir")
  expect_equal(.dry_run_dir(), "some/dir")

  withr::local_options(nflverse.players.dry_run = FALSE)
  expect_null(.dry_run_dir())
})

test_that("dry run never uploads and players_download() reads local files", {
  local_mocked_bindings(
    nflverse_save = function(...) stop("Tried to upload!"),
    nflverse_upload = function(...) stop("Tried to upload!"),
    .package = "nflversedata"
  )
  dir <- withr::local_tempdir()
  basis <- new_basis()

  suppressMessages(players_dry_run(dir = dir, {
    suppressMessages({
      path <- .players_save(
        basis,
        "players_basis",
        "Players Basis",
        "players_components"
      )
      raw <- withr::local_tempfile(fileext = ".rds")
      saveRDS(basis, raw)
      .players_upload(raw, tag = "raw_roster")
      downloaded <- players_download("basis")
    })
  }))

  expect_true(file.exists(file.path(
    dir,
    "players_components",
    "players_basis.rds"
  )))
  expect_true(file.exists(file.path(dir, "raw_roster", basename(raw))))
  expect_equal(downloaded, basis)
  expect_null(getOption("nflverse.players.dry_run"))
})

test_that("dry run covers every upload in the package", {
  # Every upload has to go through .players_save() or .players_upload().
  # This test fails if somebody calls nflversedata directly.
  r_files <- list.files(
    test_path("..", "..", "R"),
    pattern = "\\.R$",
    full.names = TRUE
  )
  skip_if(length(r_files) == 0, "Package sources not available")
  calls <- unlist(lapply(r_files, function(f) {
    hits <- grep(
      "nflversedata::nflverse_(save|upload)",
      readLines(f),
      value = TRUE
    )
    rep(basename(f), length(hits))
  }))
  expect_equal(calls, c("players_utils.R", "players_utils.R"))
})

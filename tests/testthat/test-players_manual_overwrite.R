test_that("overwrite() keeps, replaces, and removes IDs", {
  original <- c(A = "1", B = "2", C = "3")
  replacement <- c(A = NA, B = "20", C = "")
  expect_equal(overwrite(original, replacement), c("1", "20", NA))
})

test_that("players_manual_overwrite() applies placeholder keys to new gsis IDs", {
  players <- tibble::tibble(
    gsis_id = c("00-0040793", "00-0000002"),
    esb_id = c("EKE080143", "ESB000002"),
    pfr_id = c(NA, "Wrong00"),
    pff_id = NA_character_,
    otc_id = NA_character_,
    espn_id = NA_character_,
    nfl_id = NA_character_
  )
  manual <- tibble::tibble(
    gsis_id = c("EKE080143", "00-0000002"),
    espn_id = NA_character_,
    pfr_id = c("EkejPa00", ""),
    pff_id = NA_character_,
    otc_id = NA_character_,
    nfl_id = NA_character_
  )
  out <- suppressMessages(players_manual_overwrite(players, manual))
  expect_equal(out$pfr_id, c("EkejPa00", NA))
})

test_that("a manual entry of the new gsis_id wins over a placeholder entry", {
  players <- tibble::tibble(
    gsis_id = "00-0040793",
    esb_id = "EKE080143",
    pfr_id = NA_character_
  )
  manual <- tibble::tibble(
    gsis_id = c("EKE080143", "00-0040793"),
    pfr_id = c("Placeholder00", "Real00")
  )
  out <- suppressMessages(players_manual_overwrite(
    players,
    manual,
    ids_to_replace = "pfr_id"
  ))
  expect_equal(out$pfr_id, "Real00")
})

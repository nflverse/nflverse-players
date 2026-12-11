test_that("players_check() passes clean data", {
  check <- players_check(new_players(), old = new_players())
  expect_equal(unique(check$status), "pass")
  expect_s3_class(check, "players_check")
})

test_that("new duplicated IDs are errors", {
  check <- players_check(new_players(espn_id = c("1", "1", NA)))
  expect_equal(check_status(check, "duplicated_ids", "espn_id"), "error")
  expect_equal(check$n[check$id_type %in% "espn_id"][1], 1L)
})

test_that("an esb_id that is the gsis_id of a player without esb_id is a duplicate", {
  players <- new_players(
    gsis_id = c("00-0000001", "AAA000001", "00-0000003"),
    esb_id = c("AAA000001", NA, "CCC000003")
  )
  check <- players_check(players)
  expect_equal(check_status(check, "duplicated_ids", "key"), "error")
})

test_that("duplicated IDs that were released before are warnings", {
  players <- new_players(espn_id = c("1", "1", NA))
  check <- players_check(players, old = players)
  expect_equal(check_status(check, "duplicated_ids", "espn_id"), "warning")
})

test_that("invalid IDs are errors unless they were released before", {
  released <- new_players(esb_id = c("AAA000001", "", "CCC000003"))
  new <- new_players(
    esb_id = c("AAA000001", "", "CCC000003"),
    espn_id = c("1", "RoexJi00", NA)
  )

  check <- players_check(new, old = released)

  expect_equal(check_status(check, "invalid_ids", "esb_id"), "warning")
  expect_equal(check_status(check, "invalid_ids", "espn_id"), "error")
})

test_that("rows without gsis_id are errors", {
  check <- players_check(new_players(gsis_id = c("00-0000001", NA, "")))
  expect_equal(check_status(check, "missing_gsis_id"), "error")
  expect_equal(check$n[check$check == "missing_gsis_id"], 2L)
})

test_that("dropping too many players is an error", {
  released <- new_players()
  check <- players_check(released[1, ], old = released)
  expect_equal(check_status(check, "dropped_players"), "error")

  check <- players_check(
    released[1:2, ],
    old = released,
    max_change_share = 0.5
  )
  expect_equal(check_status(check, "dropped_players"), "warning")
})

test_that("a placeholder gsis_id that got a real gsis_id isn't dropped", {
  released <- new_players(gsis_id = c("00-0000001", "00-0000002", "CCC000003"))
  check <- players_check(new_players(), old = released)
  expect_equal(check_status(check, "dropped_players"), "pass")
})

test_that("a player without esb_id who gets one isn't dropped", {
  released <- new_players(esb_id = c("AAA000001", "BBB000002", NA))
  check <- players_check(new_players(), old = released)
  expect_equal(check_status(check, "dropped_players"), "pass")
})

test_that("a changed gsis_id of the same esb_id is a warning", {
  released <- new_players(gsis_id = c("00-0000001", "00-0000002", "CCC000003"))
  new <- new_players(gsis_id = c("00-0000009", "00-0000002", "00-0000003"))
  check <- players_check(new, old = released)
  expect_equal(check_status(check, "gsis_id_changes"), "warning")
  expect_equal(
    check$rows[[which(check$check == "gsis_id_changes")]]$gsis_id,
    "00-0000009"
  )
  expect_equal(check_status(check, "dropped_players"), "pass")
})

test_that("changing too many IDs is an error, adding IDs is not", {
  released <- new_players()
  added <- new_players(pfr_id = c("DoexJo00", "RoexJi00", "CoexJa00"))
  changed <- new_players(pfr_id = c("DoexJo00", "Other00", NA))

  expect_equal(
    check_status(players_check(added, old = released), "id_changes", "pfr_id"),
    "pass"
  )
  expect_equal(
    check_status(
      players_check(changed, old = released),
      "id_changes",
      "pfr_id"
    ),
    "error"
  )
})

test_that("manual entries must be applied", {
  manual <- new_manual(gsis_id = "00-0000003", pfr_id = "CoexJa00")
  applied <- players_manual_overwrite(new_players(), manual) |>
    suppressMessages()

  expect_equal(
    check_status(
      players_check(applied, manual_ids = manual),
      "manual_not_applied"
    ),
    "pass"
  )
  expect_equal(
    check_status(
      players_check(new_players(), manual_ids = manual),
      "manual_not_applied"
    ),
    "error"
  )
})

test_that("manual removals must be applied", {
  manual <- new_manual(gsis_id = "00-0000001", pfr_id = "")
  applied <- players_manual_overwrite(new_players(), manual) |>
    suppressMessages()
  check <- players_check(applied, manual_ids = manual)
  expect_equal(check_status(check, "manual_not_applied"), "pass")
})

test_that("manual entries with unknown keys are warnings", {
  manual <- new_manual(gsis_id = "00-0099999", pfr_id = "CoexJa00")
  check <- players_check(new_players(), manual_ids = manual)
  expect_equal(check_status(check, "manual_unknown_keys"), "warning")
})

test_that("manual entries must not assign an ID twice", {
  manual <- new_manual(
    gsis_id = c("00-0000001", "00-0000003"),
    pfr_id = c("CoexJa00", "CoexJa00")
  )
  check <- players_check(new_players(), manual_ids = manual)
  expect_equal(check_status(check, "manual_duplicated_ids"), "error")
})

test_that("a gsis_id listed twice in the manual file is an error", {
  manual <- new_manual(
    gsis_id = c("00-0000001", "00-0000001"),
    pfr_id = c("CoexJa00", "DoexJo00")
  )
  check <- players_check(new_players(), manual_ids = manual)
  expect_equal(check_status(check, "manual_duplicated_keys"), "error")

  # entries for the placeholder and the new gsis_id of the same player
  manual$gsis_id[1] <- "AAA000001"
  check <- players_check(new_players(), manual_ids = manual)
  expect_equal(check_status(check, "manual_duplicated_keys"), "warning")
})

test_that("invalid manual IDs are errors unless the base file had them", {
  manual <- new_manual(gsis_id = "00-0000003", espn_id = "https://espn.com/1")

  check <- players_check(new_players(), manual_ids = manual)
  expect_equal(check_status(check, "manual_invalid_ids"), "error")

  check <- players_check(
    new_players(),
    manual_ids = manual,
    old_manual_ids = manual
  )
  expect_equal(check_status(check, "manual_invalid_ids"), "warning")
})

test_that("players_check_abort() lists failed checks", {
  check <- players_check(new_players(espn_id = c("1", "1", "x")))
  expect_snapshot(error = TRUE, players_check_abort(check))
  expect_no_error(players_check_abort(players_check(new_players())))
})

test_that("players_check_markdown() writes one table row per check", {
  check <- players_check(new_players())
  md <- players_check_markdown(check)
  expect_length(md, nrow(check) + 2)
  expect_match(md[3], "duplicated_ids")

  # the gsis_id format contains a "|" that must not end the cell
  check <- players_check(
    new_players(gsis_id = c("bad", "00-0000002", "00-0000003"))
  )
  md <- players_check_markdown(
    check[check$check == "invalid_ids" & check$id_type == "gsis_id", ]
  )
  expect_equal(lengths(gregexpr("(?<!\\\\)\\|", md[3], perl = TRUE)), 6L)
})

test_that("the manual overwrite file is valid", {
  # Offline structure check of the shipped file. Checks against released data
  # run in the "Check Players Data" workflow and before every release.
  manual <- players_manual_ids_fetch()
  players <- tibble::tibble(gsis_id = manual$gsis_id, esb_id = NA_character_)
  for (id in overwrite_ids()) {
    players[[id]] <- NA_character_
  }
  players <- players_manual_overwrite(players, manual) |> suppressMessages()

  check <- players_check(players, manual_ids = manual)

  failed <- check[check$status != "pass", c("check", "id_type", "message")]
  expect_equal(nrow(failed), 0, info = paste(failed$message, collapse = "; "))
})

test_that("players_check() compares data without common ID variables", {
  basis <- new_players()[c("gsis_id", "display_name", "esb_id")]
  check <- players_check(basis, old = basis)
  expect_false("id_changes" %in% check$check)
})

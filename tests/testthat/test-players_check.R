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

test_that("ID patches must be applied", {
  patches <- new_patches(
    esb_id = c("CCC000003", "AAA000001"),
    to = c("CoexJa00", NA)
  )
  applied <- .apply_patches(new_players(), patches)

  expect_equal(applied$pfr_id, c(NA, "RoexJi00", "CoexJa00"))
  expect_equal(
    check_status(
      players_check(applied, patches = patches),
      "patch_not_applied"
    ),
    "pass"
  )
  expect_equal(
    check_status(
      players_check(new_players(), patches = patches),
      "patch_not_applied"
    ),
    "error"
  )
})

test_that("patches of other values must be applied", {
  patches <- new_patches(
    esb_id = "AAA000001",
    column = "display_name",
    from = "A",
    to = "Aa"
  )
  applied <- .apply_patches(new_players(), patches)

  expect_equal(applied$display_name, c("Aa", "B", "C"))
  check <- players_check(applied, patches = patches)
  expect_equal(check_status(check, "patch_not_applied"), "pass")
  check <- players_check(new_players(), patches = patches)
  expect_equal(check_status(check, "patch_not_applied"), "error")
})

test_that("obsolete and not fitting patches are warnings", {
  patches <- new_patches(
    esb_id = c("AAA000001", "BBB000002", "CCC000003", "DDD000004", "CCC000003"),
    column = c("pfr_id", "display_name", "display_name", "pfr_id", "pfr_id"),
    from = c(NA, "x", "C", NA, NA),
    to = c("DoexJo00", "y", "Cc", "CoexJa00", NA)
  )
  applied <- .apply_patches(new_players(), patches)

  expect_equal(
    attr(applied, "players_patch_results")$status,
    # a removed ID is never obsolete
    c("obsolete", "not_fitting", "applied", "unknown_key", "applied")
  )
  expect_equal(applied$display_name, c("A", "B", "Cc"))
  check <- players_check(applied, patches = patches)
  expect_equal(check_status(check, "patch_obsolete"), "warning")
  expect_equal(check_status(check, "patch_not_fitting"), "warning")
  expect_equal(check_status(check, "patch_unknown_keys"), "warning")
  expect_equal(check_status(check, "patch_not_applied"), "pass")
})

test_that("patches must not assign an ID twice", {
  patches <- new_patches(
    esb_id = c("AAA000001", "CCC000003"),
    to = c("CoexJa00", "CoexJa00")
  )
  check <- players_check(new_players(), patches = patches)
  expect_equal(check_status(check, "patch_duplicated_ids"), "error")
})

test_that("two patches of a player and column are an error", {
  # the gsis_id key is translated to the esb_id of the player
  patches <- new_patches(
    esb_id = c("AAA000001", NA),
    gsis_id = c(NA, "00-0000001"),
    to = c("CoexJa00", "DoexJo00")
  )
  check <- players_check(new_players(), patches = patches)
  expect_equal(check_status(check, "patch_duplicated"), "error")
})

test_that("invalid IDs are errors unless the base patches had them", {
  patches <- new_patches(
    esb_id = "CCC000003",
    column = "espn_id",
    to = "https://espn.com/1"
  )

  check <- players_check(new_players(), patches = patches)
  expect_equal(check_status(check, "patch_invalid_ids"), "error")

  check <- players_check(
    new_players(),
    patches = patches,
    old_patches = patches
  )
  expect_equal(check_status(check, "patch_invalid_ids"), "warning")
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

test_that("the patch files are valid", {
  # Offline check of the shipped files. Checks against released data run in
  # the "Check Players Data" workflow and before every release.
  patches <- players_patches()
  players <- tibble::tibble(
    gsis_id = dplyr::coalesce(patches$gsis_id, patches$esb_id),
    esb_id = patches$esb_id
  ) |>
    dplyr::distinct()
  for (col in c(overwrite_ids(), names(.patch_value_columns()))) {
    players[[col]] <- NA_character_
  }
  players <- .apply_patches(players, patches)

  check <- players_check(players, patches = patches)

  failed <- check[check$status == "error", c("check", "message")]
  expect_equal(nrow(failed), 0, info = paste(failed$message, collapse = "; "))
})

test_that("players_check() compares data without common ID variables", {
  basis <- new_players()[c("gsis_id", "display_name", "esb_id")]
  check <- players_check(basis, old = basis)
  expect_false("id_changes" %in% check$check)
})

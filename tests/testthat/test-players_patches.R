test_that("players_patches() reads the patch file and the crosswalk", {
  file <- withr::local_tempfile(
    lines = c(
      "# comment",
      "",
      "gsis_id: 00-0000001",
      "column: birth_date",
      "from: NA",
      "to: 1990-01-01",
      "reason: missing in the roster, see",
      "  the team bio",
      "",
      "esb_id: AAA000001",
      "column: pfr_id",
      "to: NA",
      "reason: wrong match"
    )
  )
  crosswalk <- withr::local_tempfile(
    lines = c("esb_id,gsis_id,column,to", "BBB000002,,nfl_id,123")
  )

  patches <- players_patches(file, crosswalk)

  expect_equal(patches$esb_id, c(NA, "AAA000001", "BBB000002"))
  expect_equal(patches$from, c(NA_character_, NA, NA))
  expect_equal(patches$to, c("1990-01-01", NA, "123"))
  expect_equal(patches$reason[1], "missing in the roster, see\nthe team bio")
  expect_equal(patches$source, c("patch", "patch", "crosswalk"))
})

test_that("players_patches() rejects malformed patch files", {
  patch_file <- function(...) {
    withr::local_tempfile(lines = c(...), .local_envir = parent.frame())
  }
  read <- function(file) players_patches(file, crosswalk = NULL)
  id_patch <- c("esb_id: AAA000001", "column: pfr_id", "to: DoexJo00")

  expect_snapshot(error = TRUE, {
    read(patch_file(id_patch, "reason: a", "", id_patch, "reason: b", "to: x"))
    read(patch_file(id_patch, "reason: a", "source: b"))
    read(patch_file(id_patch))
    read(patch_file(id_patch[-3], "to:", "reason: a"))
    read(patch_file(id_patch, "gsis_id: 00-0000001", "reason: a"))
    read(patch_file("esb_id: AAA00001", id_patch[-1], "reason: a"))
    read(patch_file(id_patch[1], "column: smart_id", "to: x", "reason: a"))
    read(patch_file(id_patch, "from: NA", "reason: a"))
    read(patch_file(id_patch[1], "column: weight", "to: 200", "reason: a"))
    read(patch_file(
      id_patch[1],
      "column: birth_date",
      "from: NA",
      "to: 01/01/1990",
      "reason: a"
    ))
    read(patch_file(
      "esb_id: BBB000002",
      id_patch[-1],
      "reason: a",
      "",
      id_patch,
      "reason: b"
    ))
    players_patches(
      patch_file(id_patch, "reason: a"),
      patch_file("esb_id,gsis_id,column,to", "AAA000001,,birth_date,x")
    )
  })
})

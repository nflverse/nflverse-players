test_that("reconcile keeps previous matches that the fresh run can't reproduce", {
  out <- .reconcile_ids(
    fresh = new_fresh("A", "1", "name"),
    previous = new_previous(c("A", "B"), c("1", "2"))
  )
  expect_equal(out$mapping$gsis_id, c("A", "B"))
  expect_equal(out$mapping$id, c("1", "2"))
  expect_equal(out$mapping$origin, c("both", "previous"))
})

test_that("reconcile replaces previous matches that fail the checks", {
  out <- .reconcile_ids(
    fresh = new_fresh("ROOKIE", "1", "full_name_dob"),
    previous = new_previous(
      "VETERAN",
      "1",
      drop_reason = "implausible_dob_or_era"
    )
  )
  expect_equal(out$mapping$gsis_id, "ROOKIE")
  report <- out$report[order(out$report$gsis_id), ]
  expect_equal(report$status, c("added", "removed"))
  expect_equal(report$reason, c(NA, "implausible_dob_or_era"))
})

test_that("a strong fresh match beats a legacy previous match", {
  out <- .reconcile_ids(
    fresh = new_fresh("ROOKIE", "1", "full_name_dob"),
    previous = new_previous("VETERAN", "1")
  )
  expect_equal(out$mapping$gsis_id, "ROOKIE")
  removed <- out$report[out$report$gsis_id == "VETERAN", ]
  expect_equal(removed$reason, "conflict_with_stronger_match")
})

test_that("a weak fresh match doesn't take an ID from a previous match", {
  out <- .reconcile_ids(
    fresh = new_fresh("B", "1", "full_name"),
    previous = new_previous("A", "1")
  )
  expect_equal(out$mapping$gsis_id, "A")
})

test_that("an equally strong fresh match doesn't replace a player's previous ID", {
  out <- .reconcile_ids(
    fresh = new_fresh("A", "2", "name"),
    previous = new_previous("A", "1", method = "name")
  )
  expect_equal(out$mapping$id, "1")
})

test_that("reconcile drops ambiguous candidates of the same level", {
  out <- .reconcile_ids(
    fresh = new_fresh(c("A", "B"), c("1", "1"), "full_name"),
    previous = new_previous(character(), character())
  )
  expect_equal(nrow(out$mapping), 0)

  # A-1 conflicts with B-1 although A itself has only one candidate
  out <- .reconcile_ids(
    fresh = new_fresh(character(), character(), character()),
    previous = new_previous(c("A", "B", "B"), c("1", "1", "2"))
  )
  expect_equal(nrow(out$mapping), 0)
  expect_all_equal(out$report$reason, "ambiguous")
})

test_that("reconcile results are one-to-one", {
  out <- .reconcile_ids(
    fresh = new_fresh(
      c("A", "B", "C"),
      c("1", "2", "3"),
      c("full_name_dob", "full_name", "name")
    ),
    previous = new_previous(c("A", "B", "D"), c("9", "1", "3"))
  )
  expect_equal(anyDuplicated(out$mapping$gsis_id), 0)
  expect_equal(anyDuplicated(out$mapping$id), 0)
})

test_that("rebuild mode ignores previous matches but reports them", {
  out <- .reconcile_ids(
    fresh = new_fresh("A", "1", "name"),
    previous = new_previous(c("A", "B"), c("1", "2")),
    keep_previous = FALSE
  )
  expect_equal(out$mapping$gsis_id, "A")
  removed <- out$report[out$report$gsis_id == "B", ]
  expect_equal(removed$reason, "rebuild")
})

test_that("the fresh method replaces a legacy method when both agree", {
  out <- .reconcile_ids(
    fresh = new_fresh("A", "1", "name"),
    previous = new_previous("A", "1")
  )
  expect_equal(out$mapping$method, "name")
  expect_equal(out$report$status, "kept")
})

test_that(".translate_placeholder_gsis() moves placeholders to new gsis IDs", {
  basis <- new_basis(gsis_id = "00-0040793", esb_id = "EKE080143")
  out <- .translate_placeholder_gsis(c("EKE080143", "00-0040793", "XYZ"), basis)
  expect_equal(out, c("00-0040793", "00-0040793", "XYZ"))
})

test_that(".check_source_coverage() refuses incomplete sources", {
  expect_no_error(.check_source_coverage(c("1", "2"), c("1", "2"), "PFR"))
  expect_snapshot(error = TRUE, .check_source_coverage(c("1", "2"), "1", "PFR"))
})

test_that("reconcile never gives a manually reserved ID to another player", {
  reserved <- tibble::tibble(gsis_id = "00-0030500", id = "WillNi01")
  out <- .reconcile_ids(
    fresh = new_fresh(
      c("00-0039045", "00-0030500"),
      c("WillNi01", "WillNi01"),
      c("name", "name")
    ),
    previous = new_previous("00-0039045", "WillNi01"),
    reserved = reserved
  )
  expect_equal(out$mapping$gsis_id, "00-0030500")
  dropped <- out$report[out$report$gsis_id == "00-0039045", ]
  expect_equal(dropped$reason, "id_reserved_by_manual_overwrite")
})

test_that(".manual_reserved_ids() ignores removals and translates placeholders", {
  manual <- tibble::tibble(
    gsis_id = c("EKE080143", "00-0000002", "00-0000003"),
    pfr_id = c("EkejPa00", "", NA)
  )
  basis <- new_basis(gsis_id = "00-0040793", esb_id = "EKE080143")
  reserved <- .manual_reserved_ids("pfr_id", basis, manual_ids = manual)
  expect_equal(reserved$gsis_id, "00-0040793")
  expect_equal(reserved$id, "EkejPa00")
  expect_equal(
    nrow(.manual_reserved_ids("otc_id", basis, manual_ids = manual)),
    0
  )
})

test_that(".previous_mapping() translates placeholders and marks legacy matches", {
  local_release_env(list(
    pfr = tibble::tibble(
      gsis_id = c("EKE080143", "00-0000001", "00-0000002"),
      pfr_id = c("EkejPa00", "DoexJo00", "")
    )
  ))
  basis <- new_basis(gsis_id = "00-0040793", esb_id = "EKE080143")

  previous <- .previous_mapping("pfr", "pfr_id", "pfr_match_method", basis)

  expect_equal(
    previous,
    tibble::tibble(
      gsis_id = c("00-0040793", "00-0000001"),
      id = c("EkejPa00", "DoexJo00"),
      method = NA_character_
    )
  )
})

test_that(".previous_mapping() aborts if a required mapping can't be loaded", {
  local_release_env()
  expect_snapshot(
    error = TRUE,
    .previous_mapping("pfr", "pfr_id", "pfr_match_method", new_basis())
  )
})

test_that(".previous_mapping() starts from scratch if the mapping is optional", {
  local_release_env()
  previous <- suppressMessages(.previous_mapping(
    "pfr",
    "pfr_id",
    "pfr_match_method",
    new_basis(),
    required = FALSE
  ))
  expect_equal(nrow(previous), 0)
})

test_that(".check_reconcile_changes() refuses large changes unless allowed", {
  report <- tibble::tibble(
    previous_id = c("1", "2", "3", "4"),
    status = c("kept", "kept", "kept", "removed")
  )
  expect_snapshot(
    error = TRUE,
    .check_reconcile_changes(report, "PFR", max_change_share = 0.05)
  )
  expect_no_error(.check_reconcile_changes(
    report,
    "PFR",
    max_change_share = 0.25
  ))
})

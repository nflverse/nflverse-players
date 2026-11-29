test_that("players_diff() classifies changes", {
  old <- tibble::tibble(
    gsis_id = c("A", "B", "C", "D"),
    display_name = c("a", "b", "c", "d"),
    pfr_id = c("1", "2", NA, "4"),
    espn_id = c(10, 20, 30, 40)
  )
  new <- tibble::tibble(
    gsis_id = c("A", "B", "C", "E"),
    display_name = c("a", "b", "c", "e"),
    pfr_id = c("1", "22", "3", "5"),
    espn_id = c("10", NA, "30", NA)
  )
  diff <- players_diff(old, new)

  expect_equal(
    diff[c("gsis_id", "id_type", "old", "new", "change")],
    tibble::tribble(
      ~gsis_id , ~id_type  , ~old , ~new , ~change          ,
      "D"      , "espn_id" , "40" , NA   , "dropped_player" ,
      "B"      , "espn_id" , "20" , NA   , "removed"        ,
      "C"      , "pfr_id"  , NA   , "3"  , "added"          ,
      "B"      , "pfr_id"  , "2"  , "22" , "changed"        ,
      "D"      , "pfr_id"  , "4"  , NA   , "dropped_player" ,
      "E"      , "pfr_id"  , NA   , "5"  , "new_player"
    )
  )
  expect_equal(diff$display_name, c("d", "b", "c", "b", "d", "e"))
})

test_that("players_diff_summary() counts changes", {
  diff <- tibble::tibble(
    id_type = c("pfr_id", "pfr_id", "espn_id"),
    change = c("added", "added", "removed")
  )
  summary <- players_diff_summary(diff)
  expect_equal(summary$id_type, c("espn_id", "pfr_id"))
  expect_equal(summary$added, c(0L, 2L))
})

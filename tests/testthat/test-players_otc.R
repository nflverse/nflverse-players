test_that(".otc_parse() stores IDs as character and treats blanks and 0 as missing", {
  json <- '[
    {"otc_id": 865, "gsis_id": 28953, "gsis_player_id": "00-0022803",
     "pff_id": 1722, "esbid": "MAN473170"},
    {"otc_id": 2, "gsis_id": 0, "gsis_player_id": "",
     "pff_id": 0, "esbid": ""}
  ]'

  out <- .otc_parse(json)

  expect_equal(out$gsis_id, c("00-0022803", NA))
  expect_equal(out$gsis_it_id, c("28953", NA))
  expect_equal(out$pff_id, c("1722", NA))
  expect_equal(out$otc_id, c("865", "2"))
  expect_equal(out$esbid, c("MAN473170", NA))
})

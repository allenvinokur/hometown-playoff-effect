test_that("ZIP codes map to the right metro, keeping leading zeros", {
  mz <- data.frame(metro = c("Boston", "New York"),
                   zip3_from = c("017", "100"), zip3_to = c("024", "119"))
  zips <- c("02110", "10001-1234", "A1B 2C3", NA, "99501")
  expect_equal(zip3_from_zip(zips), c("021", "100", NA, NA, "995"))
  expect_equal(zip_to_metro(zips, mz), c("Boston", "New York", NA, NA, NA))
})

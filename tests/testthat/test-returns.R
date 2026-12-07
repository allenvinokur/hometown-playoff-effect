test_that("delisting returns are compounded with regular returns", {
  ret   <- c(0.10, NA,   0.05, NA)
  dlret <- c(NA,  -0.30, -0.50, NA)
  out <- combine_delisting(ret, dlret)
  expect_equal(out[1], 0.10)                    # no delisting -> unchanged
  expect_equal(out[2], -0.30)                   # only delisting return
  expect_equal(out[3], 1.05 * 0.50 - 1)         # both -> compounded
  expect_true(is.na(out[4]))
})

test_that("equal- and value-weighted portfolio returns are computed correctly", {
  d <- as.Date("2020-01-02")
  s <- data.frame(permno = 1:2, date = d, metro = "Boston",
                  ret = c(0.02, -0.01), mcap_lag = c(300, 100))
  p <- build_metro_portfolios(s)
  all <- p[p$size_group == "All", ]
  expect_equal(all$ret_ew, 0.005)                          # simple average
  expect_equal(all$ret_vw, (0.02 * 300 - 0.01 * 100) / 400) # weighted by size
  expect_equal(all$n_firms, 2L)
  expect_setequal(p$size_group, c("All", "Small", "Large"))
})

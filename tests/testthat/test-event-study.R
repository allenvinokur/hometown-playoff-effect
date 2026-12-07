test_that("event day 0 is the first trading day AFTER the game", {
  td <- as.Date(c("2024-01-04", "2024-01-05", "2024-01-08", "2024-01-09")) # Thu Fri Mon Tue
  expect_equal(event_day0_index(td, as.Date("2024-01-05")), 3L)  # Fri night game -> Mon
  expect_equal(event_day0_index(td, as.Date("2024-01-07")), 3L)  # Sunday game -> Mon
  expect_true(is.na(event_day0_index(td, as.Date("2024-01-09"))))  # after the data
})

test_that("market model recovers a known alpha and beta (textbook check)", {
  set.seed(1)
  rm <- rnorm(250, 0, 0.01)
  rp <- 0.0005 + 1.3 * rm                       # no noise -> exact answer
  fit <- estimate_market_model(rp, rm)
  expect_equal(fit[["alpha"]], 0.0005, tolerance = 1e-10)
  expect_equal(fit[["beta"]], 1.3, tolerance = 1e-10)
  # matches R's built-in lm()
  expect_equal(unname(coef(lm(rp ~ rm))), c(fit[["alpha"]], fit[["beta"]]))
})

test_that("a planted abnormal return of -1% on day 0 is found", {
  set.seed(2)
  dates <- seq(as.Date("2020-01-01"), by = "day", length.out = 400)
  rm <- rnorm(400, 0, 0.01)
  rp <- 0.8 * rm
  game <- dates[350]
  rp[351] <- rp[351] - 0.01                     # day 0 = day after the game
  ar <- event_abnormal_returns(dates, rp, rm, game, days = -2:2)
  expect_equal(ar$ar_mm[ar$day == 0], -0.01, tolerance = 1e-8)
  expect_equal(ar$ar_mm[ar$day != 0], rep(0, 4), tolerance = 1e-8)
  # Too little history -> NULL instead of a crash
  expect_null(event_abnormal_returns(dates, rp, rm, dates[50], days = -2:2))
})

test_that("CARs add up the window and drop events with missing days", {
  ar <- data.frame(event_id = c("a", "a", "a", "b", "b"),
                   day = c(0, 1, 2, 0, 2), ar_mm = c(0.01, 0.02, 0.03, 0.01, 0.01))
  car <- car_by_event(ar, 0, 1)
  expect_equal(car$event_id, "a")               # "b" is missing day 1
  expect_equal(car$car, 0.03)
})

test_that("summary stats: CI covers the truth, tiny samples don't crash", {
  set.seed(3)
  x <- rnorm(500, 0.002, 0.01)
  s <- summarize_car(x, n_boot = 500)
  expect_equal(s$mean, mean(x))
  expect_lt(s$ci_low, 0.002); expect_gt(s$ci_high, 0.002)
  expect_equal(s$t, unname(t.test(x)$statistic), tolerance = 1e-8)
  s1 <- summarize_car(0.01)
  expect_equal(s1$n, 1); expect_true(is.na(s1$ci_low))
})

test_that("signal call gives the right verdict", {
  base <- list(n = 200, mean = -0.004, ci_low = -0.006, ci_high = -0.002)
  expect_equal(signal_call(base, cost_bps = 10)$label, "Signal")
  expect_equal(signal_call(base, cost_bps = 100)$label, "Real but too small to trade")
  expect_equal(signal_call(modifyList(base, list(ci_high = 0.001)))$label,
               "No reliable signal")
  expect_equal(signal_call(modifyList(base, list(n = 5)))$label, "Not enough games")
})

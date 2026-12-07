# R/event_study.R
# -----------------------------------------------------------------------------
# The core method of the app: an EVENT STUDY.
#
# Question: after a city's team wins (or loses) a playoff game, do stocks of
# companies headquartered in that city do better or worse than "normal"?
#
# Steps:
#   1. Event day 0 = the first trading day AFTER the game (most games end
#      after the market closes, or on weekends).
#   2. "Normal" return = what the market model predicts:
#        R_city,t = alpha + beta * R_market,t + error
#      estimated on days -250 to -30 before the event (about one year of data
#      that ends well before the playoffs, so the game can't affect the fit).
#   3. Abnormal return (AR) = actual return - normal return.
#   4. Cumulative abnormal return (CAR) = sum of ARs over the window the user
#      picks (e.g. day 0 to day +1).
#   5. Average CARs across many games and test if the average is different
#      from zero (t-test + bootstrap confidence interval).
#
# We also keep the simpler "market-adjusted" model (AR = R_city - R_market,
# i.e. alpha = 0, beta = 1) as a robustness check the user can switch to.
# -----------------------------------------------------------------------------

#' Find event day 0: first trading day strictly after the game date
#' @param trading_dates sorted Date vector of trading days
#' @param game_date a single Date
#' @return integer index into trading_dates (NA if the game is after the data)
event_day0_index <- function(trading_dates, game_date) {
  i <- findInterval(as.numeric(game_date), as.numeric(trading_dates)) + 1L
  if (i > length(trading_dates)) NA_integer_ else i
}

#' Estimate the market model with ordinary least squares
#' @param rp portfolio returns, @param rm market returns (same length)
#' @return named vector: alpha, beta, sigma (residual std. dev.), n
estimate_market_model <- function(rp, rm) {
  ok <- !is.na(rp) & !is.na(rm)
  rp <- rp[ok]; rm <- rm[ok]
  n <- length(rp)
  if (n < 3 || stats::var(rm) == 0) {
    return(c(alpha = NA_real_, beta = NA_real_, sigma = NA_real_, n = n))
  }
  beta  <- stats::cov(rp, rm) / stats::var(rm)   # slope = cov / var
  alpha <- mean(rp) - beta * mean(rm)             # intercept
  resid <- rp - alpha - beta * rm
  c(alpha = alpha, beta = beta, sigma = sqrt(sum(resid^2) / (n - 2)), n = n)
}

#' Daily abnormal returns around ONE event
#'
#' @param dates sorted trading dates for this portfolio
#' @param rp portfolio returns on those dates
#' @param rm market returns on those dates
#' @param game_date Date of the game
#' @param est_window c(start, end) estimation window in trading days
#' @param days event days to return (e.g. -5:10)
#' @param min_est minimum number of estimation days required
#' @return data.frame(day, ar_mm, ar_ma) or NULL if not enough data
event_abnormal_returns <- function(dates, rp, rm, game_date,
                                   est_window = c(-250, -30), days = -5:10,
                                   min_est = 100) {
  d0 <- event_day0_index(dates, game_date)
  if (is.na(d0)) return(NULL)
  ev_idx <- d0 + days
  if (min(ev_idx) < 1 || max(ev_idx) > length(dates)) return(NULL)

  est_idx <- (d0 + est_window[1]):(d0 + est_window[2])
  est_idx <- est_idx[est_idx >= 1]
  fit <- estimate_market_model(rp[est_idx], rm[est_idx])
  if (is.na(fit["beta"]) || fit["n"] < min_est) return(NULL)

  data.frame(
    day   = days,
    ar_mm = rp[ev_idx] - (fit[["alpha"]] + fit[["beta"]] * rm[ev_idx]),  # market model
    ar_ma = rp[ev_idx] - rm[ev_idx]                                       # market-adjusted
  )
}

#' Sum daily ARs into one CAR per event
#'
#' @param ar data.frame with columns event_id, day and the AR column
#' @param from,to window in event days (inclusive), e.g. 0 and 1
#' @param ar_col which AR column to use ("ar_mm" or "ar_ma")
#' @return data.frame(event_id, car). Events missing any day in the window
#'   are dropped so every CAR covers the same number of days.
car_by_event <- function(ar, from, to, ar_col = "ar_mm") {
  stopifnot(from <= to)
  w <- ar[ar$day >= from & ar$day <= to & !is.na(ar[[ar_col]]), ]
  if (nrow(w) == 0) return(data.frame(event_id = character(0), car = numeric(0)))
  car <- tapply(w[[ar_col]], w$event_id, sum)
  n   <- tapply(w[[ar_col]], w$event_id, length)
  keep <- n == (to - from + 1)
  data.frame(event_id = names(car)[keep], car = as.numeric(car[keep]),
             stringsAsFactors = FALSE)
}

#' Average CAR with a t-test and a cluster bootstrap confidence interval
#'
#' Why a cluster bootstrap? Several cities can have games on the same night,
#' and those events share the same market day, so they are not independent.
#' We resample whole calendar dates (clusters) instead of single events.
#'
#' @param car numeric vector of CARs
#' @param cluster vector (same length) saying which date each event belongs to
#' @param n_boot number of bootstrap draws
#' @param conf confidence level, e.g. 0.95
#' @param seed random seed so results are reproducible
#' @return list: n, mean, se, t, p, ci_low, ci_high (bootstrap percentile CI)
summarize_car <- function(car, cluster = seq_along(car), n_boot = 1000,
                          conf = 0.95, seed = 2121) {
  ok <- !is.na(car)
  car <- car[ok]; cluster <- cluster[ok]
  n <- length(car)
  if (n < 2) {
    return(list(n = n, mean = if (n == 1) car else NA_real_, se = NA_real_,
                t = NA_real_, p = NA_real_, ci_low = NA_real_, ci_high = NA_real_))
  }
  m  <- mean(car)
  se <- stats::sd(car) / sqrt(n)
  t  <- m / se
  p  <- 2 * stats::pt(-abs(t), df = n - 1)

  # Cluster bootstrap: total CAR and count per cluster, then resample clusters.
  sums <- tapply(car, cluster, sum)
  cnts <- tapply(car, cluster, length)
  k <- length(sums)
  set.seed(seed)
  idx <- matrix(sample.int(k, k * n_boot, replace = TRUE), nrow = n_boot)
  boot_means <- rowSums(matrix(sums[idx], nrow = n_boot)) /
                rowSums(matrix(cnts[idx], nrow = n_boot))
  alpha <- (1 - conf) / 2
  ci <- stats::quantile(boot_means, c(alpha, 1 - alpha), names = FALSE)

  list(n = n, mean = m, se = se, t = t, p = p, ci_low = ci[1], ci_high = ci[2])
}

#' Turn the statistics into a plain-English call the user can act on
#'
#' @param s output of summarize_car()
#' @param cost_bps round-trip trading cost in basis points (1 bp = 0.01%)
#' @param min_n fewest events we are willing to draw a conclusion from
#' @return list(label, detail, level) where level is used for the box color
signal_call <- function(s, cost_bps = 10, min_n = 30) {
  if (is.na(s$n) || s$n < min_n) {
    return(list(label = "Not enough games",
                detail = sprintf("Only %d games match your filters. Widen the filters to get at least %d.",
                                 s$n, min_n),
                level = "neutral"))
  }
  cost <- cost_bps / 10000
  if (s$ci_low > 0 || s$ci_high < 0) {
    dir <- if (s$mean > 0) "higher" else "lower"
    if (abs(s$mean) > cost) {
      list(label = "Signal",
           detail = sprintf("Hometown stocks ran %s than normal, and the 95%% range does not include zero. The average move (%.2f%%) is bigger than your trading cost (%.2f%%).",
                            dir, 100 * s$mean, 100 * cost),
           level = "signal")
    } else {
      list(label = "Real but too small to trade",
           detail = sprintf("The move is statistically different from zero, but the average (%.2f%%) is smaller than your trading cost (%.2f%%).",
                            100 * s$mean, 100 * cost),
           level = "weak")
    }
  } else {
    list(label = "No reliable signal",
         detail = "The 95% range includes zero, so we can't tell this apart from normal day-to-day noise.",
         level = "neutral")
  }
}

#' Compare two groups of CARs (e.g. wins vs losses) with a Welch t-test
#' @return list(diff, t, p)
compare_car <- function(car_a, car_b) {
  car_a <- car_a[!is.na(car_a)]; car_b <- car_b[!is.na(car_b)]
  if (length(car_a) < 2 || length(car_b) < 2) {
    return(list(diff = NA_real_, t = NA_real_, p = NA_real_))
  }
  tt <- stats::t.test(car_a, car_b)   # Welch: does not assume equal variances
  list(diff = mean(car_a) - mean(car_b), t = unname(tt$statistic), p = tt$p.value)
}

#' Average cumulative abnormal return path, day by day (for the main chart)
#'
#' @param ar data.frame with event_id, day, AR column, and a grouping column
#' @param from,to event-day window
#' @param ar_col AR column, @param group_col column to split lines by
#' @return data.frame(group, day, caar, lo, hi) with a 95% normal band
caar_path <- function(ar, from, to, ar_col = "ar_mm", group_col = "result") {
  w <- ar[ar$day >= from & ar$day <= to & !is.na(ar[[ar_col]]), ]
  if (nrow(w) == 0) return(NULL)
  w <- w[order(w$event_id, w$day), ]
  # running total of AR within each event = CAR up to that day
  w$cum <- stats::ave(w[[ar_col]], w$event_id, FUN = cumsum)
  out <- do.call(rbind, lapply(split(w, list(w[[group_col]], w$day), drop = TRUE),
                               function(d) {
    n <- nrow(d)
    m <- mean(d$cum)
    se <- if (n > 1) stats::sd(d$cum) / sqrt(n) else NA_real_
    data.frame(group = d[[group_col]][1], day = d$day[1], caar = m,
               lo = m - 1.96 * se, hi = m + 1.96 * se, n = n)
  }))
  out[order(out$group, out$day), ]
}

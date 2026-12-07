# R/returns.R
# -----------------------------------------------------------------------------
# Turn firm-level CRSP daily returns into "hometown portfolios":
# one daily return series per metro area (e.g. "all Boston-HQ stocks").
# Used by data-raw/03_build_event_returns.R. Uses data.table for speed because
# the CRSP daily file has millions of rows.
# -----------------------------------------------------------------------------

#' Add delisting returns to regular returns (fixes survivorship bias)
#'
#' When a stock is delisted (bankrupt, merged, etc.) CRSP stores the last
#' return separately in the delisting file. If we ignored it we would miss the
#' big losses of firms that died, which makes returns look too good.
#' Standard fix: combined = (1 + ret) * (1 + dlret) - 1. If the regular return
#' is missing on that day we just use the delisting return.
#' @param ret regular daily return (can be NA)
#' @param dlret delisting return on the same day (NA if no delisting)
#' @return adjusted return
combine_delisting <- function(ret, dlret) {
  out <- ret
  both <- !is.na(ret) & !is.na(dlret)
  only_dl <- is.na(ret) & !is.na(dlret)
  out[both] <- (1 + ret[both]) * (1 + dlret[both]) - 1
  out[only_dl] <- dlret[only_dl]
  out
}

#' Build daily hometown portfolio returns
#'
#' @param stocks data.table with columns permno, date, metro, ret (already
#'   delisting-adjusted) and mcap_lag (market cap on the PREVIOUS trading day,
#'   in $ thousands). Using yesterday's market cap for weights and size groups
#'   means we never use information from the day we are measuring
#'   (no look-ahead bias).
#' @return data.table: metro, size_group ("All", "Small", "Large"), date,
#'   ret_ew (equal-weighted), ret_vw (value-weighted), n_firms
build_metro_portfolios <- function(stocks) {
  stopifnot(requireNamespace("data.table", quietly = TRUE))
  s <- data.table::as.data.table(stocks)
  s <- s[!is.na(ret) & !is.na(mcap_lag) & mcap_lag > 0]

  # Size groups: each day, a firm is "Small" if its market cap yesterday was
  # below the median of ALL firms in our sample that day, otherwise "Large".
  s[, size_group := data.table::fifelse(mcap_lag < stats::median(mcap_lag),
                                        "Small", "Large"), by = date]

  agg <- function(d) d[, .(ret_ew = mean(ret),
                           ret_vw = sum(ret * mcap_lag) / sum(mcap_lag),
                           n_firms = .N),
                       by = .(metro, size_group, date)]
  all_firms <- data.table::copy(s)[, size_group := "All"]
  out <- data.table::rbindlist(list(agg(all_firms), agg(s)))
  data.table::setorder(out, metro, size_group, date)
  out[]
}

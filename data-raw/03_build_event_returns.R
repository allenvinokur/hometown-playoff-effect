# data-raw/03_build_event_returns.R
# -----------------------------------------------------------------------------
# STEP 3 of the data pipeline: turn the raw WRDS pull + game results into the
# small files the app loads. This is the "heavy" precompute step, so the app
# itself only has to add up numbers and stays fast (< 1 second per click).
#
# Inputs : data/games.rds                 (from step 1)
#          data-raw/wrds_cache/*.rds      (from step 2, NOT shipped)
#          data-raw/team_metro.csv        (team -> metro area, hand-made)
# Outputs: data/events.rds     one row per team-game event (game info + city)
#          data/event_ar.rds   daily abnormal returns, days -5..+10, for each
#                              event x size group x weighting
#          data/metro_info.rds number of hometown firms per metro (for the
#                              Data tab)
# These outputs are AGGREGATES (portfolio-level averages of many firms), not
# firm-level WRDS data, so they are OK to ship with the app.
#
# Run: source("data-raw/03_build_event_returns.R")   (about 2-5 minutes)
# -----------------------------------------------------------------------------

library(data.table)
source("R/returns.R")
source("R/event_study.R")

cache_dir <- "data-raw/wrds_cache"
links  <- readRDS(file.path(cache_dir, "links.rds"))
names_ <- readRDS(file.path(cache_dir, "names.rds"))
dsf    <- readRDS(file.path(cache_dir, "dsf.rds"))
delist <- readRDS(file.path(cache_dir, "delist.rds"))
market <- readRDS(file.path(cache_dir, "market.rds"))
setDT(links); setDT(names_); setDT(dsf); setDT(delist); setDT(market)
dsf[, date := as.Date(date)]; delist[, date := as.Date(date)]
market[, date := as.Date(date)]

# ---- 1. Keep common stocks only (share code 10/11) on NYSE/AMEX/NASDAQ -----
# A non-equi join keeps each daily row only if that day falls inside a
# name-history period where the stock was common stock on a main exchange.
names_[, `:=`(namedt = as.Date(namedt), nameendt = as.Date(nameendt))]
common <- names_[shrcd %in% c(10, 11) & exchcd %in% c(1, 2, 3)]
dsf <- dsf[common, on = .(permno, date >= namedt, date <= nameendt),
           nomatch = 0, .(permno, date = x.date, ret, prc, shrout)]
dsf <- unique(dsf, by = c("permno", "date"))

# ---- 2. Attach the metro area (only while the CCM link is valid) -----------
links[, `:=`(linkdt = as.Date(linkdt), linkenddt = as.Date(linkenddt))]
dsf <- dsf[links, on = .(permno, date >= linkdt, date <= linkenddt),
           nomatch = 0, .(permno, date = x.date, ret, prc, shrout, metro)]
dsf <- unique(dsf, by = c("permno", "date"))

# ---- 3. Add delisting returns (survivorship bias fix) ----------------------
dsf <- delist[dsf, on = .(permno, date)]
dsf[, ret := combine_delisting(ret, dlret)]

# ---- 4. Market cap from YESTERDAY (no look-ahead) ---------------------------
# CRSP shows a negative price when it is a bid/ask midpoint, so use abs().
setorder(dsf, permno, date)
dsf[, mcap := abs(prc) * shrout]                    # in $ thousands
dsf[, mcap_lag := shift(mcap), by = permno]

# ---- 5. Daily hometown portfolios ------------------------------------------
ports <- build_metro_portfolios(dsf[, .(permno, date, metro, ret, mcap_lag)])
ports <- ports[date >= min(market$date)]

metro_info <- ports[size_group == "All",
                    .(avg_firms = round(mean(n_firms)), min_firms = min(n_firms),
                      max_firms = max(n_firms)), by = metro]

# ---- 6. Events ---------------------------------------------------------------
games <- as.data.table(readRDS("data/games.rds"))
team_metro <- fread("data-raw/team_metro.csv")
events <- team_metro[games, on = .(league, team)]
events <- events[!is.na(metro) & metro != "Canada (dropped)"]
# Opponent's full name, for the Game list table
events[team_metro, on = .(league, opponent = team), opponent_name := i.team_name]
events[is.na(opponent_name), opponent_name := opponent]
events[, event_id := paste(league, team, format(game_date, "%Y%m%d"), sep = "_")]
# NFL/MLB double counting guard: a team plays at most one game a day,
# except MLB double-headers; keep the second game (the final result that night).
events <- events[, .SD[.N], by = event_id]
events[, result := fifelse(won, "Win", "Loss")]

# ---- 7. Abnormal returns for every event x size group x weighting ----------
trading_dates <- sort(unique(market$date))
mkt <- market[.(trading_dates), on = "date"]$vwretd
days <- -5:10

ar_list <- list()
for (m in unique(events$metro)) {
  ev_m <- events[metro == m]
  for (g in c("All", "Small", "Large")) {
    p <- ports[metro == m & size_group == g][.(trading_dates), on = "date"]
    for (w in c("ew", "vw")) {
      rp <- if (w == "ew") p$ret_ew else p$ret_vw
      for (i in seq_len(nrow(ev_m))) {
        ar <- event_abnormal_returns(trading_dates, rp, mkt, ev_m$game_date[i],
                                     est_window = c(-250, -30), days = days)
        if (is.null(ar)) next
        d0 <- event_day0_index(trading_dates, ev_m$game_date[i])
        ar$event_id   <- ev_m$event_id[i]
        ar$size_group <- g
        ar$weight     <- w
        ar$n_firms    <- p$n_firms[d0]          # firms in portfolio on day 0
        ar_list[[length(ar_list) + 1]] <- ar
      }
    }
  }
  message("done: ", m)
}
event_ar <- rbindlist(ar_list)
event_ar[, size_group := factor(size_group, c("All", "Small", "Large"))]

# Keep only events that have abnormal returns; add day-0 trading date.
events <- events[event_id %in% event_ar$event_id]
events[, day0 := trading_dates[vapply(game_date, function(d) event_day0_index(trading_dates, d), 1L)]]

# Mixed signals: flag events where ANOTHER team from the same city had the
# opposite result with the same day 0 (e.g. Yankees win, Knicks lose the same
# night). The app lets users drop these because the two effects cancel out.
events[, mixed_signal := uniqueN(result) > 1, by = .(metro, day0)]

# Returns are stored as decimals (0.01 = 1%); the app converts to % for display.
saveRDS(as.data.frame(events), "data/events.rds")
saveRDS(as.data.frame(event_ar), "data/event_ar.rds", compress = "xz")
saveRDS(as.data.frame(metro_info), "data/metro_info.rds")
# The app shows a "DEMO DATA" banner if data/DEMO_DATA exists. Real WRDS
# data -> remove the flag. Fake data from 00_make_demo_wrds_cache.R -> keep it.
if (file.exists(file.path(cache_dir, "DEMO"))) {
  file.create("data/DEMO_DATA")
} else if (file.exists("data/DEMO_DATA")) {
  file.remove("data/DEMO_DATA")
}
cat("Saved", nrow(events), "events and", nrow(event_ar), "abnormal-return rows\n")

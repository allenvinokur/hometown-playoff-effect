# data-raw/00_make_demo_wrds_cache.R
# -----------------------------------------------------------------------------
# FAKE DATA FOR TESTING ONLY.
# Makes a pretend "WRDS pull" (random stock returns) in the same format as
# 02_pull_wrds.R, so the pipeline and the app can be tested on a computer
# without WRDS access. It also creates data/DEMO_DATA, which makes the app show
# a big "DEMO DATA" warning banner.
#
# To check the method works, we plant a known effect: hometown stocks drop
# 0.20% on day 0 after a LOSS, and nothing after a win. The app should find
# about -0.20% for losses and about 0 for wins.
#
# Do NOT submit the app with demo data. Run 02 and 03 with real WRDS data.
# -----------------------------------------------------------------------------

library(data.table)
set.seed(2121)

cache_dir <- "data-raw/wrds_cache"
dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)

dates <- seq(as.Date("1999-01-01"), as.Date("2024-12-31"), by = "day")
dates <- dates[!format(dates, "%u") %in% c("6", "7")]          # weekdays only
market <- data.table(date = dates, vwretd = rnorm(length(dates), 0.0004, 0.011))

metros <- unique(fread("data-raw/metro_zip3.csv")$metro)
firms <- data.table(permno = 10000 + seq_len(15 * length(metros)),
                    metro = rep(metros, each = 15))
firms[, `:=`(gvkey = sprintf("%06d", permno), conm = paste("Demo Co", permno),
             sic = 1000L, beta = runif(.N, 0.6, 1.4),
             size = exp(rnorm(.N, 7, 1.5)))]

links <- firms[, .(gvkey, permno, linkdt = as.Date("1990-01-01"),
                   linkenddt = as.Date("2099-12-31"), metro, conm, sic)]
names_tbl <- firms[, .(permno, namedt = as.Date("1990-01-01"),
                       nameendt = as.Date("2099-12-31"), shrcd = 11L, exchcd = 1L)]

dsf <- firms[, .(date = dates,
                 ret = beta * market$vwretd + rnorm(length(dates), 0, 0.02),
                 prc = size, shrout = 1000), by = .(permno, metro)]

# Plant the known effect on the first trading day after each loss
games <- as.data.table(readRDS("data/games.rds"))
tm <- fread("data-raw/team_metro.csv")
losses <- tm[games[won == FALSE], on = .(league, team)][!is.na(metro)]
day0 <- dates[findInterval(as.numeric(losses$game_date), as.numeric(dates)) + 1]
hit <- unique(data.table(metro = losses$metro, date = day0)[!is.na(date)])
dsf[hit, on = .(metro, date), ret := ret - 0.002]
dsf[, metro := NULL]

delist <- data.table(permno = integer(0), date = as.Date(character(0)), dlret = numeric(0))

saveRDS(links, file.path(cache_dir, "links.rds"))
saveRDS(names_tbl, file.path(cache_dir, "names.rds"))
saveRDS(dsf, file.path(cache_dir, "dsf.rds"))
saveRDS(delist, file.path(cache_dir, "delist.rds"))
saveRDS(market, file.path(cache_dir, "market.rds"))
file.create(file.path(cache_dir, "DEMO"))   # marks this cache as fake
cat("Fake WRDS cache written. Now run data-raw/03_build_event_returns.R\n")

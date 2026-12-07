# data-raw/01_build_games.R
# -----------------------------------------------------------------------------
# STEP 1 of the data pipeline: download playoff game results (free, public data)
# and save one clean file: data/games.rds
#
# This is our NON-WRDS data source. We use four public files, one per league:
#   NFL : nflverse games file (github.com/nflverse/nfldata), 1999-today
#   MLB : Retrosheet postseason game logs, via the Chadwick Bureau copy on GitHub
#         ("The information used here was obtained free of charge from and is
#          copyrighted by Retrosheet. Interested parties may contact Retrosheet
#          at www.retrosheet.org.")
#   NBA : FiveThirtyEight "Complete History of the NBA" file (ends with the
#         2015 Finals)
#   NHL : Hockey-Reference playoff results as saved in github.com/octonion/hockey
#         (ends with the 2017 playoffs)
#
# Known gaps (also written in the About tab and the README):
#   * NBA data stops after the 2015 playoffs and NHL after 2017. The free
#     public copies we could find stop there. A paid feed (e.g. Sportradar)
#     would fill this in production.
#   * Canadian teams are dropped later (their home-city firms are not in CRSP).
#
# Run from the project folder:  source("data-raw/01_build_games.R")
# Takes about 30 seconds. Needs internet but NOT WRDS.
# -----------------------------------------------------------------------------

library(data.table)
source("R/games.R")

first_season <- 2000   # sample starts with the 2000 playoffs
last_season  <- 2024   # CRSP data in our pull ends Dec 2024

raw_dir <- "data-raw/games_raw"
dir.create(raw_dir, showWarnings = FALSE, recursive = TRUE)

# Small helper: download a file once and reuse the saved copy afterwards,
# so re-running the script does not hit the websites again.
get_file <- function(url, dest) {
  if (!file.exists(dest)) download.file(url, dest, mode = "wb", quiet = TRUE)
  dest
}

# ---- NFL ---------------------------------------------------------------------
nfl_raw <- fread(get_file(
  "https://raw.githubusercontent.com/nflverse/nfldata/master/data/games.csv",
  file.path(raw_dir, "nfl_games.csv")))
nfl <- nfl_raw[game_type %in% c("WC", "DIV", "CON", "SB") & !is.na(home_score),
               .(league = "NFL",
                 season = season,                 # NFL season = year it started
                 game_date = as.Date(gameday),
                 home = home_team, away = away_team,
                 home_score, away_score)]
# Note: the Super Bowl is at a neutral site. "home" just means listed first;
# it does not matter for us because both teams' cities get an event.

# ---- MLB (Retrosheet game logs: wild card, division, LCS, World Series) -------
retro_cols <- c("date", "game_num", "dow", "away", "away_lg", "away_gnum",
                "home", "home_lg", "home_gnum", "away_score", "home_score")
mlb_files <- c("GLWC", "GLDV", "GLLC", "GLWS")
mlb <- rbindlist(lapply(mlb_files, function(f) {
  x <- fread(get_file(
    paste0("https://raw.githubusercontent.com/chadwickbureau/retrosheet/master/gamelog/", f, ".TXT"),
    file.path(raw_dir, paste0(f, ".TXT"))),
    header = FALSE, select = 1:11, col.names = retro_cols,
    colClasses = list(character = 1))
  x[, round := f]
}))
mlb <- mlb[, .(league = "MLB",
               game_date = as.Date(date, "%Y%m%d"),
               home, away, home_score, away_score, game_num)]
mlb[, season := as.integer(format(game_date, "%Y"))]
# keep double-header order correct (game_num 1 before 2)
setorder(mlb, game_date, game_num)
mlb[, game_num := NULL]

# ---- NBA (FiveThirtyEight, each game is listed twice; keep one copy) --------
nba_raw <- fread(get_file(
  "https://raw.githubusercontent.com/fivethirtyeight/data/master/nba-elo/nbaallelo.csv",
  file.path(raw_dir, "nbaallelo.csv")))
nba_raw <- nba_raw[is_playoffs == 1 & `_iscopy` == 0]
nba_raw[, game_date := as.Date(date_game, "%m/%d/%Y")]
# game_location is from team_id's point of view: H = home, A = away
nba <- nba_raw[, .(league = "NBA", season = year_id, game_date,
                   home = fifelse(game_location == "H", team_id, opp_id),
                   away = fifelse(game_location == "H", opp_id, team_id),
                   home_score = fifelse(game_location == "H", pts, opp_pts),
                   away_score = fifelse(game_location == "H", opp_pts, pts))]

# ---- NHL (Hockey-Reference results, one file per season) --------------------
nhl_cols <- c("season", "date", "box", "away_name", "away_link", "away_score",
              "home_name", "home_link", "home_score", "ot", "att", "len", "notes")
nhl <- rbindlist(lapply(first_season:2017, function(y) {
  if (y == 2005) return(NULL)   # 2004-05 season was cancelled (lockout)
  f <- file.path(raw_dir, paste0("nhl_playoffs_", y, ".csv"))
  get_file(paste0("https://raw.githubusercontent.com/octonion/hockey/master/href/csv/playoffs_", y, ".csv"), f)
  fread(f, header = FALSE, col.names = nhl_cols, colClasses = "character", fill = TRUE)
}))
# Team code is inside the link, e.g. "/teams/PIT/2016.html" -> "PIT"
team_code <- function(link) sub("^/teams/([A-Z]+)/.*$", "\\1", link)
nhl <- nhl[, .(league = "NHL", season = as.integer(season),
               game_date = as.Date(date),
               home = team_code(home_link), away = team_code(away_link),
               home_score = as.integer(home_score),
               away_score = as.integer(away_score))]

# ---- Combine, flag series deciders, and save -------------------------------
games <- rbindlist(list(nfl, mlb, nba, nhl), use.names = TRUE)
games <- games[season >= first_season & season <= last_season & !is.na(home_score)]
setorder(games, league, game_date)

games <- flag_series(as.data.frame(games))
team_games <- to_team_games(games)
team_games$outcome <- label_outcome(team_games$won, team_games$is_decider)

# Quick sanity checks so we notice if a source changes its format:
stopifnot(nrow(team_games) == 2 * nrow(games))
stopifnot(all(table(games$league[games$is_final_round & games$is_decider],
                    games$season[games$is_final_round & games$is_decider]) <= 1))

dir.create("data", showWarnings = FALSE)
saveRDS(team_games, "data/games.rds")

cat("Saved data/games.rds\n")
print(table(team_games$league, team_games$outcome))
print(aggregate(season ~ league, team_games, range))

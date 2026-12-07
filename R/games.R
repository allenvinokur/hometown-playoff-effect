# R/games.R
# -----------------------------------------------------------------------------
# Helper functions for the playoff game data (our non-WRDS data source).
# Every league's raw file looks different, so the build script in
# data-raw/01_build_games.R turns each one into the same "one row per game"
# layout first, and then the functions below do the shared work:
#   1. flag which games ended a playoff series (clinch / elimination)
#   2. flag the championship round
#   3. turn each game into two rows, one for each team ("team-games")
# These are plain R functions (no Shiny) so we can unit test them.
# -----------------------------------------------------------------------------

#' Flag series-deciding games and the championship round
#'
#' @param games data.frame with one row per game and columns
#'   league, season, game_date (Date), home, away, home_score, away_score.
#'   NFL playoff games are single games, so every NFL game decides its "series".
#' @return the same data.frame plus columns `series_id`, `is_decider`
#'   (TRUE for the last game two teams played against each other that season)
#'   and `is_final_round` (TRUE for games in that season's last series).
flag_series <- function(games) {
  stopifnot(all(c("league", "season", "game_date", "home", "away",
                  "home_score", "away_score") %in% names(games)))

  # A playoff "series" = all games between the same two teams in the same
  # season. We sort the two team codes so BOS-NYK and NYK-BOS are the same pair.
  pair <- ifelse(games$home < games$away,
                 paste(games$home, games$away, sep = "-"),
                 paste(games$away, games$home, sep = "-"))
  games$series_id <- paste(games$league, games$season, pair, sep = "_")

  # The deciding game is the LAST game of the series (latest date). For
  # baseball double-headers on the same day we would get a tie, so we also
  # keep the original row order as a tie-breaker.
  games$row_order <- seq_len(nrow(games))
  last_date <- ave(as.numeric(games$game_date), games$series_id, FUN = max)
  last_row  <- ave(games$row_order * (as.numeric(games$game_date) == last_date),
                   games$series_id, FUN = max)
  games$is_decider <- games$row_order == last_row

  # The championship round = the series whose last game is the last playoff
  # game of that league's season (World Series, Stanley Cup Final, NBA Finals,
  # Super Bowl).
  season_key <- paste(games$league, games$season)
  season_last <- ave(as.numeric(games$game_date), season_key, FUN = max)
  final_series <- unique(games$series_id[games$is_decider &
                                           as.numeric(games$game_date) == season_last])
  games$is_final_round <- games$series_id %in% final_series

  games$row_order <- NULL
  games
}

#' Turn one-row-per-game into one-row-per-team-game
#'
#' Each game creates two "events": one for the winner's home city and one for
#' the loser's home city.
#' @param games output of flag_series()
#' @return data.frame with columns league, season, game_date, team, opponent,
#'   is_home, won, is_decider, is_final_round, series_id
to_team_games <- function(games) {
  home_rows <- data.frame(
    league = games$league, season = games$season, game_date = games$game_date,
    team = games$home, opponent = games$away, is_home = TRUE,
    won = games$home_score > games$away_score,
    is_decider = games$is_decider, is_final_round = games$is_final_round,
    series_id = games$series_id, stringsAsFactors = FALSE)
  away_rows <- home_rows
  away_rows$team     <- games$away
  away_rows$opponent <- games$home
  away_rows$is_home  <- FALSE
  away_rows$won      <- games$away_score > games$home_score
  out <- rbind(home_rows, away_rows)
  # Ties cannot happen in the playoffs, but drop them just in case
  # (a tie is neither a win nor a loss).
  tie <- games$home_score == games$away_score
  out <- out[!rep(tie, 2), ]
  out[order(out$game_date, out$league, out$team), ]
}

#' Label each team-game with an easy-to-read outcome type
#'
#' "Clinched series" = won the deciding game, "Eliminated" = lost it,
#' otherwise just "Win" or "Loss" inside a series that kept going.
label_outcome <- function(won, is_decider) {
  ifelse(is_decider,
         ifelse(won, "Clinched series", "Eliminated"),
         ifelse(won, "Win", "Loss"))
}

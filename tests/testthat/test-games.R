test_that("series-deciding games and the finals are flagged", {
  g <- data.frame(
    league = "NBA", season = 2010,
    game_date = as.Date(c("2010-05-01", "2010-05-03", "2010-05-05",   # BOS-CLE
                          "2010-06-01", "2010-06-04")),               # BOS-LAL finals
    home = c("BOS", "CLE", "BOS", "LAL", "BOS"),
    away = c("CLE", "BOS", "CLE", "BOS", "LAL"),
    home_score = c(100, 90, 95, 99, 80), away_score = c(90, 95, 80, 90, 85))
  f <- flag_series(g)
  expect_equal(f$is_decider, c(FALSE, FALSE, TRUE, FALSE, TRUE))
  expect_equal(f$is_final_round, c(FALSE, FALSE, FALSE, TRUE, TRUE))
  tg <- to_team_games(f)
  expect_equal(nrow(tg), 2 * nrow(g))
  # Every game has exactly one winner and one loser
  expect_true(all(tapply(tg$won, tg$game_date, sum) == 1))
  expect_equal(label_outcome(c(TRUE, FALSE, TRUE), c(TRUE, TRUE, FALSE)),
               c("Clinched series", "Eliminated", "Win"))
})

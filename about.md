## What this app is for

**User:** an active trader or a regional fund analyst who follows local stocks (for example, someone running a "hometown" portfolio of Philadelphia companies).

**Decision:** after a big playoff game, should I buy, sell, or ignore hometown stocks for the next day or two?

**What people do today:** go with a gut feeling ("everyone in Boston is happy, stocks will pop"), or read one-off news stories about a single game. Nobody checks this across hundreds of games.

**What the app gives you:** the average abnormal stock return of companies headquartered in the team's city after wins and after losses, a 95% range around it, and a plain call: *Signal*, *Real but too small to trade*, or *No reliable signal*.

## The idea behind it

Edmans, García and Norli (2007, *Journal of Finance*, "Sports Sentiment and Stock Returns") found that when a country's soccer team is knocked out of a big tournament, that country's stock market does worse the next day. The idea is that losing puts people in a bad mood, and mood leaks into investing. This app tests the same idea one level down: **cities** instead of countries, and **U.S. playoff games** instead of soccer.

## How the numbers are made

1. **Events.** Every NFL, NBA, MLB and NHL playoff game creates two events: one for the winner's city and one for the loser's city.
2. **Day 0** is the first trading day *after* the game (most games end after 4pm or on weekends).
3. **Hometown portfolio.** All U.S. common stocks whose Compustat headquarters ZIP code falls inside the team's metro area. Equal-weighted or value-weighted (weights use the *previous* day's market cap).
4. **Normal return.** Market model fitted on trading days -250 to -30 before the game: return = alpha + beta x market return. The market is the CRSP value-weighted index.
5. **Abnormal return (AR)** = actual return minus normal return. **CAR** = AR added up over the window you pick.
6. **Statistics.** Average CAR across games, a t-test, and a 95% bootstrap range. The bootstrap resamples whole trading days, because several cities can have games on the same night and those events are not independent.

## Data sources

| Source | What we use | Frequency | Dates |
|---|---|---|---|
| CRSP (WRDS) `dsf`, `dsedelist`, `msenames`, `dsi` | daily returns, delisting returns, share codes, market return | daily | 1999-2024 |
| Compustat (WRDS) `comp.company` + CCM link table | headquarters ZIP code, GVKEY-PERMNO link | static | current |
| nflverse games file | NFL playoff results | per game | 2000-2024 |
| Retrosheet postseason game logs | MLB playoff results | per game | 2000-2024 |
| FiveThirtyEight NBA Elo file | NBA playoff results | per game | 2000-2015 |
| Hockey-Reference (via octonion/hockey on GitHub) | NHL playoff results | per game | 2000-2017 |

**Known gaps:** NBA results stop after the 2015 Finals and NHL after 2017, because those are the last years in the free files. Canadian teams are left out because their hometown firms mostly are not in CRSP. The 2005 NHL season did not happen (lockout).

The retrosheet information used here was obtained free of charge from and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at www.retrosheet.org.

## What could go wrong (and what we do about it)

- **Look-ahead bias:** day 0 is always after the game, the model is estimated on data that ends 30 trading days before the game, and size groups/weights use yesterday's market cap.
- **Survivorship bias:** delisting returns are included, so firms that went bankrupt or were bought still count.
- **Headquarters moves:** Compustat only stores a firm's *current* headquarters. A firm that moved cities is counted in its new city for all years. This adds noise, and is the biggest data limitation.
- **Overlapping games:** in a 7-game series, games 2 days apart have overlapping windows. Use "Series-deciding games only" for a cleaner test.
- **Mixed signals:** if one New York team wins and another loses the same night, the two effects cancel. By default those days are dropped.
- **Data mining:** if you try enough filter combinations, something will look "significant" by luck. Treat the default settings as the main result and everything else as a robustness check.
- **Not advice:** this is a class project. Past averages do not guarantee future returns.

## Built with

R, Shiny, bslib, plotly, DT, data.table, testthat. AI help (Claude) was used to write and check code; see the write-up appendix.

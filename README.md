# Hometown Playoff Effect

A Shiny app that answers one question for a trader who follows local stocks:

> **After my city's team wins or loses a playoff game, do hometown stocks move enough to trade on?**

It runs an event study on every NFL, NBA, MLB and NHL playoff game since 2000. For each game it looks at a portfolio of companies headquartered in each team's metro area (CRSP + Compustat from WRDS), measures the abnormal return after the game, and tells you if there is a *Signal*, a move that is *Real but too small to trade*, or *No reliable signal*.

Based on the idea in Edmans, García & Norli (2007), "Sports Sentiment and Stock Returns," *Journal of Finance* 62(4).

---

## Folder layout

```
app.R                  the Shiny app (UI + server only)
about.md               text for the "About & method" tab
R/                     plain R functions (all the math), unit tested
  games.R              series / elimination / finals flags
  metro.R              ZIP code -> metro area
  returns.R            delisting fix + hometown portfolios
  event_study.R        market model, abnormal returns, CAR, stats, signal call
tests/testthat/        unit tests (36 checks)
data-raw/              scripts that build the data, run in order
  00_make_demo_wrds_cache.R   FAKE data for testing without WRDS
  01_build_games.R            playoff results (free sources)
  02_pull_wrds.R              CRSP + Compustat pull (needs your WRDS login)
  03_build_event_returns.R    builds the small files the app loads
  team_metro.csv              team -> metro area (hand-made)
  metro_zip3.csv              metro area -> ZIP code ranges (hand-made)
data/                  what the app loads (aggregates only, safe to ship)
deploy.R               publishes to shinyapps.io
writeup/writeup.Rmd    the technical write-up (knit to Word, save as PDF)
docs/                  interview script, setup guides
```

## How to run it (first time)

1. **Open the project.** Unzip the folder, then open it in RStudio (File > Open Project, or just open `app.R` and set the working directory to this folder with Session > Set Working Directory > To Source File Location).
2. **Install packages with renv** (one time, about 5 minutes):
   ```r
   install.packages("renv")
   renv::restore()   # installs the exact package versions listed in renv.lock
   ```
   If anything is still missing afterwards: `install.packages(c("shiny","bslib","plotly","DT","shinycssloaders","markdown","data.table","DBI","RPostgres","testthat","rsconnect","rmarkdown"))`.
3. **Set your logins.** Copy `.Renviron.example` to a new file called `.Renviron` in the same folder and put in your WRDS username. Restart R (Session > Restart R).
4. **Build the data** (run each line, in order):
   ```r
   source("data-raw/01_build_games.R")         # ~30 sec, free data
   source("data-raw/02_pull_wrds.R")           # ~5-15 min, approve the Duo push
   source("data-raw/03_build_event_returns.R") # ~1-3 min
   ```
5. **Run the tests:** `testthat::test_dir("tests/testthat")` (all should pass).
6. **Run the app:** `shiny::runApp()`.

The `data/` folder in this repo already holds the derived files built from real WRDS data, so step 6 works right away. Steps 3-4 are only needed to rebuild the data from scratch.

## Deploying

See [docs/deploy_and_github.md](docs/deploy_and_github.md) for shinyapps.io and GitHub steps, written for someone who has never used either.

## Data sources

| Source | Fields | Frequency | Dates | Known gaps |
|---|---|---|---|---|
| CRSP `crsp.dsf` | ret, prc, shrout | daily | 1999-2024 | none for our sample |
| CRSP `crsp.dsedelist` | dlret | event | 1999-2024 | some missing dlret (left as NA) |
| CRSP `crsp.msenames` | shrcd, exchcd | name history | all | none |
| CRSP `crsp.dsi` | vwretd (market) | daily | 1999-2024 | none |
| Compustat `comp.company` | addzip (HQ ZIP) | static | current only | HQ is *today's*, not historical |
| CCM `crsp.ccmxpf_lnkhist` | gvkey-permno link | link periods | all | firms with no link are dropped |
| nflverse `games.csv` | NFL playoff scores | per game | 2000-2024 seasons | none |
| Retrosheet postseason logs | MLB playoff scores | per game | 2000-2024 | none |
| FiveThirtyEight `nbaallelo.csv` | NBA playoff scores | per game | 2000-2015 | **stops after 2015** |
| Hockey-Reference via octonion/hockey | NHL playoff scores | per game | 2000-2017 | **stops after 2017**, no 2005 (lockout) |

Canadian teams are dropped because their hometown firms are mostly not in CRSP.

Retrosheet notice: The information used here was obtained free of charge from and is copyrighted by Retrosheet. Interested parties may contact Retrosheet at www.retrosheet.org.

## What gets shipped and what doesn't

WRDS data can't be redistributed. The raw pull lives in `data-raw/wrds_cache/`, which is in `.gitignore` and is never uploaded to GitHub or shinyapps.io. The app only ships `data/*.rds`, which are portfolio-level averages (one number per city per day), not firm-level WRDS data.

## Team roles

Solo project. Allen did everything: the idea, user interviews, WRDS data pull, analysis, app, deployment and write-up. AI assistance is described in the write-up appendix.

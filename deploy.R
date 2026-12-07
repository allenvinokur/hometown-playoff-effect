# deploy.R
# -----------------------------------------------------------------------------
# Publish the app to shinyapps.io. Run AFTER the data-raw scripts with real
# WRDS data (the app must not show the DEMO DATA banner).
# Your shinyapps.io token is read from .Renviron (see .Renviron.example), so
# no secret is ever typed into code.
# -----------------------------------------------------------------------------
library(rsconnect)

stopifnot("Still on demo data! Run data-raw/02 and 03 with WRDS first." =
            !file.exists("data/DEMO_DATA"))
# Run the unit tests first; this stops with an error if any test fails.
testthat::test_dir("tests/testthat", stop_on_failure = TRUE)

setAccountInfo(name   = Sys.getenv("SHINYAPPS_NAME"),
               token  = Sys.getenv("SHINYAPPS_TOKEN"),
               secret = Sys.getenv("SHINYAPPS_SECRET"))

# Only upload what the app needs. The raw WRDS pull (data-raw/wrds_cache) is
# never uploaded.
deployApp(
  appName  = "hometown-playoff-effect",
  appFiles = c("app.R", "about.md",
               list.files("R", full.names = TRUE),
               "data/events.rds", "data/event_ar.rds", "data/metro_info.rds",
               "data/games.rds"),
  forceUpdate = TRUE
)

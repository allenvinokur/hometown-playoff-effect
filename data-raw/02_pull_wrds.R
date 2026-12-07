# data-raw/02_pull_wrds.R
# -----------------------------------------------------------------------------
# STEP 2 of the data pipeline: pull the WRDS data (CRSP + Compustat).
#
# >>> YOU (Allen) RUN THIS ON YOUR OWN COMPUTER with your WRDS login. <<<
# The raw WRDS files are saved in data-raw/wrds_cache/ which is listed in
# .gitignore, so they never get uploaded to GitHub or shinyapps.io
# (WRDS data can't be redistributed). The app only ships the small summary
# files that step 3 makes.
#
# What we pull and why:
#   comp.company        - company headquarters ZIP code (addzip), city, state
#   crsp.ccmxpf_lnkhist - CRSP/Compustat link table (GVKEY -> PERMNO)
#   crsp.msenames       - share code + exchange, to keep only common stocks
#   crsp.dsf            - daily returns, price, shares outstanding
#   crsp.dsedelist      - delisting returns (so dead firms are counted -> no
#                         survivorship bias)
#   crsp.dsi            - daily CRSP value-weighted market return (benchmark)
#
# Login: set WRDS_USER in your .Renviron file (see README), or just type it
# when asked. The password is asked in a pop-up and never saved in code.
# Takes about 5-15 minutes depending on WRDS speed.
# -----------------------------------------------------------------------------

library(DBI)
library(RPostgres)
library(data.table)
source("R/metro.R")

start_date <- "1999-01-01"   # one extra year so 2000 events have an estimation window
end_date   <- "2024-12-31"

cache_dir <- "data-raw/wrds_cache"
dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)

# ---- Connect -----------------------------------------------------------------
wrds_user <- Sys.getenv("WRDS_USER")
if (wrds_user == "") wrds_user <- readline("WRDS username: ")
wrds_pass <- Sys.getenv("WRDS_PASS")
if (wrds_pass == "") {
  wrds_pass <- if (requireNamespace("rstudioapi", quietly = TRUE) &&
                   rstudioapi::isAvailable()) {
    rstudioapi::askForPassword("WRDS password")
  } else readline("WRDS password: ")
}

wrds <- dbConnect(Postgres(),
                  host = "wrds-pgdata.wharton.upenn.edu", port = 9737,
                  dbname = "wrds", sslmode = "require",
                  user = wrds_user, password = wrds_pass)
rm(wrds_pass)   # don't keep the password in memory longer than needed
# (You will get a Duo push on your phone. Approve it.)

# ---- 1. Compustat headquarters locations ------------------------------------
company <- setDT(dbGetQuery(wrds, "
  SELECT gvkey, conm, addzip, city, state, loc, sic
  FROM comp.company
  WHERE loc = 'USA'"))

metro_zip3 <- fread("data-raw/metro_zip3.csv", colClasses = "character")
company[, metro := zip_to_metro(addzip, metro_zip3)]
company <- company[!is.na(metro)]
cat("Companies with HQ in a sports metro:", nrow(company), "\n")

# ---- 2. Link Compustat GVKEY to CRSP PERMNO ---------------------------------
# Standard filters: linktype LU/LC (reliable links), linkprim P/C (primary
# security). A missing linkenddt means the link is still active.
links <- setDT(dbGetQuery(wrds, "
  SELECT gvkey, lpermno AS permno, linkdt, linkenddt
  FROM crsp.ccmxpf_lnkhist
  WHERE linktype IN ('LU','LC') AND linkprim IN ('P','C')"))
links[is.na(linkenddt), linkenddt := as.Date("2099-12-31")]
links <- links[company[, .(gvkey, metro, conm, sic)], on = "gvkey", nomatch = 0]
permnos <- unique(links$permno)
cat("Matched PERMNOs:", length(permnos), "\n")

# ---- 3. Keep common stocks on NYSE / AMEX / NASDAQ -------------------------
names_tbl <- setDT(dbGetQuery(wrds, "
  SELECT permno, namedt, nameendt, shrcd, exchcd
  FROM crsp.msenames"))
names_tbl <- names_tbl[permno %in% permnos]

# ---- 4. Daily stock file, pulled in chunks of PERMNOs ----------------------
chunks <- split(permnos, ceiling(seq_along(permnos) / 500))
dsf <- rbindlist(lapply(seq_along(chunks), function(i) {
  cat("  CRSP daily chunk", i, "of", length(chunks), "\n")
  dbGetQuery(wrds, sprintf("
    SELECT permno, date, ret, prc, shrout
    FROM crsp.dsf
    WHERE date BETWEEN '%s' AND '%s' AND permno IN (%s)",
    start_date, end_date, paste(chunks[[i]], collapse = ",")))
}))

# ---- 5. Delisting returns ----------------------------------------------------
delist <- setDT(dbGetQuery(wrds, sprintf("
  SELECT permno, dlstdt AS date, dlret
  FROM crsp.dsedelist
  WHERE dlstdt BETWEEN '%s' AND '%s'", start_date, end_date)))
delist <- delist[permno %in% permnos]

# ---- 6. Market return --------------------------------------------------------
market <- setDT(dbGetQuery(wrds, sprintf("
  SELECT date, vwretd
  FROM crsp.dsi
  WHERE date BETWEEN '%s' AND '%s'", start_date, end_date)))

dbDisconnect(wrds)

# ---- Save everything (raw, NOT shipped with the app) -----------------------
saveRDS(links,     file.path(cache_dir, "links.rds"))
saveRDS(names_tbl, file.path(cache_dir, "names.rds"))
saveRDS(dsf,       file.path(cache_dir, "dsf.rds"))
saveRDS(delist,    file.path(cache_dir, "delist.rds"))
saveRDS(market,    file.path(cache_dir, "market.rds"))
unlink(file.path(cache_dir, "DEMO"))   # real data: remove the fake-data marker if it exists
cat("Saved WRDS pulls to", cache_dir, "\n",
    "CRSP daily rows:", nrow(dsf), " Market days:", nrow(market), "\n")

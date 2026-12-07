# R/metro.R
# -----------------------------------------------------------------------------
# Match a company's headquarters ZIP code (from Compustat) to a sports metro
# area. We use the first 3 digits of the ZIP code ("ZIP3"). The US Postal
# Service hands out ZIP3 prefixes by region, so one metro area = a short list
# of ZIP3 ranges. The ranges live in data-raw/metro_zip3.csv so anyone can
# check or change them without touching code.
# -----------------------------------------------------------------------------

#' Pull the 3-digit ZIP prefix out of a messy ZIP code
#'
#' Compustat ZIPs look like "02110", "02110-1234" or are blank / foreign.
#' @param zip character vector
#' @return character vector of 3 digits, or NA if it is not a US ZIP
zip3_from_zip <- function(zip) {
  z <- trimws(as.character(zip))
  ok <- !is.na(z) & grepl("^[0-9]{5}", z)   # must start with 5 digits
  out <- rep(NA_character_, length(z))
  out[ok] <- substr(z[ok], 1, 3)
  out
}

#' Look up the metro area for each ZIP code
#'
#' @param zip character vector of ZIP codes
#' @param metro_zip3 data.frame with columns metro, zip3_from, zip3_to
#'   (ZIP3 stored as text so leading zeros like "021" are kept)
#' @return character vector of metro names (NA if the ZIP is in none of them)
zip_to_metro <- function(zip, metro_zip3) {
  z3 <- suppressWarnings(as.integer(zip3_from_zip(zip)))
  from <- as.integer(metro_zip3$zip3_from)
  to   <- as.integer(metro_zip3$zip3_to)
  out <- rep(NA_character_, length(z3))
  # Loop over the ~60 ranges (fast), filling in matches.
  for (i in seq_along(from)) {
    hit <- !is.na(z3) & z3 >= from[i] & z3 <= to[i] & is.na(out)
    out[hit] <- metro_zip3$metro[i]
  }
  out
}

# Run all unit tests from the project folder with:
#   Rscript tests/testthat.R      (or testthat::test_dir("tests/testthat"))
library(testthat)
test_dir("tests/testthat", reporter = "summary", stop_on_failure = TRUE)

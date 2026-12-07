# Load the app's plain R functions (they live in R/, outside the tests folder).
for (f in list.files(test_path("..", "..", "R"), pattern = "\\.R$", full.names = TRUE)) {
  source(f, local = FALSE)
}

test_that("RngStream output is unchanged from stored golden results", {
  skip_on_cran()
  data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  skip_if_not(nzchar(data_folder) && dir.exists(data_folder))

  # Generated with the bundled 2018 inputs, default seed, one segment and one thread.
  # Performance work on the engine must leave these results bit-identical.
  golden <- readRDS(test_path("fixtures", "engine-output-golden.rds"))

  run <- function(yob) {
    shg <- new(SHGInterface)
    shg$input_data_folder <- data_folder
    shg$rng_strategy <- "RngStream"
    shg$num_threads <- 1
    shg$number_of_segments <- 1
    shg$runSimFromFixedValues(1000, 0, 0, yob)
  }

  expect_identical(run(1950), golden$cohort_1950)
  expect_identical(run(2010), golden$cohort_2010)
})

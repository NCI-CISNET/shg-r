# Per-person RngStream substreams (common random numbers), legacy_rng_streams = FALSE.

.crn_shg <- function(segments = 1, threads = 1, legacy = FALSE, cessation_year = 0) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  shg$rng_strategy <- "RngStream"
  shg$legacy_rng_streams <- legacy
  shg$number_of_segments <- segments
  shg$num_threads <- threads
  shg$immediate_cessation_year <- cessation_year
  shg
}

.crn_quiet <- function(expr) {
  utils::capture.output(out <- expr)
  out
}

test_that("legacy_rng_streams defaults to FALSE and survives a reset", {
  shg <- new(SHGInterface)
  expect_false(shg$legacy_rng_streams)
  shg$legacy_rng_streams <- TRUE
  shg$reset_to_factory_defaults()
  expect_false(shg$legacy_rng_streams)
})

test_that("CRN results do not depend on segment or thread count", {
  skip_on_cran()
  n <- 2003
  ref <- .crn_quiet(.crn_shg(1, 1)$runSimFromFixedValues(n, 0, 0, 1950))
  for (cfg in list(c(7, 1), c(7, 4), c(64, 8), c(-1, -1))) {
    out <- .crn_quiet(.crn_shg(cfg[1], cfg[2])$runSimFromFixedValues(n, 0, 0, 1950))
    expect_identical(out, ref, label = sprintf("segments=%d threads=%d", cfg[1], cfg[2]))
  }
})

test_that("CRN data frame runs and file output do not depend on segment count", {
  skip_on_cran()
  pop <- data.frame(
    race = 0,
    sex = 0,
    birth_cohort = rep(c(1940, 1950, 2010), each = 300)
  )
  a <- .crn_quiet(.crn_shg(1, 1)$runSimFromDataFrame(pop))
  b <- .crn_quiet(.crn_shg(9, 4)$runSimFromDataFrame(pop))
  expect_identical(a, b)

  rows <- function(path) {
    lines <- readLines(path, warn = FALSE)
    lines[grepl("^[0-9-]", trimws(lines)) & grepl(";", lines, fixed = TRUE)]
  }
  f1 <- tempfile(fileext = ".csv")
  f7 <- tempfile(fileext = ".csv")
  on.exit(unlink(c(f1, f7)), add = TRUE)
  .crn_quiet(.crn_shg(1, 1)$runSimFromFixedValues(503, 0, 0, 1950, f1))
  # One thread: Windows refuses disk output with multi-threaded execution.
  .crn_quiet(.crn_shg(7, 1)$runSimFromFixedValues(503, 0, 0, 1950, f7))
  expect_length(rows(f1), 503)
  expect_identical(rows(f1), rows(f7))
})

test_that("a scenario change leaves unaffected people's outcomes unchanged", {
  skip_on_cran()
  n <- 2000
  base <- .crn_quiet(.crn_shg()$runSimFromFixedValues(n, 0, 0, 1950))
  scen <- .crn_quiet(.crn_shg(cessation_year = 2000)$runSimFromFixedValues(n, 0, 0, 1950))
  never <- base$smoking_initiation_age < 0
  expect_gt(sum(never), 100)
  # Never-smokers are untouched by immediate cessation, so their draws and outcomes match.
  expect_identical(scen$smoking_initiation_age[never], base$smoking_initiation_age[never])
  expect_identical(scen$age_at_death[never], base$age_at_death[never])
})

test_that("legacy streams still depend on segment count", {
  skip_on_cran()
  a <- .crn_quiet(.crn_shg(1, 1, legacy = TRUE)$runSimFromFixedValues(503, 0, 0, 1950))
  b <- .crn_quiet(.crn_shg(7, 1, legacy = TRUE)$runSimFromFixedValues(503, 0, 0, 1950))
  expect_false(identical(a, b))
})

test_that("config_version decides the legacy_rng_streams default", {
  shg <- new(SHGInterface)
  cfg <- shg$getConfig()
  expect_equal(cfg$config_version, "1.1")
  expect_false(cfg$legacy_rng_streams)

  # Pre-CRN (1.0) configs reproduce the old shared-stream results.
  shg$useConfig(list(config_version = "1.0", rng_strategy = "RngStream"))
  expect_true(shg$legacy_rng_streams)

  # An explicit value wins over the version default.
  shg$useConfig(list(config_version = "1.0", rng_strategy = "RngStream", legacy_rng_streams = FALSE))
  expect_false(shg$legacy_rng_streams)

  # Current and unversioned configs use per-person streams. useConfig() merges into
  # the instance, so use fresh ones (a missing key keeps the current value).
  fresh <- new(SHGInterface)
  fresh$useConfig(list(config_version = "1.1", rng_strategy = "RngStream"))
  expect_false(fresh$legacy_rng_streams)
  fresh <- new(SHGInterface)
  fresh$useConfig(list(rng_strategy = "RngStream"))
  expect_false(fresh$legacy_rng_streams)

  shg$legacy_rng_streams <- TRUE
  shg2 <- new(SHGInterface)
  shg2$useConfig(shg$getConfig())
  expect_true(shg2$legacy_rng_streams)
})

test_that("shg_apply_config treats unversioned lists as current and 1.0 as legacy", {
  shg <- new(SHGInterface)
  shg_apply_config(shg, list(rng_strategy = "RngStream"))
  expect_false(shg$legacy_rng_streams)
  shg_apply_config(shg, list(config_version = "1.0", rng_strategy = "RngStream"))
  expect_true(shg$legacy_rng_streams)
})

test_that("legacy_rng_streams only applies to RngStream", {
  shg <- new(SHGInterface)
  shg$num_threads <- 1
  shg$number_of_segments <- 1
  shg$legacy_rng_streams <- TRUE
  expect_message(shg$rng_strategy <- "MersenneTwister", "Resetting legacy_rng_streams to FALSE")
  expect_false(shg$legacy_rng_streams)
  expect_error(shg$legacy_rng_streams <- TRUE, "only applies to rng_strategy 'RngStream'")
  shg$legacy_rng_streams <- FALSE
  expect_false(shg$legacy_rng_streams)

  # A 1.0 MersenneTwister config loads without turning the flag on.
  mt <- new(SHGInterface)
  mt$useConfig(list(
    config_version = "1.0", rng_strategy = "MersenneTwister",
    num_threads = 1, number_of_segments = 1
  ))
  expect_equal(mt$rng_strategy, "MersenneTwister")
  expect_false(mt$legacy_rng_streams)
  expect_error(
    mt$useConfig(list(rng_strategy = "MersenneTwister", legacy_rng_streams = TRUE)),
    "only applies"
  )
})

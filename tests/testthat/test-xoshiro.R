# Opt-in Xoshiro256 strategy: per-person xoshiro256++ streams.

.xo_shg <- function(segments = 1, threads = 1, seed = NULL, cessation_year = 0) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  shg$rng_strategy <- "Xoshiro256"
  if (!is.null(seed)) shg$xoshiro_seed <- seed
  shg$number_of_segments <- segments
  shg$num_threads <- threads
  shg$immediate_cessation_year <- cessation_year
  shg
}

# Golden results predate the smoker mortality fix (engine 6.9.0).
.xo_golden_shg <- function() {
  shg <- .xo_shg()
  shg$legacy_mortality_lookup <- TRUE
  shg
}

.xo_quiet <- function(expr) {
  utils::capture.output(out <- expr)
  out
}

test_that("xoshiro_seed defaults, validates and resets", {
  shg <- new(SHGInterface)
  shg$rng_strategy <- "Xoshiro256"
  expect_equal(shg$xoshiro_seed, 12345)
  shg$xoshiro_seed <- 2^53 - 1
  expect_equal(shg$xoshiro_seed, 2^53 - 1)
  expect_error(shg$xoshiro_seed <- 2^53, "whole number")
  expect_error(shg$xoshiro_seed <- -1, "whole number")
  expect_error(shg$xoshiro_seed <- 1.5, "whole number")
  expect_error(shg$xoshiro_seed <- NA_real_, "whole number")
  shg$reset_seeds_to_defaults()
  expect_equal(shg$xoshiro_seed, 12345)
  shg$xoshiro_seed <- 7
  shg$reset_to_factory_defaults()
  expect_equal(shg$rng_strategy, "RngStream")
  expect_equal(shg$xoshiro_seed, 12345)
})

test_that("Xoshiro256 output is unchanged from stored golden results", {
  skip_on_cran()
  golden <- readRDS(test_path("fixtures", "engine-output-golden-xoshiro.rds"))
  expect_identical(.xo_quiet(.xo_golden_shg()$runSimFromFixedValues(1000, 0, 0, 1950)), golden_cpd_as_index(golden$cohort_1950))
  expect_identical(.xo_quiet(.xo_golden_shg()$runSimFromFixedValues(1000, 0, 0, 2010)), golden_cpd_as_index(golden$cohort_2010))
})

test_that("Xoshiro256 results do not depend on segment or thread count", {
  skip_on_cran()
  n <- 2003
  ref <- .xo_quiet(.xo_shg(1, 1)$runSimFromFixedValues(n, 0, 0, 1950))
  for (cfg in list(c(7, 1), c(7, 4), c(64, 8), c(-1, -1))) {
    out <- .xo_quiet(.xo_shg(cfg[1], cfg[2])$runSimFromFixedValues(n, 0, 0, 1950))
    expect_identical(out, ref, label = sprintf("segments=%d threads=%d", cfg[1], cfg[2]))
  }
  pop <- data.frame(race = 0, sex = 0, birth_cohort = rep(c(1940, 1950, 2010), each = 300))
  expect_identical(
    .xo_quiet(.xo_shg(9, 4)$runSimFromDataFrame(pop)),
    .xo_quiet(.xo_shg(1, 1)$runSimFromDataFrame(pop))
  )
})

test_that("Xoshiro256 file output matches across segments and records the seed", {
  skip_on_cran()
  rows <- function(lines) lines[grepl("^[0-9-]", trimws(lines)) & grepl(";", lines, fixed = TRUE)]
  f1 <- tempfile(fileext = ".csv")
  f7 <- tempfile(fileext = ".csv")
  on.exit(unlink(c(f1, f7)), add = TRUE)
  # One thread: Windows refuses disk output with multi-threaded execution.
  .xo_quiet(.xo_shg(1, 1, seed = 99)$runSimFromFixedValues(503, 0, 0, 1950, f1))
  .xo_quiet(.xo_shg(7, 1, seed = 99)$runSimFromFixedValues(503, 0, 0, 1950, f7))
  l1 <- readLines(f1, warn = FALSE)
  l7 <- readLines(f7, warn = FALSE)
  expect_length(rows(l1), 503)
  expect_identical(rows(l1), rows(l7))
  expect_true(any(grepl("<RNGSTRATEGY>Xoshiro256</RNGSTRATEGY>", l1, fixed = TRUE)))
  expect_true(any(grepl("<XOSHIRO_SEED>99</XOSHIRO_SEED>", l1, fixed = TRUE)))
})

test_that("Xoshiro256 keeps common random numbers across scenarios", {
  skip_on_cran()
  base <- .xo_quiet(.xo_shg()$runSimFromFixedValues(2000, 0, 0, 1950))
  scen <- .xo_quiet(.xo_shg(cessation_year = 2000)$runSimFromFixedValues(2000, 0, 0, 1950))
  never <- base$smoking_initiation_age < 0
  expect_gt(sum(never), 100)
  expect_identical(scen$smoking_initiation_age[never], base$smoking_initiation_age[never])
  expect_identical(scen$age_at_death[never], base$age_at_death[never])
})

test_that("Xoshiro256 seed changes results and config round-trips", {
  skip_on_cran()
  a <- .xo_quiet(.xo_shg(seed = 1)$runSimFromFixedValues(500, 0, 0, 1950))
  b <- .xo_quiet(.xo_shg(seed = 2)$runSimFromFixedValues(500, 0, 0, 1950))
  expect_false(identical(a, b))

  src <- .xo_shg(seed = 2^40 + 3)
  cfg <- src$getConfig()
  expect_equal(cfg$rng_strategy, "Xoshiro256")
  expect_equal(as.numeric(cfg$seeds), 2^40 + 3)
  dst <- new(SHGInterface)
  dst$useConfig(cfg)
  expect_equal(dst$xoshiro_seed, 2^40 + 3)
  expect_identical(
    .xo_quiet(dst$runSimFromFixedValues(500, 0, 0, 1950)),
    .xo_quiet(src$runSimFromFixedValues(500, 0, 0, 1950))
  )
})

test_that("Xoshiro256 and RngStream give statistically matching outcomes", {
  skip_on_cran()
  n <- 50000
  xo <- .xo_quiet(.xo_shg(-1, -1)$runSimFromFixedValues(n, 0, 0, 1950))
  rs <- new(SHGInterface)
  rs$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  mrg <- .xo_quiet(rs$runSimFromFixedValues(n, 0, 0, 1950))
  p_never <- function(d) mean(d$smoking_initiation_age < 0)
  # Two-proportion z-test at a strict threshold: a real difference would be far larger.
  p1 <- p_never(xo)
  p2 <- p_never(mrg)
  se <- sqrt(p1 * (1 - p1) / n + p2 * (1 - p2) / n)
  expect_lt(abs(p1 - p2) / se, 4)
  death <- function(d) d$age_at_death[d$age_at_death >= 0]
  # Ages are whole years, so ks.test warns about ties; the approximate p-value is fine here.
  ks_p <- suppressWarnings(stats::ks.test(death(xo), death(mrg))$p.value)
  expect_gt(ks_p, 1e-4)
})

test_that("legacy_rng_streams cannot be combined with Xoshiro256", {
  shg <- new(SHGInterface)
  shg$legacy_rng_streams <- TRUE
  expect_message(shg$rng_strategy <- "Xoshiro256", "Resetting legacy_rng_streams to FALSE")
  expect_false(shg$legacy_rng_streams)
  expect_error(shg$legacy_rng_streams <- TRUE, "only applies to rng_strategy 'RngStream'")
  # A config can't turn it on either, but a 1.0 config without the key loads fine.
  expect_error(
    new(SHGInterface)$useConfig(list(rng_strategy = "Xoshiro256", legacy_rng_streams = TRUE)),
    "only applies"
  )
  old <- new(SHGInterface)
  old$useConfig(list(config_version = "1.0", rng_strategy = "Xoshiro256"))
  expect_false(old$legacy_rng_streams)
})

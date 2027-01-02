# cpd_format = "runs": list(people, cpd) with one row per run of ages in one CPD category.

runs_data <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")

runs_shg <- function(rng, cpd, threads = 1, legacy = FALSE) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- runs_data
  shg$rng_strategy <- rng
  if (legacy) shg$legacy_rng_streams <- TRUE
  shg$num_threads <- threads
  shg$number_of_segments <- if (threads == 1) 1 else 4
  shg$cpd_format <- cpd
  shg
}

# Rebuild the "sparse" CPD strings from runs.
runs_to_sparse <- function(res) {
  long <- shg_join_cpd_runs(res, "years", keep_never_smokers = FALSE)
  out <- rep("", nrow(res$people))
  if (nrow(long)) {
    vals <- split(long$cigarettes_per_day, long$person)
    out[as.integer(names(vals))] <- vapply(vals, paste, "", collapse = ", ")
  }
  out
}

quiet_run <- function(shg, n, yob) {
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, yob))
  out
}

test_that("runs give the same people and CPD as sparse for every RNG strategy", {
  modes <- list(
    crn = list(rng = "RngStream", legacy = FALSE),
    legacy = list(rng = "RngStream", legacy = TRUE),
    xoshiro = list(rng = "Xoshiro256", legacy = FALSE),
    mt = list(rng = "MersenneTwister", legacy = FALSE)
  )
  for (nm in names(modes)) {
    m <- modes[[nm]]
    for (yob in c(1950, 2010)) {
      sparse <- quiet_run(runs_shg(m$rng, "sparse", legacy = m$legacy), 2000, yob)
      runs <- quiet_run(runs_shg(m$rng, "runs", legacy = m$legacy), 2000, yob)
      expect_named(runs, c("people", "cpd"))
      expect_identical(runs$people, sparse[names(runs$people)], info = paste(nm, yob))
      expect_false("cigarettes_per_day" %in% names(runs$people))
      expect_identical(runs_to_sparse(runs), sparse$cigarettes_per_day, info = paste(nm, yob))
    }
  }
})

test_that("runs are well formed", {
  res <- quiet_run(runs_shg("RngStream", "runs"), 3000, 1950)
  cpd <- res$cpd
  expect_named(cpd, c("person", "start_age", "end_age", "cpd_category"))
  expect_true(all(vapply(cpd, is.integer, TRUE)))
  expect_true(all(cpd$cpd_category %in% c(1, 2, 3, 4, 5, 6)))
  expect_true(all(cpd$end_age >= cpd$start_age))
  expect_false(is.unsorted(cpd$person))
  smokers <- which(res$people$smoking_initiation_age != -999)
  expect_setequal(unique(cpd$person), smokers)
  # Each person's first run starts at initiation; consecutive runs touch and change category.
  first <- !duplicated(cpd$person)
  expect_identical(cpd$start_age[first], res$people$smoking_initiation_age[cpd$person[first]])
  nxt <- which(!first)
  expect_equal(cpd$start_age[nxt], cpd$end_age[nxt - 1] + 1)
  expect_true(all(cpd$cpd_category[nxt] != cpd$cpd_category[nxt - 1]))
})

test_that("runs do not depend on threads or segments", {
  one <- quiet_run(runs_shg("RngStream", "runs", threads = 1), 4000, 1950)
  many <- quiet_run(runs_shg("RngStream", "runs", threads = 2), 4000, 1950)
  expect_identical(one, many)
  one <- quiet_run(runs_shg("Xoshiro256", "runs", threads = 1), 4000, 1950)
  many <- quiet_run(runs_shg("Xoshiro256", "runs", threads = 2), 4000, 1950)
  expect_identical(one, many)
})

test_that("runs work for population data frames", {
  pop <- data.frame(race = 0, sex = 0, birth_cohort = rep(c(1940, 2010), each = 500))
  sparse <- runs_shg("RngStream", "sparse")$runSimFromDataFrame(pop)
  runs <- runs_shg("RngStream", "runs")$runSimFromDataFrame(pop)
  expect_identical(runs$people, sparse[names(runs$people)])
  expect_identical(runs_to_sparse(runs), sparse$cigarettes_per_day)
})

test_that("runs work with attach_run_info", {
  shg <- runs_shg("RngStream", "runs")
  utils::capture.output(b <- shg$runSimFromFixedValues(500, 0, 0, 1950, TRUE, NULL))
  expect_named(b$results, c("people", "cpd"))
  expect_equal(b$repro_config$results$summary$n_rows, 500)
  expect_true(nzchar(b$repro_config$results$content_md5))
})

test_that("shg_cpd_to_cigarettes maps category indexes to cigarettes per day", {
  expect_equal(shg_cpd_to_cigarettes(c(1, 2, 3, 4, 5, 6, NA), c(3, 10, 20, 30, 40, 60)), c(3, 10, 20, 30, 40, 60, NA))
  expect_equal(shg_cpd_to_cigarettes(c(2, 1), values = c(5, 12)), c(12, 5))
  expect_length(shg_cpd_to_cigarettes(integer(), c(3, 10, 20, 30, 40, 60)), 0)
  expect_error(shg_cpd_to_cigarettes(7, c(3, 10, 20, 30, 40, 60)), "CPD category 7 has no value")
  expect_error(shg_cpd_to_cigarettes(0, c(3, 10, 20, 30, 40, 60)), "has no value")
  expect_error(shg_cpd_to_cigarettes(1, values = character()), "cigarettes per day")
})

test_that("runs carry the cigarettes per day the simulation used", {
  shg <- runs_shg("RngStream", "runs", threads = 2)
  res <- quiet_run(shg, 500, 1950)
  expect_equal(attr(res$cpd, "cpd_category_values"), c(3, 10, 20, 30, 40, 60))
  shg$cpd_category_values <- c(2, 12, 22, 32, 45, 70)
  res <- quiet_run(shg, 500, 1950)
  expect_equal(attr(res$cpd, "cpd_category_values"), c(2, 12, 22, 32, 45, 70))
  shg$cpd_format <- "sparse"
  sparse <- quiet_run(shg, 500, 1950)
  expect_true(any(grepl("45", sparse$cigarettes_per_day, fixed = TRUE)))
  expect_identical(shg_join_cpd_runs(res, "sparse"), sparse)
  j <- shg_join_cpd_runs(res, "years", keep_never_smokers = FALSE)
  expect_equal(j$cigarettes_per_day, c(2, 12, 22, 32, 45, 70)[j$cpd_category])
  expect_equal(shg_join_cpd_runs(res, "years", values = 1:6)$cigarettes_per_day,
               shg_join_cpd_runs(res, "years")$cpd_category)
})

test_that("cpd_format accepts runs", {
  shg <- new(SHGInterface)
  shg$cpd_format <- "runs"
  expect_identical(shg$cpd_format, "runs")
  expect_error(shg$cpd_format <- "list", "'none', 'sparse', 'legacy', or 'runs'")
})

test_that("shg_join_cpd_runs joins runs to people", {
  people <- data.frame(sex = c(0, 1, 0), birth_cohort = c(1950, 1960, 1970))
  runs <- data.frame(person = c(3, 1, 1), start_age = c(20, 18, 15),
                     end_age = c(20, 19, 17), cpd_category = c(6, 1, 3))
  x <- list(people = people, cpd = runs)

  expect_error(shg_join_cpd_runs(x), "'values'")
  attr(x$cpd, "cpd_category_values") <- c(3, 10, 20, 30, 40, 60)
  j <- shg_join_cpd_runs(x)
  expect_named(j, c("person", "sex", "birth_cohort", "start_age", "end_age",
                    "cpd_category", "cigarettes_per_day"))
  expect_equal(j$person, c(1, 1, 2, 3))
  expect_equal(j$birth_cohort, c(1950, 1950, 1960, 1970))
  expect_equal(j$start_age, c(15, 18, NA, 20))
  expect_equal(j$cigarettes_per_day, c(20, 3, NA, 60))
  expect_equal(shg_join_cpd_runs(x, keep_never_smokers = FALSE)$person, c(1, 1, 3))

  y <- shg_join_cpd_runs(x, "years")
  expect_equal(y$person, c(1, 1, 1, 1, 1, 2, 3))
  expect_equal(y$age, c(15, 16, 17, 18, 19, NA, 20))
  expect_equal(y$cigarettes_per_day, c(20, 20, 20, 3, 3, NA, 60))
  expect_equal(nrow(shg_join_cpd_runs(x, "years", keep_never_smokers = FALSE)), 6)

  s <- shg_join_cpd_runs(x, "sparse")
  expect_equal(s$cigarettes_per_day, c("20, 20, 20, 3, 3", "", "60"))
  expect_equal(s[names(people)], people)

  attr(runs, "cpd_category_values") <- c(3, 10, 20, 30, 40, 60)
  none <- list(people = people, cpd = runs[0, ])
  expect_equal(shg_join_cpd_runs(none)$person, 1:3)
  expect_equal(nrow(shg_join_cpd_runs(none, keep_never_smokers = FALSE)), 0)
  expect_equal(shg_join_cpd_runs(none, "sparse")$cigarettes_per_day, rep("", 3))

  expect_error(shg_join_cpd_runs(runs), "list\\(people, cpd\\)")
  expect_error(shg_join_cpd_runs(list(people = people, cpd = data.frame(x = 1))), "cpd_format")
  bad <- runs
  bad$person[1] <- 4
  expect_error(shg_join_cpd_runs(list(people = people, cpd = bad)), "row numbers")
})

test_that("shg_join_cpd_runs sparse shape matches cpd_format = \"sparse\"", {
  for (rng in c("RngStream", "Xoshiro256")) {
    runs <- quiet_run(runs_shg(rng, "runs", threads = 2), 3000, 1950)
    sparse <- quiet_run(runs_shg(rng, "sparse", threads = 2), 3000, 1950)
    expect_identical(shg_join_cpd_runs(runs, "sparse"), sparse)
    expect_equal(nrow(shg_join_cpd_runs(runs)),
                 nrow(runs$cpd) + sum(tabulate(runs$cpd$person, 3000) == 0))
  }
  pop <- data.frame(race = 0, sex = 0, birth_cohort = rep(c(1940, 1950, 2010), 200))
  res <- list()
  for (cpd in c("runs", "sparse")) {
    shg <- runs_shg("RngStream", cpd, threads = 2)
    utils::capture.output(res[[cpd]] <- shg$runSimFromDataFrame(pop))
  }
  expect_identical(shg_join_cpd_runs(res$runs, "sparse"), res$sparse)
})

# Smoker mortality columns (engine 6.9.0). Each year a current smoker's risk comes from the
# mortality column of their CPD category that year; a former smoker's Burns blend uses the
# column of their category in the last year they smoked, so risk continues from the smoking
# years; both at the person's age. legacy_mortality_lookup = TRUE keeps the old lookup
# (CS_CAT1 at age + 1 for every smoker).
#
# Regression guard: before 6.9.0 the engine ignored CS_CAT2 to CS_CAT6 and read CS_CAT1 one
# year late. These tests fail if any column is ignored, read at the wrong age, or read for
# the wrong people.
#
# With per-person streams, changing one cell of the mortality file can only change the
# deaths of people whose risk reads that cell, so these tests edit single cells and check
# exactly who changes.

mort_cpd_values <- c(3, 10, 20, 30, 40, 60)

# Copy of the bundled inputs whose acm.csv is rewritten (so edited and unedited runs read
# numbers formatted the same way).
mort_test_inputs <- function() {
  dir <- tempfile("shg-mort-")
  dir.create(dir)
  src <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  file.copy(file.path(src, c("smok", "mort")), dir, recursive = TRUE)
  acm <- utils::read.csv(file.path(dir, "mort", "acm.csv"))
  mort_write_acm(dir, acm)
  list(dir = dir, acm = acm)
}

mort_write_acm <- function(dir, acm) {
  utils::write.csv(acm, file.path(dir, "mort", "acm.csv"), row.names = FALSE, quote = FALSE)
}

mort_run <- function(dir, legacy = FALSE, n = 40000, yob = 1940, rng = "RngStream") {
  shg <- new(SHGInterface)
  shg$input_data_folder <- dir
  shg$rng_strategy <- rng
  shg$legacy_mortality_lookup <- legacy
  shg$num_threads <- 2
  shg$number_of_segments <- 4
  shg$cpd_format <- "runs"
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, yob))
  out
}

# CPD category of each person at the given age (one age per person, or one for all), from
# a "runs" result; NA where they have no CPD at that age.
mort_category_at <- function(res, age) {
  runs <- res$cpd
  age <- rep_len(age, nrow(res$people))
  hit <- runs$start_age <= age[runs$person] & runs$end_age >= age[runs$person]
  out <- rep(NA_integer_, nrow(res$people))
  out[runs$person[hit]] <- runs$cpd_category[hit]
  out
}

# Category in the last year smoked (the age before quitting; the initiation age if they quit
# the year they start); NA for never smokers and people who never quit.
mort_last_category <- function(res) {
  p <- res$people
  last <- mort_category_at(res, pmax(p$smoking_cessation_age - 1, p$smoking_initiation_age))
  last[p$smoking_cessation_age < 0] <- NA
  last
}

# Smoking status at age a: "current" in [initiation, quit), "former" from the quit age.
mort_status_at <- function(people, a) {
  init <- people$smoking_initiation_age
  cess <- people$smoking_cessation_age
  ifelse(init < 0 | init > a, "never",
         ifelse(cess < 0 | a < cess, "current", "former"))
}

mort_alive_at <- function(people, a) {
  d <- people$age_at_death
  d == -999 | d >= a
}

test_that("legacy_mortality_lookup defaults by config_version", {
  shg <- new(SHGInterface)
  expect_false(shg$legacy_mortality_lookup)
  cfg <- shg$getConfig()
  expect_equal(cfg$config_version, "1.2")
  expect_false(cfg$legacy_mortality_lookup)

  for (ver in c("1.0", "1.1")) {
    old <- new(SHGInterface)
    old$useConfig(list(config_version = ver, rng_strategy = "RngStream"))
    expect_true(old$legacy_mortality_lookup)
  }
  old <- new(SHGInterface)
  old$useConfig(list(config_version = "1.1", rng_strategy = "RngStream", legacy_mortality_lookup = FALSE))
  expect_false(old$legacy_mortality_lookup)

  cur <- new(SHGInterface)
  cur$useConfig(list(config_version = "1.2", rng_strategy = "RngStream"))
  expect_false(cur$legacy_mortality_lookup)

  shg$legacy_mortality_lookup <- TRUE
  copy <- new(SHGInterface)
  copy$useConfig(shg$getConfig())
  expect_true(copy$legacy_mortality_lookup)
  shg$reset_to_factory_defaults()
  expect_false(shg$legacy_mortality_lookup)
})

test_that("each year's risk reads that year's category column, at that age", {
  skip_on_cran()
  inp <- mort_test_inputs()
  on.exit(unlink(inp$dir, recursive = TRUE), add = TRUE)
  age <- 50
  base <- mort_run(inp$dir)
  people <- base$people
  cat_now <- mort_category_at(base, age)
  cat_last <- mort_last_category(base)
  status <- mort_status_at(people, age)
  alive <- mort_alive_at(people, age)
  quit_now <- alive & people$smoking_cessation_age == age
  seen <- c(current = 0, quit_now = 0, former = 0)

  for (k in 1:6) {
    acm <- inp$acm
    acm[acm$YOB == 1940 & acm$AGE == age, paste0("CS_CAT", k)] <- 1
    mort_write_acm(inp$dir, acm)
    res <- mort_run(inp$dir)
    expect_identical(res$people$smoking_initiation_age, people$smoking_initiation_age)
    expect_identical(res$cpd, base$cpd)
    changed <- res$people$age_at_death != people$age_at_death
    died_now <- res$people$age_at_death == age

    # Current smokers alive at 50 who smoke at category k that year die at exactly 50.
    cur_k <- alive & status == "current" & cat_now %in% k
    expect_true(all(died_now[cur_k]))
    seen["current"] <- seen["current"] + sum(cur_k)

    # Continuity: in the quit year the Burns factor is 1, so the blend is the column of the
    # last year smoked. People quitting at 50 whose last category is k die at exactly 50.
    quit_k <- quit_now & cat_last %in% k
    expect_true(all(died_now[quit_k]))
    seen["quit_now"] <- seen["quit_now"] + sum(quit_k)

    # Other former smokers can only change if their last category is k, and not before 50.
    for_k <- alive & status == "former" & cat_last %in% k
    expect_true(all(res$people$age_at_death[changed & for_k] >= age))
    seen["former"] <- seen["former"] + sum(changed & for_k & !quit_k)

    # Nobody else changes: never smokers, other categories, people dead before 50.
    expect_true(all(!changed[!(cur_k | for_k)]))
  }
  expect_gt(seen[["current"]], 100)
  expect_gt(seen[["quit_now"]], 10)
  expect_gt(seen[["former"]], 10)
})

test_that("legacy lookup reads CS_CAT1 at age + 1 for every smoker", {
  skip_on_cran()
  inp <- mort_test_inputs()
  on.exit(unlink(inp$dir, recursive = TRUE), add = TRUE)
  age <- 50
  base <- mort_run(inp$dir, legacy = TRUE)
  people <- base$people

  # Columns 2 to 6 are never read.
  acm <- inp$acm
  acm[acm$YOB == 1940, paste0("CS_CAT", 2:6)] <- 1
  mort_write_acm(inp$dir, acm)
  expect_identical(mort_run(inp$dir, legacy = TRUE), base)

  # CS_CAT1 at age 50 is read for age 49: current smokers alive at 49 die at 49.
  acm <- inp$acm
  acm[acm$YOB == 1940 & acm$AGE == age, "CS_CAT1"] <- 1
  mort_write_acm(inp$dir, acm)
  res <- mort_run(inp$dir, legacy = TRUE)
  cur49 <- mort_alive_at(people, age - 1) & mort_status_at(people, age - 1) == "current"
  expect_gt(sum(cur49), 100)
  expect_true(all(res$people$age_at_death[cur49] == age - 1))
})

test_that("default lookup output is unchanged from stored golden results", {
  skip_on_cran()
  golden <- readRDS(test_path("fixtures", "engine-output-golden-mortality.rds"))
  for (rng in c("RngStream", "Xoshiro256")) {
    for (yob in c(1950, 2010)) {
      shg <- new(SHGInterface)
      shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
      shg$rng_strategy <- rng
      shg$num_threads <- 1
      shg$number_of_segments <- 1
      out <- NULL
      utils::capture.output(out <- shg$runSimFromFixedValues(1000, 0, 0, yob))
      expect_identical(out, golden[[paste(rng, yob)]])
    }
  }
})

test_that("a mortality file without a column per CPD category is rejected", {
  skip_on_cran()
  inp <- mort_test_inputs()
  on.exit(unlink(inp$dir, recursive = TRUE), add = TRUE)
  mort_write_acm(inp$dir, inp$acm[, c("RACE", "SEX", "YOB", "AGE", "NS", "CS_CAT1")])
  expect_error(mort_run(inp$dir, n = 2000), "CS_CAT")
  # The legacy lookup only reads CS_CAT1, so it still runs.
  expect_s3_class(mort_run(inp$dir, legacy = TRUE, n = 2000)$people, "data.frame")
})

test_that("average CPD stops at the last year smoked (legacy also counts the quit age)", {
  # Everyone smokes in category 1 before age 40 and in category 6 from age 40, so for a
  # person who quits at 40 the category 6 value appears only in the quit-age CPD entry.
  inputs <- mort_test_inputs()
  cpd_path <- file.path(inputs$dir, "smok", "cpd.csv")
  cpd <- utils::read.csv(cpd_path)
  cpd[paste0("CAT", 1:6)] <- 0
  cpd$CAT1[cpd$AGE < 40] <- 1
  cpd$CAT6[cpd$AGE >= 40] <- 1
  utils::write.csv(cpd, cpd_path, row.names = FALSE, quote = FALSE)

  run <- function(cat6_value, legacy) {
    shg <- new(SHGInterface)
    shg$input_data_folder <- inputs$dir
    shg$legacy_mortality_lookup <- legacy
    shg$cpd_category_values <- c(3, 10, 20, 30, 40, cat6_value)
    shg$num_threads <- 2
    shg$number_of_segments <- 4
    out <- NULL
    utils::capture.output(out <- shg$runSimFromFixedValues(100000, 0, 0, 1940))
    out
  }

  for (legacy in c(FALSE, TRUE)) {
    low <- run(60, legacy)
    high <- run(600, legacy)
    quit_at_40 <- low$smoking_cessation_age == 40 & low$smoking_initiation_age < 40
    expect_gt(sum(quit_at_40), 100)
    changed <- sum(low$age_at_death[quit_at_40] != high$age_at_death[quit_at_40])
    if (legacy) expect_gt(changed, 0) else expect_equal(changed, 0)
  }
})

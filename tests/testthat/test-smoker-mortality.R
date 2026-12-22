# Smoker mortality columns (engine 6.9.0). A current smoker's yearly risk comes from the
# mortality column of the CPD category nearest their average CPD; a former smoker's Burns
# blend uses the column of their category in the last year before quitting; both at the
# person's age. legacy_mortality_lookup = TRUE keeps the old CS_CAT1-at-age+1 lookup.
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

# Expected categories per person from a "runs" result: avg_cat (nearest the average CPD
# over the output ages; halfway goes up) and last_cat (category at the age before quitting,
# or at initiation if they quit the year they start). NA for never smokers.
mort_expected_categories <- function(res) {
  runs <- res$cpd
  n <- nrow(res$people)
  len <- runs$end_age - runs$start_age + 1
  total <- tabulate(rep(runs$person, len), n)
  cpd_sum <- rowsum(mort_cpd_values[runs$cpd_category] * len, runs$person)
  avg <- rep(NA_real_, n)
  avg[as.integer(rownames(cpd_sum))] <- cpd_sum[, 1] / total[as.integer(rownames(cpd_sum))]
  dist <- abs(outer(avg, mort_cpd_values, "-"))
  avg_cat <- ifelse(is.na(avg), NA, 7 - max.col(-dist[, 6:1, drop = FALSE], ties.method = "first"))
  cess <- res$people$smoking_cessation_age
  init <- res$people$smoking_initiation_age
  last_age <- pmax(cess - 1, init)
  hit <- runs$start_age <= last_age[runs$person] & runs$end_age >= last_age[runs$person]
  last_cat <- rep(NA_integer_, n)
  quit <- runs$person[hit & cess[runs$person] >= 0]
  last_cat[quit] <- runs$cpd_category[hit & cess[runs$person] >= 0]
  list(avg = avg, avg_cat = avg_cat, last_cat = last_cat)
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

test_that("each smoker's risk reads their own category's column at their age", {
  skip_on_cran()
  inp <- mort_test_inputs()
  on.exit(unlink(inp$dir, recursive = TRUE), add = TRUE)
  age <- 50
  base <- mort_run(inp$dir)
  people <- base$people
  cats <- mort_expected_categories(base)
  status <- mort_status_at(people, age)
  alive <- mort_alive_at(people, age)
  seen_current <- 0
  seen_former <- 0

  for (k in 1:6) {
    acm <- inp$acm
    cell <- acm$YOB == 1940 & acm$AGE == age
    acm[cell, paste0("CS_CAT", k)] <- 1
    mort_write_acm(inp$dir, acm)
    res <- mort_run(inp$dir)
    expect_identical(res$people$smoking_initiation_age, people$smoking_initiation_age)
    expect_identical(res$cpd, base$cpd)
    changed <- res$people$age_at_death != people$age_at_death

    # Current smokers alive at 50 in category k die at exactly 50 (certain death that year).
    cur_k <- alive & status == "current" & cats$avg_cat %in% k
    expect_true(all(res$people$age_at_death[cur_k] == age))
    seen_current <- seen_current + sum(cur_k)

    # Former smokers can only change if their last category is k, and not before 50.
    for_k <- alive & status == "former" & cats$last_cat %in% k
    expect_true(all(!changed[status == "former" & !for_k]))
    expect_true(all(res$people$age_at_death[changed & for_k] >= age))
    seen_former <- seen_former + sum(changed & for_k)

    # Nobody else changes: never smokers, other categories, people dead before 50.
    expect_true(all(!changed[!(cur_k | for_k)]))
  }
  expect_gt(seen_current, 100)
  expect_gt(seen_former, 10)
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

test_that("the reference category rule used above takes the higher category at halfway points", {
  res <- list(
    people = data.frame(smoking_initiation_age = c(20, 20, 20),
                        smoking_cessation_age = c(21, 21, 23),
                        age_at_death = -999),
    cpd = data.frame(person = c(1, 1, 2, 2, 3), start_age = c(20, 21, 20, 21, 20),
                     end_age = c(20, 21, 20, 21, 23), cpd_category = c(1, 2, 3, 2, 4))
  )
  cats <- mort_expected_categories(res)
  expect_equal(cats$avg, c(6.5, 15, 30))
  expect_equal(cats$avg_cat, c(2, 3, 4))
  expect_equal(cats$last_cat, c(1, 3, 4))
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

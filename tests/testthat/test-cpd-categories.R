# "runs" output reports CPD as category indexes (1, 2, ...), one per category of the CPD input
# file, whatever the number of categories. The "sparse" and "legacy" formats and file output
# report cigarettes per day, from cpd_category_values (cigarettes per day for each category,
# also used by the former-smoker Burns formula). It defaults to 3, 10, 20, 30, 40, 60 for 6
# categories and must be set for any other number.

# Bundled inputs with CPD categories 5 and 6 merged into one (5 categories). Mortality keeps
# CS_CAT1..CS_CAT(mort_cs) columns.
cat_test_inputs <- function(mort_cs = 5) {
  dir <- tempfile("shg-cat-")
  dir.create(dir)
  src <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  file.copy(file.path(src, c("smok", "mort")), dir, recursive = TRUE)
  unlink(file.path(dir, "smok", "metadata.yml")) # describes 6 categories
  cpd <- utils::read.csv(file.path(dir, "smok", "cpd.csv"))
  cpd$CAT5 <- cpd$CAT5 + cpd$CAT6
  cpd$CAT6 <- NULL
  utils::write.csv(cpd, file.path(dir, "smok", "cpd.csv"), row.names = FALSE, quote = FALSE)
  acm <- utils::read.csv(file.path(dir, "mort", "acm.csv"))
  keep <- c("RACE", "SEX", "YOB", "AGE", "NS", paste0("CS_CAT", seq_len(mort_cs)))
  utils::write.csv(acm[keep], file.path(dir, "mort", "acm.csv"), row.names = FALSE, quote = FALSE)
  dir
}

cat_run <- function(dir, values = NULL, n = 5000, format = "runs", yob = 1950) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- dir
  if (!is.null(values)) shg$cpd_category_values <- values
  shg$num_threads <- 2
  shg$number_of_segments <- 4
  shg$cpd_format <- format
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, yob))
  out
}

test_that("runs report category indexes; sparse and legacy report cigarettes per day", {
  dir <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  runs <- cat_run(dir, n = 3000)
  expect_true(all(runs$cpd$cpd_category %in% 1:6))
  sparse <- cat_run(dir, n = 3000, format = "sparse")
  expect_false("cpd_category" %in% names(sparse))
  values <- as.numeric(unlist(strsplit(sparse$cigarettes_per_day[nzchar(sparse$cigarettes_per_day)], ", ")))
  expect_true(all(values %in% c(3, 10, 20, 30, 40, 60)))
  expect_identical(shg_join_cpd_runs(runs, "sparse"), sparse)
  legacy <- cat_run(dir, n = 3000, format = "legacy")
  first <- legacy$cigarettes_per_day[nzchar(legacy$cigarettes_per_day)][1]
  expect_match(first, "^[0-9]+ \\((3|10|20|30|40|60)\\)")
})

test_that("a CPD file with 5 categories works once cpd_category_values is set", {
  dir <- cat_test_inputs()
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  expect_error(cat_run(dir), "cpd_category_values")
  expect_error(cat_run(dir, values = c(3, 10, 20, 30, 40, 60)), "6 values, but the CPD file has 5")
  res <- cat_run(dir, values = c(3, 10, 20, 30, 45), n = 20000)
  expect_true(all(res$cpd$cpd_category %in% 1:5))
  expect_true(5 %in% res$cpd$cpd_category)
  sparse <- cat_run(dir, values = c(3, 10, 20, 30, 45), n = 20000, format = "sparse")
  expect_identical(shg_join_cpd_runs(res, "sparse"), sparse)
  expect_true(any(grepl("45", sparse$cigarettes_per_day, fixed = TRUE)))
})

test_that("the mortality file needs a CS column for every CPD category", {
  dir <- cat_test_inputs(mort_cs = 4)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  expect_error(cat_run(dir, values = c(3, 10, 20, 30, 45)), "CS_CAT1 to CS_CAT5")
})

test_that("cpd_category_values only changes former smokers' mortality", {
  dir <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  base <- cat_run(dir, n = 20000)
  expect_identical(cat_run(dir, values = c(3, 10, 20, 30, 40, 60), n = 20000), base)
  doubled <- cat_run(dir, values = 2 * c(3, 10, 20, 30, 40, 60), n = 20000)
  p0 <- base$people
  p1 <- doubled$people
  expect_identical(p1$smoking_initiation_age, p0$smoking_initiation_age)
  expect_identical(p1$smoking_cessation_age, p0$smoking_cessation_age)
  strip <- function(cpd) `attr<-`(cpd, "cpd_category_values", NULL)
  expect_identical(strip(doubled$cpd), strip(base$cpd))
  changed <- p1$age_at_death != p0$age_at_death
  expect_gt(sum(changed), 0)
  # Only people who quit (and so have former-smoker years) can change.
  expect_true(all(p0$smoking_cessation_age[changed] >= 0))
})

test_that("cpd_category_values validates, round-trips through configs and resets", {
  shg <- new(SHGInterface)
  expect_length(shg$cpd_category_values, 0)
  expect_null(shg$getConfig()$cpd_category_values)
  expect_error(shg$cpd_category_values <- c(3, -1), "positive integers")
  expect_error(shg$cpd_category_values <- c(3, NA), "positive integers")
  shg$cpd_category_values <- c(5, 15, 25)
  expect_equal(shg$getConfig()$cpd_category_values, c(5, 15, 25))
  copy <- new(SHGInterface)
  copy$useConfig(shg$getConfig())
  expect_equal(copy$cpd_category_values, c(5, 15, 25))
  shg$reset_to_factory_defaults()
  expect_length(shg$cpd_category_values, 0)
})

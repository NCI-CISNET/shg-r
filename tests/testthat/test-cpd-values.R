resolve <- SmokingHistoryGenerator:::.shg_resolve_cpd_values

write_set <- function(lines = NULL, dir = tempfile("shg_cpd_")) {
  dir.create(file.path(dir, "params"), recursive = TRUE)
  if (!is.null(lines)) writeLines(lines, file.path(dir, "metadata.yml"))
  file.path(dir, "params", "cpd.csv")
}

two <- c("cpd_categories:",
         "  1: {min: 1, max: 9, value: 4}",
         "  2: {min: 10, max: null, value: 15}")

test_that("user values come before metadata.yml", {
  expect_equal(resolve(c(5, 20), write_set(two), 2), c(5, 20))
  expect_error(resolve(c(5, 20, 30), write_set(two), 2), "has 3 values")
})

test_that("values are read from the parameter set's metadata.yml", {
  expect_equal(resolve(numeric(0), write_set(two), 2), c(4, 15))
})

test_that("cpd_categories must match the CPD file", {
  expect_error(resolve(numeric(0), write_set(two), 6), "categories 1 to 6")
  expect_error(resolve(numeric(0), write_set(sub("value: 4", "value: x", two)), 2), "category 1")
})

test_that("without values the run stops: there are no defaults", {
  expect_error(resolve(numeric(0), write_set(), 6), "not specified")
  expect_error(resolve(numeric(0), write_set("title: no categories"), 6), "not specified")
  expect_error(shg_cpd_to_cigarettes(1), "'values'")
})

test_that("values must be positive integers that agree with min and max", {
  expect_error(resolve(c(3, 12.5), write_set(), 2), "positive integers")
  expect_error(resolve(c(0, 5), write_set(), 2), "positive integers")
  for (bad in list(c("value: 4", "value: 4.5"), c("value: 4", "value: 10"),
                   c("min: 10", "min: 16"), c("max: 9", "max: 8.5"))) {
    expect_error(resolve(numeric(0), write_set(sub(bad[1], bad[2], two)), 2), "category")
  }
})

test_that("the bundled inputs run without a warning", {
  shg <- new(SHGInterface)
  expect_no_warning(shg$runSimFromFixedValues(100, 0, 0, 1950))
})

test_that("the mortality file must have exactly one column per CPD category", {
  from <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  dir <- tempfile("shg_cols_")
  dir.create(dir)
  file.copy(file.path(from, c("smok", "mort")), dir, recursive = TRUE)
  mort <- read.csv(file.path(dir, "mort", "acm.csv"))
  mort$CS_CAT7 <- mort$CS_CAT6
  write.csv(mort, file.path(dir, "mort", "acm.csv"), row.names = FALSE, quote = FALSE)
  shg <- new(SHGInterface)
  shg$input_data_folder <- dir
  expect_error(shg$runSimFromFixedValues(100, 0, 0, 1950), "exactly CS_CAT1 to CS_CAT6")
})

test_that("LegacyRunWebVersion needs the values too", {
  skip_on_cran()
  from <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  dir <- tempfile("shg_web_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  file.copy(file.path(from, c("smok", "mort")), dir, recursive = TRUE)
  unlink(file.path(dir, "smok", "metadata.yml"))
  txt <- readLines(test_path("../templates/test_input_example.txt"))
  input <- file.path(dir, "input.txt")
  writeLines(as.character(glue::glue(
    paste(txt, collapse = "\n"),
    rng_strategy = "RngStream", yob = 1950, cessation_yr = 0,
    data_folder = normalizePath(dir, winslash = "/"), outputs_folder = dir
  )), input)
  shg <- new(SHGInterface)
  expect_error(utils::capture.output(shg$LegacyRunWebVersion(input)), "not specified")
  shg$cpd_category_values <- c(3, 10, 20, 30, 40, 60)
  expect_no_error(utils::capture.output(shg$LegacyRunWebVersion(input)))
})

write_text <- function(cpd_path, lines) {
  writeLines(lines, file.path(dirname(dirname(cpd_path)), "cpd_category_values.txt"))
  cpd_path
}

test_that("cpd_category_values.txt comes before metadata.yml, and user values before both", {
  path <- write_text(write_set(two), c("# cigarettes per day", "5", "25"))
  expect_equal(resolve(numeric(0), path, 2), c(5, 25))
  expect_equal(resolve(c(7, 30), path, 2), c(7, 30))
  expect_equal(resolve(numeric(0), write_text(write_set(), "5, 25  # one line"), 2), c(5, 25))
  # next to cpd.csv itself
  path <- write_set()
  writeLines(c("5", "25"), file.path(dirname(path), "cpd_category_values.txt"))
  expect_equal(resolve(numeric(0), path, 2), c(5, 25))
})

test_that("cpd_category_values.txt gets the same checks, with no fallback to metadata.yml", {
  expect_error(resolve(numeric(0), write_text(write_set(two), c("3", "10", "20")), 2), "has 3 values")
  for (bad in list("3, x", c("3", "12.5"), c("0", "5"), "# nothing here")) {
    expect_error(resolve(numeric(0), write_text(write_set(two), bad), 2), "positive integer")
  }
})

test_that("a run and a zip load use cpd_category_values.txt", {
  from <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  dir <- tempfile("shg_txt_")
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  file.copy(file.path(from, c("smok", "mort")), dir, recursive = TRUE)
  writeLines(c("4", "11", "21", "31", "41", "61"), file.path(dir, "smok", "cpd_category_values.txt"))
  shg <- new(SHGInterface)
  shg$input_data_folder <- dir
  shg$cpd_format <- "runs"
  out <- shg$runSimFromFixedValues(200, 0, 0, 1950)
  expect_equal(attr(out$cpd, "cpd_category_values"), c(4, 11, 21, 31, 41, 61))

  # the merged tree built from split zips keeps the file
  smok <- file.path(dir, "smok_root")
  mort <- file.path(dir, "mort_root")
  dir.create(file.path(smok, "params"), recursive = TRUE)
  dir.create(file.path(mort, "params"), recursive = TRUE)
  file.copy(file.path(from, "smok", c("initiation.csv", "cessation.csv", "cpd.csv")),
            file.path(smok, "params"))
  file.copy(file.path(from, "mort", "acm.csv"), file.path(mort, "params"))
  file.copy(file.path(dir, "smok", "cpd_category_values.txt"), smok)
  merged <- file.path(dir, "merged")
  SmokingHistoryGenerator:::.shg_materialize_engine_tree(smok, mort, merged)
  expect_true(file.exists(file.path(merged, "smok", "cpd_category_values.txt")))
})

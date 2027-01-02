# Fixes found in pre-release testing of 7.2.0

bundled <- function() system.file("extdata", "2018", package = "SmokingHistoryGenerator")

# A copy of the bundled inputs to edit.
input_copy <- function() {
  d <- tempfile()
  dir.create(file.path(d, "smok"), recursive = TRUE)
  dir.create(file.path(d, "mort"))
  file.copy(list.files(file.path(bundled(), "smok"), full.names = TRUE), file.path(d, "smok"))
  file.copy(list.files(file.path(bundled(), "mort"), full.names = TRUE), file.path(d, "mort"))
  d
}

run_folder <- function(d, n = 200) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- d
  shg$runSimFromFixedValues(n, 0, 0, 1950)
}

edit_line <- function(path, i, f) {
  lines <- readLines(path)
  lines[i] <- f(lines[i])
  writeLines(lines, path)
}

test_that("a short or blank-celled input row is an error, not a crash", {
  drop_last <- function(x) sub(",[^,]*$", "", x)
  blank_cell <- function(x) sub(",[^,]*(,[^,]*)$", ",\\1", x)
  for (file in c("smok/cpd.csv", "smok/initiation.csv", "smok/cessation.csv")) {
    for (damage in list(drop_last, blank_cell)) {
      d <- input_copy()
      edit_line(file.path(d, file), 20, damage)
      expect_error(suppressWarnings(run_folder(d)), info = file)
    }
  }
})

test_that("blank lines in input files are ignored", {
  d <- input_copy()
  for (file in c("smok/cpd.csv", "smok/initiation.csv", "smok/cessation.csv", "mort/acm.csv"))
    cat("\n", file = file.path(d, file), append = TRUE)
  expect_identical(run_folder(d), run_folder(bundled()))
})

test_that("useConfig() does not keep CPD values from an earlier setup", {
  from_metadata <- new(SHGInterface)
  config <- from_metadata$getConfig()
  shg <- new(SHGInterface)
  shg$cpd_category_values <- 1:6
  shg$useConfig(config)
  expect_length(shg$cpd_category_values, 0)
})

test_that("large seeds and counts survive a YAML round trip", {
  path <- tempfile(fileext = ".yml")
  shg_write_config_yaml(list(seeds = 123456789012, individuals = 12345678), path)
  back <- yaml::read_yaml(path)
  expect_equal(as.numeric(back$seeds), 123456789012, tolerance = 0)
  expect_equal(as.numeric(back$individuals), 12345678, tolerance = 0)
})

test_that("getReproConfig() records the CPD values the run used", {
  shg <- new(SHGInterface)
  shg$runSimFromFixedValues(100, 0, 0, 1950)
  expect_equal(as.numeric(shg$getReproConfig()$cpd_category_values), c(3, 10, 20, 30, 40, 60))
})

test_that("a rebuilt local zip gets a new cache key", {
  zip <- tempfile(fileext = ".zip")
  writeLines("one", zip)
  first <- SmokingHistoryGenerator:::.shg_url_cache_key(zip)
  expect_identical(SmokingHistoryGenerator:::.shg_url_cache_key(zip), first)
  writeLines("rebuilt, longer", zip)
  expect_false(SmokingHistoryGenerator:::.shg_url_cache_key(zip) == first)
})

test_that("many CPD categories load", {
  d <- input_copy()
  cpd <- read.csv(file.path(d, "smok/cpd.csv"))
  share <- as.data.frame(matrix(rowSums(cpd[, paste0("CAT", 1:6)]) / 80, nrow(cpd), 80))
  names(share) <- paste0("CAT", 1:80)
  write.csv(cbind(cpd[, 1:5], share), file.path(d, "smok/cpd.csv"), row.names = FALSE, quote = FALSE)
  mort <- read.csv(file.path(d, "mort/acm.csv"))
  smokers <- mort[rep("CS_CAT6", 80)]
  names(smokers) <- paste0("CS_CAT", 1:80)
  write.csv(cbind(mort[, c("RACE", "SEX", "YOB", "AGE", "NS")], smokers), file.path(d, "mort/acm.csv"),
            row.names = FALSE, quote = FALSE)
  shg <- new(SHGInterface)
  shg$input_data_folder <- d
  shg$cpd_category_values <- 1:80
  expect_equal(nrow(shg$runSimFromFixedValues(200, 0, 0, 1950)), 200)
})

test_that("CPD helpers report shorthand metadata and keep NA", {
  expect_identical(shg_cpd_to_cigarettes(NA, c(3, 10, 20)), NA_real_)
  d <- input_copy()
  writeLines("cpd_categories: {1: 3, 2: 10, 3: 20, 4: 30, 5: 40, 6: 60}", file.path(d, "smok/metadata.yml"))
  expect_error(run_folder(d), "needs a 'value' entry")
})

test_that("more segments than people is not a division by zero", {
  shg <- new(SHGInterface)
  shg$number_of_segments <- 8
  expect_equal(nrow(shg$runSimFromFixedValues(3, 0, 0, 1950)), 3)
})

test_that("setting a params source without loading it warns", {
  shg <- new(SHGInterface)
  shg$smok_params_source <- "not-loaded.zip"
  expect_warning(shg$runSimFromFixedValues(100, 0, 0, 1950), "do not load anything")
})

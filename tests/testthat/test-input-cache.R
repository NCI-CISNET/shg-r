# Input tables are kept between calls on one SHGInterface and reloaded when a file changes.

cache_run <- function(shg, n = 2000) {
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, 1950))
  out
}

test_that("cached tables give the same results and follow changes to the input files", {
  src <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  dir <- file.path(tempfile("shg_cache_"), "2018")
  dir.create(file.path(dir, "smok"), recursive = TRUE)
  dir.create(file.path(dir, "mort"))
  for (f in c("smok/initiation.csv", "smok/cessation.csv", "smok/cpd.csv",
              "smok/metadata.yml", "mort/acm.csv", "mort/ocm-excl-lung-cancer.csv")) {
    file.copy(file.path(src, f), file.path(dir, f))
  }
  on.exit(unlink(dirname(dir), recursive = TRUE), add = TRUE)

  shg <- new(SHGInterface)
  shg$input_data_folder <- dir
  shg$mortality_filename <- "mort/ocm-excl-lung-cancer.csv"
  ocm <- cache_run(shg)
  expect_identical(cache_run(shg), ocm)

  shg$mortality_filename <- "mort/acm.csv"
  acm <- cache_run(shg)
  expect_false(identical(acm$age_at_death, ocm$age_at_death))

  shg$mortality_filename <- "mort/ocm-excl-lung-cancer.csv"
  expect_identical(cache_run(shg), ocm)

  # Overwrite the file in place: the next call must read the new contents.
  file.copy(file.path(dir, "mort/acm.csv"), file.path(dir, "mort/ocm-excl-lung-cancer.csv"),
            overwrite = TRUE)
  expect_identical(cache_run(shg), acm)
})

test_that("get_data_shape follows a change of input folder", {
  shg <- new(SHGInterface)
  shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  a <- shg$get_data_shape()
  expect_identical(shg$get_data_shape(), a)
  shg$input_data_folder <- file.path(tempdir(), "no-such-shg-folder")
  expect_error(suppressWarnings(shg$get_data_shape()))
})

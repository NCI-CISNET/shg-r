# Per-person streams sample each event by inverse CDF (one uniform per event); legacy shared
# streams draw once per year. Both sample the same distributions, so with large samples their
# summaries must agree within sampling error. Fixed seeds keep the test deterministic.

icdf_run <- function(legacy, seed, yob, n = 40000, cessation_year = 0) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
  shg$rng_strategy <- "RngStream"
  shg$legacy_rng_streams <- legacy
  shg$rngstream_seed <- rep(seed, 6)
  shg$num_threads <- -1
  shg$number_of_segments <- if (legacy) 1 else -1
  shg$immediate_cessation_year <- cessation_year
  shg$cpd_format <- "runs"
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, yob))
  out
}

# z-score for a difference in means between two independent samples (0 when neither varies)
icdf_z <- function(x, y) {
  se <- sqrt(var(x) / length(x) + var(y) / length(y))
  if (se == 0) return(if (mean(x) == mean(y)) 0 else Inf)
  (mean(x) - mean(y)) / se
}

icdf_summaries <- function(res) {
  p <- res$people
  ever <- p$smoking_initiation_age != -999
  quit <- ever & p$smoking_cessation_age != -999
  died <- p$age_at_death != -999
  long <- shg_join_cpd_runs(res, "years", keep_never_smokers = FALSE)
  list(
    ever = as.numeric(ever),
    init_age = p$smoking_initiation_age[ever],
    quit = as.numeric(quit[ever]),
    cess_age = p$smoking_cessation_age[quit],
    death_age = p$age_at_death[died],
    death_age_never = p$age_at_death[died & !ever],
    # One value per smoker: a smoker's years are strongly correlated, so years are not independent.
    avg_cpd = as.numeric(tapply(long$cigarettes_per_day, long$person, mean)),
    runs = as.numeric(table(factor(res$cpd$person, levels = which(ever))))
  )
}

test_that("inverse-CDF sampling matches one-draw-per-year sampling in distribution", {
  skip_on_cran()
  for (case in list(list(yob = 1950, ics = 0), list(yob = 2010, ics = 0), list(yob = 1950, ics = 2000))) {
    a <- icdf_summaries(icdf_run(TRUE, 11, case$yob, cessation_year = case$ics))
    b <- icdf_summaries(icdf_run(FALSE, 22, case$yob, cessation_year = case$ics))
    for (nm in names(a)) {
      if (length(a[[nm]]) < 30 || length(b[[nm]]) < 30) next
      z <- icdf_z(a[[nm]], b[[nm]])
      expect_lt(abs(z), 4, label = sprintf("cohort %d, ics %d, %s: |z| = %.2f", case$yob, case$ics, nm, abs(z)))
    }
    # Whole distributions of initiation and death ages, not just means.
    ks_init <- suppressWarnings(stats::ks.test(a$init_age, b$init_age)$p.value)
    ks_death <- suppressWarnings(stats::ks.test(a$death_age, b$death_age)$p.value)
    expect_gt(ks_init, 1e-3, label = sprintf("cohort %d initiation-age KS p", case$yob))
    expect_gt(ks_death, 1e-3, label = sprintf("cohort %d death-age KS p", case$yob))
  }
})

test_that("an immediate-cessation scenario leaves earlier events unchanged", {
  skip_on_cran()
  # Immediate cessation in 2000 acts from 1999 on. Each event has its own uniform, so anyone who
  # started before 1999 keeps their initiation age, and anyone who quit before 1999 keeps their
  # cessation age.
  base <- icdf_run(FALSE, 5, 1950, n = 3000)$people
  scen <- icdf_run(FALSE, 5, 1950, n = 3000, cessation_year = 2000)$people
  started_before <- base$smoking_initiation_age == -999 | 1950 + base$smoking_initiation_age < 1999
  expect_identical(scen$smoking_initiation_age[started_before], base$smoking_initiation_age[started_before])
  quit_before <- base$smoking_cessation_age != -999 & 1950 + base$smoking_cessation_age < 1999
  expect_gt(sum(quit_before), 100)
  expect_identical(scen$smoking_cessation_age[quit_before], base$smoking_cessation_age[quit_before])
})

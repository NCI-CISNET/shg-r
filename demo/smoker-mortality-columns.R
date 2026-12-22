# Smoker mortality columns: what engine 6.9.0 changed, shown on real runs
#
# Run with:
#   demo("smoker-mortality-columns", package = "SmokingHistoryGenerator")
#
# The mortality file has a never-smoker column (NS) and one current-smoker column per CPD
# category (CS_CAT1 = 3/day ... CS_CAT6 = 60/day). Engine 6.8.0 and earlier used CS_CAT1, one
# year of age too late, for every smoker. Now (the modelers' options 1b and 2a):
#   1b. Current smokers: the column of the CPD category nearest their average CPD.
#   2a. Former smokers: the Burns excess-risk blend uses the column of their category in
#       the last year before quitting.
# Both are read at the person's age. legacy_mortality_lookup = TRUE restores the old lookup.
#
# The demo shows:
#   1. the column each of a few smokers gets;
#   2. proof by experiment: set one cell of the mortality file to certain death and see
#      exactly who dies (per-person random streams keep everyone else's draws unchanged);
#   3. the effect on age at death.

library(SmokingHistoryGenerator)

cpd_values <- c(3, 10, 20, 30, 40, 60)
yob <- 1950
n <- 100000

# A private copy of the bundled inputs, so the demo can edit the mortality file.
inputs <- tempfile("shg-mortality-demo-")
dir.create(inputs)
file.copy(file.path(system.file("extdata", "2018", package = "SmokingHistoryGenerator"),
                    c("smok", "mort")), inputs, recursive = TRUE)
acm_path <- file.path(inputs, "mort", "acm.csv")
acm <- read.csv(acm_path)
write_acm <- function(x) write.csv(x, acm_path, row.names = FALSE, quote = FALSE)
write_acm(acm)

run <- function(legacy = FALSE) {
  shg <- new(SHGInterface)
  shg$input_data_folder <- inputs
  shg$legacy_mortality_lookup <- legacy
  shg$cpd_format <- "runs"
  out <- NULL
  utils::capture.output(out <- shg$runSimFromFixedValues(n, 0, 0, yob))
  out
}

# The categories the rules pick, computed in R from the CPD runs:
#   avg_cat:  nearest the average CPD over the smoking ages (halfway goes to the higher one)
#   last_cat: category at the age before quitting (initiation age if they quit that year)
categories <- function(res) {
  runs <- res$cpd
  people <- res$people
  len <- runs$end_age - runs$start_age + 1
  avg <- rep(NA_real_, nrow(people))
  s <- rowsum(cpd_values[runs$cpd_category] * len, runs$person)
  w <- rowsum(len, runs$person)
  avg[as.integer(rownames(s))] <- s[, 1] / w[, 1]
  dist <- abs(outer(avg, cpd_values, "-"))
  avg_cat <- ifelse(is.na(avg), NA, 7 - max.col(-dist[, 6:1], ties.method = "first"))
  last_age <- pmax(people$smoking_cessation_age - 1, people$smoking_initiation_age)
  hit <- runs$start_age <= last_age[runs$person] & runs$end_age >= last_age[runs$person] &
    people$smoking_cessation_age[runs$person] >= 0
  last_cat <- rep(NA_integer_, nrow(people))
  last_cat[runs$person[hit]] <- runs$cpd_category[hit]
  data.frame(avg_cpd = round(avg, 1), current_column = ifelse(is.na(avg_cat), NA, paste0("CS_CAT", avg_cat)),
             former_column = ifelse(is.na(last_cat), NA, paste0("CS_CAT", last_cat)),
             avg_cat = avg_cat, last_cat = last_cat)
}

status_at <- function(people, a) {
  init <- people$smoking_initiation_age
  cess <- people$smoking_cessation_age
  ifelse(init < 0 | init > a, "never", ifelse(cess < 0 | a < cess, "current", "former"))
}
alive_at <- function(people, a) people$age_at_death == -999 | people$age_at_death >= a

base <- run()
cats <- categories(base)

cat("\n== 1. Which column each smoker gets ==\n\n")
show <- which(base$people$smoking_cessation_age > 0)[1:5]
for (p in show) {
  r <- base$cpd[base$cpd$person == p, ]
  cat(sprintf("Person %d: starts at %d, quits at %d. CPD: %s\n", p,
              base$people$smoking_initiation_age[p], base$people$smoking_cessation_age[p],
              paste(sprintf("%d-%d at %g/day", r$start_age, r$end_age, cpd_values[r$cpd_category]),
                    collapse = ", ")))
  cat(sprintf("   average %.1f/day -> current-smoker years use %s; former-smoker years blend %s\n",
              cats$avg_cpd[p], cats$current_column[p], cats$former_column[p]))
}
cat("   (6.8.0 and earlier: CS_CAT1 at age + 1 for all of them)\n")

cat("\n== 2. Proof by experiment: certain death in one cell at age 50 ==\n\n")
age <- 50
people <- base$people
status <- status_at(people, age)
alive <- alive_at(people, age)
rows <- list()
for (k in 1:6) {
  edited <- acm
  edited[edited$YOB == yob & edited$AGE == age, paste0("CS_CAT", k)] <- 1
  write_acm(edited)
  res <- run()
  changed <- res$people$age_at_death != people$age_at_death
  expected_current <- alive & status == "current" & cats$avg_cat %in% k
  rows[[k]] <- data.frame(
    column = paste0("CS_CAT", k),
    current_smokers_in_category = sum(expected_current),
    of_them_died_at_50 = sum(res$people$age_at_death[expected_current] == age),
    other_current_changed = sum(changed & status == "current" & !expected_current),
    former_changed = sum(changed & status == "former"),
    former_changed_other_category = sum(changed & status == "former" & !(cats$last_cat %in% k)),
    never_smokers_changed = sum(changed & status == "never")
  )
}
write_acm(acm)
print(do.call(rbind, rows), row.names = FALSE)
cat("
Reading the table: with CS_CATk set to certain death at age 50, every current smoker alive
at 50 whose average-CPD category is k dies at exactly 50 (not 49: the age is right), and
no other current smoker changes. Former smokers change only if their last category before
quitting is k (the blend raises their risk but not to certainty). Never smokers never change.
")

cat("\nSame experiment with legacy_mortality_lookup = TRUE:\n")
base_old <- run(legacy = TRUE)
edited <- acm
edited[edited$YOB == yob, paste0("CS_CAT", 2:6)] <- 1
write_acm(edited)
cat(sprintf("  CS_CAT2 to CS_CAT6 set to certain death at every age: %d deaths change (never read)\n",
            sum(run(legacy = TRUE)$people$age_at_death != base_old$people$age_at_death)))
edited <- acm
edited[edited$YOB == yob & edited$AGE == age, "CS_CAT1"] <- 1
write_acm(edited)
old_res <- run(legacy = TRUE)
cur49 <- alive_at(base_old$people, age - 1) & status_at(base_old$people, age - 1) == "current"
cat(sprintf("  CS_CAT1 at age 50 set to certain death: %d of %d current smokers alive at 49 die at 49\n",
            sum(old_res$people$age_at_death[cur49] == age - 1), sum(cur49)))
write_acm(acm)

cat("\n== 3. Effect on age at death (bundled inputs, men born", yob, ") ==\n\n")
mean_death <- function(res, who) {
  d <- res$people$age_at_death[who]
  round(mean(d[d >= 0]), 2)
}
smoker_cat <- ifelse(is.na(cats$avg_cat), "never smoked", paste0(cpd_values[cats$avg_cat], "/day"))
groups <- c("never smoked", paste0(cpd_values, "/day"))
effect <- data.frame(
  average_cpd_category = groups,
  people = sapply(groups, function(g) sum(smoker_cat == g)),
  mean_age_at_death_old = sapply(groups, function(g) mean_death(base_old, smoker_cat == g)),
  mean_age_at_death_new = sapply(groups, function(g) mean_death(base, smoker_cat == g))
)
effect$change <- effect$mean_age_at_death_new - effect$mean_age_at_death_old
print(effect, row.names = FALSE)
cat("
Never smokers are unchanged. Smokers in higher CPD categories now die earlier; 3/day smokers
change slightly the other way (their own column, read at their age instead of age + 1).
")

unlink(inputs, recursive = TRUE)

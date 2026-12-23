# Smoker mortality columns: what engine 6.9.0 changed, shown on real runs
#
# Run with:
#   demo("smoker-mortality-columns", package = "SmokingHistoryGenerator")
#
# The mortality file has a never-smoker column (NS) and one current-smoker column per CPD
# category (CS_CAT1 = 3/day ... CS_CAT6 = 60/day). Engine 6.8.0 and earlier used CS_CAT1, one
# year of age too late, for every smoker, whatever they smoked. Now:
#   - each year a current smoker's risk comes from the column of their CPD category that
#     year;
#   - a former smoker's Burns excess-risk blend uses the column of their category in the
#     last year they smoked, so their risk continues from where it was when they quit;
#   - both are read at the person's age.
# legacy_mortality_lookup = TRUE restores the old lookup.
#
# The demo shows:
#   1. the column each of a few smokers gets, year by year;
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

# CPD category of each person at an age (one per person, or one for all); NA if none.
category_at <- function(res, age) {
  runs <- res$cpd
  age <- rep_len(age, nrow(res$people))
  hit <- runs$start_age <= age[runs$person] & runs$end_age >= age[runs$person]
  out <- rep(NA_integer_, nrow(res$people))
  out[runs$person[hit]] <- runs$cpd_category[hit]
  out
}
# Category in the last year smoked (age before quitting, or initiation age if they quit then).
last_category <- function(res) {
  p <- res$people
  out <- category_at(res, pmax(p$smoking_cessation_age - 1, p$smoking_initiation_age))
  out[p$smoking_cessation_age < 0] <- NA
  out
}
status_at <- function(people, a) {
  init <- people$smoking_initiation_age
  cess <- people$smoking_cessation_age
  ifelse(init < 0 | init > a, "never", ifelse(cess < 0 | a < cess, "current", "former"))
}
alive_at <- function(people, a) people$age_at_death == -999 | people$age_at_death >= a

base <- run()
people <- base$people
last_cat <- last_category(base)

cat("\n== 1. Which column each smoker gets ==\n\n")
show <- which(people$smoking_cessation_age > 0)[1:5]
for (p in show) {
  r <- base$cpd[base$cpd$person == p, ]
  cess <- people$smoking_cessation_age[p]
  years <- sprintf("ages %d-%d at %g/day -> CS_CAT%d", r$start_age, pmin(r$end_age, cess - 1),
                   cpd_values[r$cpd_category], r$cpd_category)
  years <- years[r$start_age <= max(cess - 1, people$smoking_initiation_age[p])]
  cat(sprintf("Person %d, quits at %d:\n   while smoking: %s\n", p, cess, paste(years, collapse = "; ")))
  cat(sprintf("   after quitting: blend with CS_CAT%d (the last year smoked)\n", last_cat[p]))
}
cat("   (6.8.0 and earlier: CS_CAT1 at age + 1 for all of them, in every year)\n")

cat("\n== 2. Proof by experiment: certain death in one cell at age 50 ==\n\n")
age <- 50
cat_now <- category_at(base, age)
status <- status_at(people, age)
alive <- alive_at(people, age)
quit_now <- alive & people$smoking_cessation_age == age
rows <- list()
for (k in 1:6) {
  edited <- acm
  edited[edited$YOB == yob & edited$AGE == age, paste0("CS_CAT", k)] <- 1
  write_acm(edited)
  res <- run()
  changed <- res$people$age_at_death != people$age_at_death
  died_now <- res$people$age_at_death == age
  smoking_k <- alive & status == "current" & cat_now %in% k
  quitting_k <- quit_now & last_cat %in% k
  rows[[k]] <- data.frame(
    column = paste0("CS_CAT", k),
    smoking_at_k_at_50 = sum(smoking_k),
    of_them_died_at_50 = sum(died_now[smoking_k]),
    quit_at_50_last_k = sum(quitting_k),
    of_them_died_at_50_ = sum(died_now[quitting_k]),
    other_smokers_changed = sum(changed & status == "current" & !smoking_k),
    former_changed_other_category = sum(changed & status == "former" & !(last_cat %in% k)),
    never_smokers_changed = sum(changed & status == "never")
  )
}
write_acm(acm)
print(do.call(rbind, rows), row.names = FALSE)
cat("
Reading the table: with CS_CATk set to certain death at age 50, every smoker alive at 50
whose CPD category that year is k dies at exactly 50 (not 49: the age is right), and no
other current smoker changes. People who quit at 50 whose last smoking year was at category
k also die at 50: in the quit year the former-smoker risk equals that column, so risk
continues from the smoking years. Never smokers never change.
")

cat("\nSame experiment with legacy_mortality_lookup = TRUE (the old bug):\n")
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
runs <- base$cpd
len <- runs$end_age - runs$start_age + 1
avg <- rep(NA_real_, nrow(people))
s <- rowsum(cpd_values[runs$cpd_category] * len, runs$person)
w <- rowsum(len, runs$person)
avg[as.integer(rownames(s))] <- s[, 1] / w[, 1]
nearest <- max.col(-abs(outer(ifelse(is.na(avg), 0, avg), cpd_values, "-")), ties.method = "first")
group <- ifelse(is.na(avg), "never smoked", paste0(cpd_values[nearest], "/day"))
groups <- c("never smoked", paste0(cpd_values, "/day"))
mean_death <- function(res, who) {
  d <- res$people$age_at_death[who]
  round(mean(d[d >= 0]), 2)
}
effect <- data.frame(
  average_cpd = groups,
  people = sapply(groups, function(g) sum(group == g)),
  mean_age_at_death_old = sapply(groups, function(g) mean_death(base_old, group == g)),
  mean_age_at_death_new = sapply(groups, function(g) mean_death(base, group == g))
)
effect$change <- effect$mean_age_at_death_new - effect$mean_age_at_death_old
print(effect, row.names = FALSE)
cat("
Never smokers are unchanged. Heavier smokers now die earlier; 3/day smokers change slightly
the other way (their own column, read at their age instead of age + 1).
")

unlink(inputs, recursive = TRUE)

# Stored golden results were recorded when CPD was output as cigarettes per day, in a
# `cigarettes_per_day` string column ("20, 20, 10"). CPD is now output as category indexes
# in `cpd_category` ("3, 3, 2"). Converting the stored goldens, rather than regenerating
# them, checks that only the CPD representation changed, not the simulated results.
golden_cpd_as_index <- function(df) {
  if (!"cigarettes_per_day" %in% names(df)) return(df)
  values <- c(3, 10, 20, 30, 40, 60)
  index <- vapply(strsplit(df$cigarettes_per_day, ", ", fixed = TRUE),
                  function(v) paste(match(as.numeric(v), values), collapse = ", "), "")
  names(df)[names(df) == "cigarettes_per_day"] <- "cpd_category"
  df$cpd_category <- index
  df
}

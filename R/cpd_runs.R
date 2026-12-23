#' Expand CPD runs to one row per person-year
#'
#' With \code{cpd_format = "runs"}, simulations return \code{list(people, cpd)}. In
#' \code{cpd}, each row is a run: consecutive ages one person spent in one CPD
#' category. This helper expands the runs into one row per person and age.
#'
#' CPD categories 1 to 6 stand for 3, 10, 20, 30, 40 and 60 cigarettes per day:
#' the values the \code{"sparse"} and \code{"legacy"} formats report.
#'
#' @param x The \code{list(people, cpd)} result of a simulation run with
#'   \code{cpd_format = "runs"}, or its \code{cpd} data frame.
#' @return A \code{data.frame} with one row per person and smoking year, ordered by
#'   person then age, and columns \code{person} (row number in \code{people}),
#'   \code{age}, \code{cpd_category} (1 to 6) and \code{cigarettes_per_day} (3, 10,
#'   20, 30, 40 or 60). Never smokers have no rows.
#' @examples
#' shg <- new(SHGInterface)
#' shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
#' shg$cpd_format <- "runs"
#' sim <- shg$runSimFromFixedValues(200, 0, 0, 1950)
#' head(sim$cpd)
#' head(shg_expand_cpd_runs(sim))
#' @export
shg_expand_cpd_runs <- function(x) {
  runs <- if (is.data.frame(x)) x else x[["cpd"]]
  need <- c("person", "start_age", "end_age", "cpd_category")
  if (!is.data.frame(runs) || !all(need %in% names(runs)))
    stop("'x' must be a cpd_format = \"runs\" result or its 'cpd' data frame ",
         "(columns person, start_age, end_age, cpd_category).", call. = FALSE)
  n <- runs$end_age - runs$start_age + 1
  idx <- rep(seq_len(nrow(runs)), n)
  category <- runs$cpd_category[idx]
  data.frame(
    person = runs$person[idx],
    age = runs$start_age[idx] + sequence(n) - 1L,
    cpd_category = category,
    cigarettes_per_day = c(3, 10, 20, 30, 40, 60)[category]
  )
}

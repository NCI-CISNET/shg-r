# Cigarettes per day for CPD categories 1 to 6.
.shg_cpd_category_values <- c(3, 10, 20, 30, 40, 60)

.shg_check_cpd_runs <- function(runs) {
  need <- c("person", "start_age", "end_age", "cpd_category")
  if (!is.data.frame(runs) || !all(need %in% names(runs)))
    stop("'x' must be a cpd_format = \"runs\" result or its 'cpd' data frame ",
         "(columns person, start_age, end_age, cpd_category).", call. = FALSE)
  runs
}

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
  runs <- .shg_check_cpd_runs(if (is.data.frame(x)) x else x[["cpd"]])
  n <- runs$end_age - runs$start_age + 1
  idx <- rep(seq_len(nrow(runs)), n)
  category <- runs$cpd_category[idx]
  data.frame(
    person = runs$person[idx],
    age = runs$start_age[idx] + sequence(n) - 1L,
    cpd_category = category,
    cigarettes_per_day = .shg_cpd_category_values[category]
  )
}

#' Join CPD runs to the people they belong to
#'
#' With \code{cpd_format = "runs"}, simulations return \code{list(people, cpd)}: person
#' results and CPD runs in two data frames. This helper puts them back together in one
#' data frame, ready to analyse or write with \code{write.csv()}.
#'
#' @param x The \code{list(people, cpd)} result of a simulation run with
#'   \code{cpd_format = "runs"}.
#' @param shape The layout of the result:
#'   \describe{
#'     \item{\code{"runs"}}{One row per run: the person's columns followed by
#'       \code{start_age}, \code{end_age} (inclusive), \code{cpd_category} and
#'       \code{cigarettes_per_day}.}
#'     \item{\code{"years"}}{One row per person and smoking age: the person's columns
#'       followed by \code{age}, \code{cpd_category} and \code{cigarettes_per_day}.}
#'     \item{\code{"sparse"}}{One row per person, as \code{cpd_format = "sparse"} returns:
#'       \code{people} plus a \code{cigarettes_per_day} string with one value per smoking
#'       age, \code{""} for never smokers.}
#'   }
#' @param keep_never_smokers For \code{"runs"} and \code{"years"}: if \code{TRUE}
#'   (default), people with no CPD runs get one row with \code{NA} in the CPD columns, so
#'   everyone appears. If \code{FALSE}, they are left out. Ignored for \code{"sparse"}.
#' @return A \code{data.frame}. For \code{"runs"} and \code{"years"}, the first column is
#'   \code{person} (row number in \code{x$people}), followed by the columns of
#'   \code{x$people} and the CPD columns described under \code{shape}; rows are ordered by
#'   person, then age. For \code{"sparse"}, \code{x$people} with a \code{cigarettes_per_day}
#'   character column, identical to what \code{cpd_format = "sparse"} returns for the
#'   same run.
#' @seealso \code{\link{shg_expand_cpd_runs}} for the CPD runs alone, one row per age.
#' @examples
#' shg <- new(SHGInterface)
#' shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
#' shg$cpd_format <- "runs"
#' sim <- shg$runSimFromFixedValues(200, 0, 0, 1950)
#' head(shg_join_cpd_runs(sim))
#' head(shg_join_cpd_runs(sim, "years", keep_never_smokers = FALSE))
#' \donttest{
#' write.csv(shg_join_cpd_runs(sim), file.path(tempdir(), "histories.csv"), row.names = FALSE)
#' }
#' @export
shg_join_cpd_runs <- function(x, shape = c("runs", "years", "sparse"), keep_never_smokers = TRUE) {
  shape <- match.arg(shape)
  if (!is.list(x) || is.data.frame(x) || !is.data.frame(x[["people"]]))
    stop("'x' must be the list(people, cpd) result of a cpd_format = \"runs\" simulation.",
         call. = FALSE)
  people <- x[["people"]]
  runs <- .shg_check_cpd_runs(x[["cpd"]])
  n <- nrow(people)
  if (length(runs$person) && (min(runs$person) < 1 || max(runs$person) > n))
    stop("'x$cpd$person' must be row numbers in 'x$people'.", call. = FALSE)
  ord <- order(runs$person, runs$start_age, method = "radix")
  if (is.unsorted(ord)) runs <- runs[ord, , drop = FALSE]

  if (shape == "sparse") {
    people$cigarettes_per_day <- .shg_cpd_sparse_strings(runs, n)
    return(people)
  }

  if (shape == "runs") {
    who <- runs$person
    cpd <- list(start_age = runs$start_age, end_age = runs$end_age,
                cpd_category = runs$cpd_category,
                cigarettes_per_day = .shg_cpd_category_values[runs$cpd_category])
  } else {
    long <- shg_expand_cpd_runs(runs)
    who <- long$person
    cpd <- as.list(long[c("age", "cpd_category", "cigarettes_per_day")])
  }
  row <- seq_along(who)
  if (keep_never_smokers) {
    never <- which(tabulate(who, n) == 0)
    all_who <- c(who, never)
    o <- order(all_who, method = "radix")
    who <- all_who[o]
    row <- c(row, rep(NA_integer_, length(never)))[o]
  }
  list2DF(c(list(person = who), lapply(people, `[`, who), lapply(cpd, `[`, row)))
}

# One "sparse" CPD string per person from runs sorted by person and start age: the
# cigarettes per day for each smoking age, separated by ", ". Many people share the same
# runs, so each distinct string (and each distinct prefix of one) is built only once.
.shg_cpd_sparse_strings <- function(runs, n) {
  out <- character(n)
  if (!nrow(runs)) return(out)
  len <- runs$end_age - runs$start_age + 1
  piece_key <- runs$cpd_category * 1000 + len
  pieces <- unique(piece_key)
  piece_id <- match(piece_key, pieces)
  piece_str <- strrep(paste0(.shg_cpd_category_values[pieces %/% 1000], ", "), pieces %% 1000)
  # node[i]: index in strs of person i's string so far (1 is the empty string).
  strs <- ""
  node <- rep(1, n)
  k <- sequence(rle(runs$person)$lengths)
  for (j in seq_len(max(k))) {
    w <- k == j
    p <- runs$person[w]
    pair <- node[p] * length(pieces) + piece_id[w]
    u <- unique(pair)
    prev <- (u - 1) %/% length(pieces)
    strs <- c(strs, paste0(strs[prev], piece_str[u - prev * length(pieces)]))
    node[p] <- length(strs) - length(u) + match(pair, u)
  }
  done <- nzchar(strs)
  strs[done] <- substr(strs[done], 1, nchar(strs[done]) - 2)
  strs[node]
}

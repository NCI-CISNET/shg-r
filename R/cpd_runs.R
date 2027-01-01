.shg_check_cpd_runs <- function(runs) {
  need <- c("person", "start_age", "end_age", "cpd_category")
  if (!is.data.frame(runs) || !all(need %in% names(runs)))
    stop("'x' must be a cpd_format = \"runs\" result or its 'cpd' data frame ",
         "(columns person, start_age, end_age, cpd_category).", call. = FALSE)
  runs
}

#' Cigarettes per day for CPD category indexes
#'
#' With \code{cpd_format = "runs"}, CPD is reported as category indexes (1, 2, ...): the
#' columns of the CPD input file. This maps each index to cigarettes per day, the values
#' the \code{"sparse"} and \code{"legacy"} formats and file output report.
#'
#' @param category Integer vector of CPD category indexes (1, 2, ...). \code{NA} stays
#'   \code{NA}.
#' @param values Cigarettes per day for each category, in category order. The default
#'   is for the 6 categories of the bundled inputs. A \code{cpd_format = "runs"} result
#'   carries the values the simulation used (the simulator's \code{cpd_category_values})
#'   as the \code{"cpd_category_values"} attribute of its \code{cpd} data frame.
#' @return A numeric vector the length of \code{category}: cigarettes per day for each
#'   index.
#' @examples
#' shg_cpd_to_cigarettes(c(1, 3, 6), values = c(3, 10, 20, 30, 40, 60))
#' shg_cpd_to_cigarettes(c(1, 2, 5), values = c(5, 15, 25, 35, 50))
#'
#' shg <- new(SHGInterface)
#' shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
#' shg$cpd_format <- "runs"
#' sim <- shg$runSimFromFixedValues(200, 0, 0, 1950)
#' sim$cpd$cigarettes_per_day <-
#'   shg_cpd_to_cigarettes(sim$cpd$cpd_category, attr(sim$cpd, "cpd_category_values"))
#' head(sim$cpd)
#' @export
shg_cpd_to_cigarettes <- function(category, values) {
  if (missing(values) || !length(values) || !all(vapply(values, .shg_is_cpd_value, logical(1))))
    stop("'values' must give cigarettes per day (a positive integer) for each CPD category.",
         call. = FALSE)
  bad <- !is.na(category) & (category < 1 | category > length(values) | category != round(category))
  if (any(bad))
    stop("CPD category ", category[bad][1], " has no value: 'values' has ", length(values),
         " categories.", call. = FALSE)
  as.numeric(values[category])
}

#' Join CPD runs to the people they belong to
#'
#' With \code{cpd_format = "runs"}, simulations return \code{list(people, cpd)}: person
#' results and CPD runs (category indexes) in two data frames. This helper puts them back
#' together in one data frame with cigarettes per day, ready to analyse or write with
#' \code{write.csv()}.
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
#' @param values Cigarettes per day for each CPD category (see
#'   \code{\link{shg_cpd_to_cigarettes}}). By default, the values the simulation used,
#'   stored with \code{x$cpd}; required if they are missing there.
#' @return A \code{data.frame}. For \code{"runs"} and \code{"years"}, the first column is
#'   \code{person} (row number in \code{x$people}), followed by the columns of
#'   \code{x$people} and the CPD columns described under \code{shape}; rows are ordered by
#'   person, then age. For \code{"sparse"}, \code{x$people} with a \code{cigarettes_per_day}
#'   character column, identical to what \code{cpd_format = "sparse"} returns for the
#'   same run.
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
shg_join_cpd_runs <- function(x, shape = c("runs", "years", "sparse"), keep_never_smokers = TRUE,
                              values = NULL) {
  shape <- match.arg(shape)
  if (!is.list(x) || is.data.frame(x) || !is.data.frame(x[["people"]]))
    stop("'x' must be the list(people, cpd) result of a cpd_format = \"runs\" simulation.",
         call. = FALSE)
  people <- x[["people"]]
  runs <- .shg_check_cpd_runs(x[["cpd"]])
  if (is.null(values)) values <- attr(runs, "cpd_category_values")
  if (is.null(values))
    stop("Set 'values' to the cigarettes per day of each CPD category.", call. = FALSE)
  n <- nrow(people)
  if (length(runs$person) && (min(runs$person) < 1 || max(runs$person) > n))
    stop("'x$cpd$person' must be row numbers in 'x$people'.", call. = FALSE)
  ord <- order(runs$person, runs$start_age, method = "radix")
  if (is.unsorted(ord)) runs <- runs[ord, , drop = FALSE]
  cigs <- shg_cpd_to_cigarettes(runs$cpd_category, values)

  if (shape == "sparse") {
    people$cigarettes_per_day <- .shg_cpd_sparse_strings(runs, cigs, n)
    return(people)
  }

  if (shape == "runs") {
    who <- runs$person
    cpd <- list(start_age = runs$start_age, end_age = runs$end_age,
                cpd_category = runs$cpd_category, cigarettes_per_day = cigs)
  } else {
    len <- runs$end_age - runs$start_age + 1
    idx <- rep(seq_along(len), len)
    who <- runs$person[idx]
    cpd <- list(age = runs$start_age[idx] + sequence(len) - 1L,
                cpd_category = runs$cpd_category[idx], cigarettes_per_day = cigs[idx])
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

# One "sparse" CPD string per person from runs sorted by person and start age: cigarettes
# per day (cigs, one per run) for each smoking age, separated by ", ", as the engine writes
# them. Many people share the same runs, so each distinct string (and each distinct prefix
# of one) is built only once.
.shg_cpd_sparse_strings <- function(runs, cigs, n) {
  out <- character(n)
  if (!nrow(runs)) return(out)
  len <- runs$end_age - runs$start_age + 1
  piece_key <- runs$cpd_category * 1000 + len
  pieces <- unique(piece_key)
  first <- match(pieces, piece_key)
  piece_id <- match(piece_key, pieces)
  piece_str <- strrep(paste0(sprintf("%g", cigs[first]), ", "),
                      len[first])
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

# Cigarettes per day for each CPD category, resolved before each run (called from wrapper.cpp).

# There are no default values: they differ between countries and parameter sets.

.shg_is_cpd_value <- function(x) {
  is.numeric(x) && length(x) == 1L && is.finite(x) && x >= 1 && x == round(x)
}

# A file of the smoking parameter set (metadata.yml, cpd_category_values.txt): next to the CPD file,
# or (shg-params release layout, params/cpd.csv) one directory up.
.shg_cpd_sidecar_path <- function(cpd_path, name) {
  dir <- dirname(cpd_path)
  candidates <- file.path(c(dir, if (basename(dir) == "params") dirname(dir)), name)
  found <- candidates[file.exists(candidates)]
  if (length(found)) found[[1L]] else NULL
}

# Values from the cpd_categories block of metadata.yml, or NULL if there is none.
.shg_cpd_values_from_metadata <- function(path, n_categories) {
  categories <- yaml::yaml.load_file(path)[["cpd_categories"]]
  if (is.null(categories))
    return(NULL)
  expected <- as.character(seq_len(n_categories))
  if (length(categories) != n_categories || !setequal(names(categories), expected)) {
    stop("cpd_categories in ", path, " must list categories 1 to ", n_categories,
         ", one for each CPD column in the CPD file.", call. = FALSE)
  }
  vapply(expected, function(k) {
    category <- categories[[k]]
    bad <- function(problem) {
      stop("cpd_categories in ", path, ": category ", k, " ", problem, call. = FALSE)
    }
    if (!is.list(category))
      bad("needs a 'value' entry, for example {value: 10}.")
    value <- category[["value"]]
    if (!.shg_is_cpd_value(value))
      bad("needs a positive integer as its 'value'.")
    # min and max are optional (max: null for the open category) but must agree with value
    low <- category[["min"]]
    high <- category[["max"]]
    if (!is.null(low) && (!.shg_is_cpd_value(low) || low > value))
      bad("needs 'min' to be a positive integer no larger than 'value'.")
    if (!is.null(high) && (!.shg_is_cpd_value(high) || high < value))
      bad("needs 'max' to be null or a positive integer no smaller than 'value'.")
    as.numeric(value)
  }, numeric(1), USE.NAMES = FALSE)
}

# Values from cpd_category_values.txt: one per category, in category order, separated by new lines,
# spaces or commas. Text after "#" is a comment.
.shg_cpd_values_from_text <- function(path) {
  lines <- sub("#.*$", "", readLines(path, warn = FALSE, encoding = "UTF-8"))
  lines <- sub("^\ufeff", "", lines)
  fields <- unlist(strsplit(lines, "[[:space:],]+"))
  fields <- fields[nzchar(fields)]
  values <- suppressWarnings(as.numeric(fields))
  if (!length(values) || !all(vapply(values, .shg_is_cpd_value, logical(1)))) {
    stop(path, " must list one positive integer (cigarettes per day) for each CPD category.",
         call. = FALSE)
  }
  values
}

# Values from the files of the parameter set: cpd_category_values.txt if there is one, else the
# cpd_categories block of metadata.yml, else NULL. n_categories is NULL when the caller does
# not know it (the engine checks the count then).
.shg_cpd_values_from_files <- function(cpd_path, n_categories = NULL) {
  path <- .shg_cpd_sidecar_path(cpd_path, "cpd_category_values.txt")
  if (!is.null(path)) {
    values <- .shg_cpd_values_from_text(path)
    if (!is.null(n_categories) && length(values) != n_categories) {
      stop(path, " has ", length(values), " values, but the CPD file has ", n_categories,
           " categories.", call. = FALSE)
    }
    return(values)
  }
  path <- .shg_cpd_sidecar_path(cpd_path, "metadata.yml")
  if (is.null(path))
    return(NULL)
  if (is.null(n_categories))
    n_categories <- length(yaml::yaml.load_file(path)[["cpd_categories"]])
  if (!n_categories)
    return(NULL)
  .shg_cpd_values_from_metadata(path, n_categories)
}

.shg_cpd_missing_message <- function(categories = "the") {
  paste0("Cigarettes per day are not specified for ", categories, " CPD categories. ",
         "Set one integer per category in shg$cpd_category_values, or give them in the smoking ",
         "parameter set's cpd_category_values.txt or in the cpd_categories block of its metadata.yml ",
         "(see README, \"CPD categories\"). ",
         "For the US (NHIS) categories: shg$cpd_category_values <- c(3, 10, 20, 30, 40, 60). ",
         "Other parameter sets may differ.")
}

# LegacyRunWebVersion: the CPD file is named in the input file. The engine checks the number
# of values against that file, and reports problems with the input file itself.
.shg_web_cpd_values <- function(user_values, input_file) {
  if (length(user_values))
    return(as.numeric(user_values))
  lines <- if (file.exists(input_file)) readLines(input_file, warn = FALSE) else character()
  cpd_line <- grep("^\\s*CPD_DATA\\s*=", lines, value = TRUE)
  if (!length(cpd_line))
    return(numeric(0))
  cpd_path <- trimws(sub("^[^=]*=", "", cpd_line[[1L]]))
  if (!file.exists(cpd_path))
    return(numeric(0))
  values <- .shg_cpd_values_from_files(cpd_path)
  if (is.null(values))
    stop(.shg_cpd_missing_message(), call. = FALSE)
  values
}

# cpd_category_values set by the user, else cpd_category_values.txt, else metadata.yml. Anything
# else stops the run.
.shg_resolve_cpd_values <- function(user_values, cpd_path, n_categories) {
  if (length(user_values)) {
    if (length(user_values) != n_categories) {
      stop("cpd_category_values has ", length(user_values), " values, but the CPD file has ",
           n_categories, " categories.", call. = FALSE)
    }
    if (!all(vapply(user_values, .shg_is_cpd_value, logical(1))))
      stop("cpd_category_values must be positive integers (cigarettes per day).", call. = FALSE)
    return(as.numeric(user_values))
  }
  values <- .shg_cpd_values_from_files(cpd_path, n_categories)
  if (!is.null(values))
    return(values)
  stop(.shg_cpd_missing_message(paste("the", n_categories)), call. = FALSE)
}

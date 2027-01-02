# Cigarettes per day for each CPD category, resolved before each run (called from wrapper.cpp).

# There are no default values: they differ between countries and parameter sets.

.shg_is_cpd_value <- function(x) {
  is.numeric(x) && length(x) == 1L && is.finite(x) && x >= 1 && x == round(x)
}

# metadata.yml of the smoking parameter set: next to the CPD file, or (shg-params release
# layout, params/cpd.csv) one directory up.
.shg_cpd_metadata_path <- function(cpd_path) {
  dir <- dirname(cpd_path)
  candidates <- file.path(c(dir, if (basename(dir) == "params") dirname(dir)), "metadata.yml")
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

.shg_cpd_missing_message <- function(categories = "the") {
  paste0("Cigarettes per day are not specified for ", categories, " CPD categories. ",
         "Set one integer per category in shg$cpd_category_values, or add a cpd_categories block ",
         "to the smoking parameter set's metadata.yml (see README, \"CPD categories\"). ",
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
  path <- .shg_cpd_metadata_path(cpd_path)
  categories <- if (!is.null(path)) yaml::yaml.load_file(path)[["cpd_categories"]]
  if (is.null(categories))
    stop(.shg_cpd_missing_message(), call. = FALSE)
  .shg_cpd_values_from_metadata(path, length(categories))
}

# cpd_category_values set by the user, else metadata.yml. Anything else stops the run.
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
  path <- .shg_cpd_metadata_path(cpd_path)
  if (!is.null(path)) {
    values <- .shg_cpd_values_from_metadata(path, n_categories)
    if (!is.null(values))
      return(values)
  }
  stop(.shg_cpd_missing_message(paste("the", n_categories)), call. = FALSE)
}

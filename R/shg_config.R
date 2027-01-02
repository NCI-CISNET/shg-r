# Config bundle: portable YAML save/load, useConfig, and run-from-config.

#' @keywords internal
#' @noRd
.shg_merge_pkg_description <- function() {
  pd <- utils::packageDescription("SmokingHistoryGenerator")
  if (!is.list(pd)) {
    pd <- as.list(pd)
  }
  desc <- system.file("DESCRIPTION", package = "SmokingHistoryGenerator")
  pkg_root <- if (nzchar(desc)) dirname(desc) else ""
  syncf <- if (nzchar(pkg_root)) {
    file.path(pkg_root, "src", "shg-cli-info.txt")
  } else {
    ""
  }
  if (!nzchar(syncf) || !file.exists(syncf)) {
    instf <- system.file("shg-cli-info", package = "SmokingHistoryGenerator")
    if (nzchar(instf) && file.exists(instf)) {
      syncf <- instf
    } else {
      return(pd)
    }
  }
  y <- tryCatch(yaml::yaml.load_file(syncf), error = function(e) NULL)
  if (!is.list(y)) {
    return(pd)
  }
  cli <- y[["shg-cli"]]
  if (!is.list(cli)) {
    return(pd)
  }
  tag <- cli[["MostRecentTag"]]
  if (!is.null(tag) && length(tag) >= 1L && nzchar(as.character(tag)[1])) {
    pd$SHGMostRecentTag <- as.character(tag)[1]
  }
  commit <- cli[["CommitHash"]]
  if (!is.null(commit) && length(commit) >= 1L && nzchar(as.character(commit)[1])) {
    pd$SHGCommitHash <- as.character(commit)[1]
  }
  srch <- cli[["SrcHash"]]
  if (!is.null(srch) && length(srch) >= 1L && nzchar(as.character(srch)[1])) {
    pd$SHGsrcHash <- as.character(srch)[1]
  }
  pd
}


#' @keywords internal
#' @noRd
.shg_build_run_info <- function(core_version = NA_character_) {
  pd <- .shg_merge_pkg_description()

  si <- Sys.info()
  cores <- tryCatch(
    as.integer(parallel::detectCores(TRUE)),
    error = function(e) NA_integer_
  )

  remote_fields <- c("RemoteType", "RemotePkgRef", "RemoteRepo", "RemoteUsername", "RemoteRef", "RemoteSha")
  prov <- list()
  for (nm in remote_fields) {
    v <- pd[[nm]]
    if (!is.null(v) && length(v) >= 1L && !is.na(v[1]))
      prov[[tolower(nm)]] <- as.character(v[1])
  }
  package_url <- pd$URL
  if (!is.null(package_url) && length(package_url) >= 1L)
    package_url <- as.character(package_url)[1]
  else
    package_url <- NA_character_

  list(
    executed_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S", tz = "UTC"),
    host_platform = list(
      sysname = unname(si[["sysname"]]),
      release = unname(si[["release"]]),
      version = unname(si[["version"]]),
      machine = unname(si[["machine"]]),
      cpu_cores_detected = cores,
      r_version = R.version$version.string,
      r_platform = R.version$platform,
      os_type = .Platform$OS.type
    ),
    software_versions = list(
      shg_core_version = core_version,
      r_package_version = if (!is.null(pd$Version)) {
        as.character(pd$Version)[1]
      } else {
        as.character(utils::packageVersion("SmokingHistoryGenerator"))
      },
      shg_engine_tag = if (!is.null(pd$SHGMostRecentTag)) as.character(pd$SHGMostRecentTag)[1] else NA_character_,
      shg_commit_hash = if (!is.null(pd$SHGCommitHash)) as.character(pd$SHGCommitHash)[1] else NA_character_,
      shg_src_hash = if (!is.null(pd$SHGsrcHash)) as.character(pd$SHGsrcHash)[1] else NA_character_
    ),
    package_provenance = c(
      list(package_url = package_url),
      prov
    )
  )
}


#' @keywords internal
#' @noRd
.shg_raw_md5 <- function(x) {
  tf <- tempfile()
  on.exit(unlink(tf), add = TRUE)
  writeBin(x, tf)
  unname(tools::md5sum(tf))
}


#' @keywords internal
#' @noRd
.shg_repro_engine_for_digest <- function(repro) {
  keys <- c(
    "config_version", "rng_strategy", "legacy_rng_streams", "legacy_mortality_lookup", "cpd_category_values",
    "number_of_segments", "seeds",
    "repeat", "race", "sex", "cohort_year", "immediate_cessation_year",
    "smok_params_source", "mort_params_source", "mort_params_type"
  )
  out <- vector("list", length(keys))
  names(out) <- keys
  for (k in keys) {
    out[[k]] <- repro[[k]]
  }
  out
}


#' @keywords internal
#' @noRd
.shg_mean_sd_omit_sentinel <- function(x, sentinel = -999) {
  x <- suppressWarnings(as.numeric(x))
  ok <- is.finite(x) & x != sentinel
  if (!any(ok))
    return(list(mean = NA_real_, sd = NA_real_, n_obs = 0L))
  xx <- x[ok]
  list(
    mean = mean(xx),
    sd = if (length(xx) > 1L) stats::sd(xx) else NA_real_,
    n_obs = as.integer(length(xx))
  )
}


#' @keywords internal
#' @noRd
.shg_mode_int_most_common <- function(x) {
  if (!length(x))
    return(NA_integer_)
  xi <- suppressWarnings(as.integer(round(as.numeric(x))))
  ok <- is.finite(xi)
  if (any(ok)) {
    xi <- xi[ok]
    if (!length(xi))
      return(NA_integer_)
    tb <- sort(table(xi), decreasing = TRUE)
    return(as.integer(names(tb)[1L]))
  }
  tb <- sort(table(as.character(x)), decreasing = TRUE)
  if (!length(tb))
    return(NA_integer_)
  as.integer(round(suppressWarnings(as.numeric(names(tb)[1L]))))
}


#' @keywords internal
#' @noRd
.shg_results_summary_for_repro <- function(df) {
  if (!is.data.frame(df) || nrow(df) < 1L)
    return(list(n_rows = if (is.data.frame(df)) nrow(df) else 0L))
  n <- nrow(df)
  init <- if ("smoking_initiation_age" %in% names(df)) {
    suppressWarnings(as.numeric(df$smoking_initiation_age))
  } else {
    rep(NA_real_, n)
  }
  # Engine output: never smokers use initiation age -999 (integer), not NA.
  # NA can appear after CSV I/O, merges, or hand-built frames; such rows are
  # excluded from never_smokers, ever_smokers, and ever-only stats below.
  never <- !is.na(init) & init == -999
  ever <- !is.na(init) & init != -999
  n_never <- as.integer(sum(never, na.rm = TRUE))
  n_ever <- as.integer(sum(ever, na.rm = TRUE))

  cpd_mode <- NA_integer_
  if ("cigarettes_per_day" %in% names(df) && n_ever > 0L) {
    cpd_mode <- .shg_mode_int_most_common(df$cigarettes_per_day[ever])
  }

  out <- list(
    n_rows = n,
    never_smokers = list(
      count = n_never,
      fraction = if (n > 0L) n_never / n else NA_real_
    ),
    ever_smokers = list(
      cpd_mode = cpd_mode,
      count = n_ever,
      fraction = if (n > 0L) n_ever / n else NA_real_
    )
  )

  if ("age_at_death" %in% names(df)) {
    out$age_at_death <- list(
      never_smokers = .shg_mean_sd_omit_sentinel(df$age_at_death[never]),
      ever_smokers = .shg_mean_sd_omit_sentinel(df$age_at_death[ever])
    )
  }

  if ("smoking_initiation_age" %in% names(df))
    out$smoking_initiation_age <- .shg_mean_sd_omit_sentinel(df$smoking_initiation_age[ever])
  if ("smoking_cessation_age" %in% names(df))
    out$smoking_cessation_age <- .shg_mean_sd_omit_sentinel(df$smoking_cessation_age[ever])

  out
}


#' @keywords internal
#' @noRd
.shg_enrich_repro_config <- function(repro, results) {
  people <- .shg_people_frame(results)
  if (!is.list(repro) || is.null(people))
    return(repro)
  eng <- .shg_repro_engine_for_digest(repro)
  sess <- paste0(R.version$version.string, "\n", R.version$platform)
  repro$repro_digest <- .shg_raw_md5(
    serialize(list(engine = eng, r_session = sess), NULL, xdr = TRUE, version = 2L)
  )
  repro$results <- list(
    content_md5 = .shg_raw_md5(
      serialize(results, NULL, xdr = TRUE, version = 2L)
    ),
    summary = .shg_results_summary_for_repro(people)
  )
  repro
}


# The per-person data frame of a simulation result: the result itself, or its
# `people` element when cpd_format = "runs" returned list(people, cpd). NULL otherwise.
#' @keywords internal
#' @noRd
.shg_people_frame <- function(results) {
  if (is.data.frame(results))
    return(results)
  if (is.list(results) && is.data.frame(results[["people"]]))
    return(results[["people"]])
  NULL
}


#' @keywords internal
#' @noRd
.shg_package_repro_identity <- function(core_version = NA_character_, minimal = FALSE) {
  pd <- .shg_merge_pkg_description()

  r_package_version <- if (!is.null(pd$Version)) {
    as.character(pd$Version)[1]
  } else {
    as.character(utils::packageVersion("SmokingHistoryGenerator"))
  }
  if (isTRUE(minimal))
    return(list(r_package_version = r_package_version))

  pkg_root <- system.file(package = "SmokingHistoryGenerator")
  package_rds <- file.path(pkg_root, "Meta", "package.rds")
  install_fingerprint_md5 <- tryCatch({
    if (!file.exists(package_rds))
      NA_character_
    else
      as.character(unname(tools::md5sum(package_rds)[1]))
  }, error = function(e) NA_character_)

  remote_type <- if (!is.null(pd$RemoteType) && length(pd$RemoteType) >= 1L) {
    tolower(as.character(pd$RemoteType)[1])
  } else {
    NA_character_
  }
  source_type <- if (!is.na(remote_type) && nzchar(remote_type)) {
    paste0("remote:", remote_type)
  } else if (!is.null(pd$Repository) && length(pd$Repository) >= 1L && nzchar(as.character(pd$Repository)[1])) {
    paste0("repository:", as.character(pd$Repository)[1])
  } else {
    "local_or_unknown"
  }

  source_locator <- NA_character_
  if (!is.na(remote_type) && remote_type == "local") {
    if (!is.null(pd$RemotePkgRef) && length(pd$RemotePkgRef) >= 1L && nzchar(as.character(pd$RemotePkgRef)[1])) {
      source_locator <- as.character(pd$RemotePkgRef)[1]
    } else {
      source_locator <- find.package("SmokingHistoryGenerator")
    }
  } else if (!is.null(pd$RemoteRepo) && !is.null(pd$RemoteUsername) &&
             length(pd$RemoteRepo) >= 1L && length(pd$RemoteUsername) >= 1L &&
             nzchar(as.character(pd$RemoteRepo)[1]) && nzchar(as.character(pd$RemoteUsername)[1])) {
    ref <- if (!is.null(pd$RemoteRef) && length(pd$RemoteRef) >= 1L && nzchar(as.character(pd$RemoteRef)[1])) {
      as.character(pd$RemoteRef)[1]
    } else if (!is.null(pd$RemoteSha) && length(pd$RemoteSha) >= 1L && nzchar(as.character(pd$RemoteSha)[1])) {
      as.character(pd$RemoteSha)[1]
    } else {
      "HEAD"
    }
    source_locator <- paste0(
      "https://github.com/",
      as.character(pd$RemoteUsername)[1],
      "/",
      as.character(pd$RemoteRepo)[1],
      "@",
      ref
    )
  } else if (!is.null(pd$Repository) && length(pd$Repository) >= 1L && nzchar(as.character(pd$Repository)[1])) {
    source_locator <- as.character(pd$Repository)[1]
  } else {
    source_locator <- find.package("SmokingHistoryGenerator")
  }

  list(
    shg_core_version = core_version,
    r_package_version = r_package_version,
    shg_engine_tag = if (!is.null(pd$SHGMostRecentTag)) as.character(pd$SHGMostRecentTag)[1] else NA_character_,
    shg_commit_hash = if (!is.null(pd$SHGCommitHash)) as.character(pd$SHGCommitHash)[1] else NA_character_,
    shg_src_hash = if (!is.null(pd$SHGsrcHash)) as.character(pd$SHGsrcHash)[1] else NA_character_,
    source_type = source_type,
    source_locator = source_locator,
    install_fingerprint_md5 = install_fingerprint_md5
  )
}

#' @keywords internal
#' @noRd
.shg_warn_if_repro_mismatch <- function(expected_repro) {
  if (!is.list(expected_repro) || length(expected_repro) == 0L)
    return(invisible(FALSE))

  core_version <- expected_repro$shg_core_version
  if (is.null(core_version) || length(core_version) < 1L || is.na(core_version[1]))
    core_version <- NA_character_
  else
    core_version <- as.character(core_version[1])
  current_full <- .shg_package_repro_identity(core_version = core_version, minimal = FALSE)
  current_ver <- .shg_package_repro_identity(minimal = TRUE)$r_package_version

  has_md5 <- !is.null(expected_repro$install_fingerprint_md5) &&
    length(expected_repro$install_fingerprint_md5) == 1L &&
    !is.na(expected_repro$install_fingerprint_md5) &&
    nzchar(expected_repro$install_fingerprint_md5)

  if (isTRUE(has_md5)) {
    same_md5 <- identical(
      as.character(expected_repro$install_fingerprint_md5)[1],
      as.character(current_full$install_fingerprint_md5)[1]
    )
    if (!isTRUE(same_md5)) {
      warning(
        "Config package fingerprint differs from current installation. ",
        "Expected install_fingerprint_md5=", expected_repro$install_fingerprint_md5,
        ", current=", current_full$install_fingerprint_md5, ". ",
        "Reproducibility may differ if package source/build is not identical.",
        call. = FALSE
      )
      return(invisible(TRUE))
    }
    return(invisible(FALSE))
  }

  ev_ver <- expected_repro$r_package_version
  if (!is.null(ev_ver) && length(ev_ver) >= 1L && !is.na(ev_ver[1])) {
    if (!identical(as.character(ev_ver[1]), as.character(current_ver))) {
      warning(
        "Config r_package_version (", ev_ver, ") differs from current (", current_ver, "). ",
        "Reproducibility may differ if the R package build is not identical.",
        call. = FALSE
      )
      return(invisible(TRUE))
    }
    return(invisible(FALSE))
  }

  key_fields <- c(
    "shg_core_version", "shg_engine_tag", "shg_commit_hash", "shg_src_hash",
    "source_locator"
  )
  diffs <- character(0)
  for (k in key_fields) {
    ev <- expected_repro[[k]]
    cv <- current_full[[k]]
    if (!is.null(ev) && length(ev) >= 1L && !is.na(ev[1])) {
      if (is.null(cv) || length(cv) < 1L || is.na(cv[1]) || !identical(as.character(ev[1]), as.character(cv[1]))) {
        diffs <- c(diffs, k)
      }
    }
  }

  if (length(diffs)) {
    warning(
      "Config package identity differs from current installation (fields: ",
      paste(diffs, collapse = ", "), "). ",
      "Reproducibility may differ if package source/build is not identical.",
      call. = FALSE
    )
    return(invisible(TRUE))
  }
  invisible(FALSE)
}


#' Reset an SHG instance to factory defaults
#'
#' Restores the same engine fields as a freshly constructed
#' \code{\link{SHGInterface}} (package extdata paths, default RNG strategy,
#' auto segments/threads, cleared seeds and bundle provenance).
#'
#' @param shg An \code{SHGInterface} instance.
#' @return \code{shg}, invisibly.
#' @seealso \code{\link{shg_apply_config}}
#' @export
shg_reset_defaults <- function(shg) {
  shg$reset_to_factory_defaults()
  invisible(shg)
}


#' Apply a sparse or complete configuration (defaults first, then overlay)
#'
#' Resets the instance with \code{\link{shg_reset_defaults}}, then applies
#' \code{config}. When \code{smok_params_source} and \code{mort_params_source} are
#' set, derived table paths are stripped and parameters are restored via
#' \code{\link{shg_load_params}} (same idea as \code{\link{shg_load_config}}).
#' Otherwise settings are applied with
#' \code{shg$useConfig()} only; explicit \code{input_data_folder} / per-table
#' filenames in \code{config} are preserved.
#'
#' @param shg An \code{SHGInterface} instance.
#' @param config Named list (may be empty).
#' @return \code{shg}, invisibly.
#' @seealso \code{\link{shg_reset_defaults}}, \code{\link{shg_load_config}}
#' @export
shg_apply_config <- function(shg, config = list()) {
  if (!is.list(config))
    stop("'config' must be a list.", call. = FALSE)
  cfg <- if (length(config) == 0L) list() else .shg_normalize_config_list(config)
  # Unversioned lists are treated as the current format; only an explicit
  # config_version 1.0 (pre-CRN) defaults legacy_rng_streams to TRUE; 1.0 and 1.1
  # default legacy_mortality_lookup to TRUE.
  if (length(cfg) > 0L && is.null(cfg$config_version))
    cfg[["config_version"]] <- "1.2"
  repro_meta <- cfg$package_repro
  cfg$package_repro <- NULL
  .shg_reject_removed_config_keys(cfg)
  strip_paths <- .shg_config_has_param_sources(cfg)
  .shg_reset_then_apply_config_list(shg, cfg, repro_meta, strip_derived_paths = strip_paths)
  invisible(shg)
}


#' Write a configuration list to YAML
#'
#' Strips audit-only keys when present, then drops redundant input paths when
#' \code{smok_params_source} and \code{mort_params_source} are set (same idea as
#' portable save). Sparse lists serialize as-is (minimal keys only).
#'
#' Parameter provenance and table paths are grouped under a \code{params} mapping
#' when present (\code{smok_params_source}, \code{mort_params_source},
#' \code{mort_params_type}, and/or \code{input_data_folder} with per-table filenames).
#' \code{\link{shg_load_config}} and \code{\link{shg_apply_config}} accept nested or flat keys.
#'
#' For full portable fixed-cohort bundles, \code{config} should include both
#' parameter sources and complete \code{repeat}, \code{race},
#' \code{sex}, \code{cohort_year} (see \code{\link{shg_save_config}}).
#'
#' @param config Named list (\code{original_config}, \code{repro_config}, or any intent list).
#' @param path Output file path.
#' @return \code{path}, invisibly.
#' @export
shg_write_config_yaml <- function(config, path) {
  if (!is.character(path) || length(path) != 1L || !nzchar(path[1]))
    stop("'path' must be a single non-empty file path.", call. = FALSE)
  if (!is.list(config))
    stop("'config' must be a list.", call. = FALSE)
  path <- enc2utf8(path[1])
  cfg <- .shg_sanitize_config_for_yaml(config)
  cfg <- .shg_normalize_for_yaml_write(cfg)
  cfg <- .shg_rename_repeat_to_individuals(cfg)
  # 17 significant digits: the default of 8 rounds large seeds, so a replay would differ
  yaml::write_yaml(cfg, path, precision = 17)
  invisible(path)
}


.shg_audit_field_names <- function() {
  c(
    "run_info", "original_config", "repro_config",
    "executed_at", "host_platform", "software_versions", "package_provenance",
    "rng_state_fingerprint", "package_version", "package_source",
    "r_version", "platform", "memory_usage"
  )
}


.shg_param_keys_under_params <- function() {
  c(
    "smok_params_source", "mort_params_source", "mort_params_type",
    "input_data_folder", "initiation_filename", "cessation_filename",
    "mortality_filename", "cpd_filename"
  )
}


.shg_reject_removed_config_keys <- function(cfg) {
  if (!is.null(cfg$params_bundle_source) && length(cfg$params_bundle_source) == 1L &&
      !is.na(cfg$params_bundle_source) && nzchar(trimws(as.character(cfg$params_bundle_source)[1]))) {
    stop(
      "params_bundle_source was removed; use smok_params_source and mort_params_source ",
      "(separate shg-params smoking and mortality zips).",
      call. = FALSE
    )
  }
  if (!is.null(cfg$params_mortality) && length(cfg$params_mortality) == 1L &&
      !is.na(cfg$params_mortality) && nzchar(trimws(as.character(cfg$params_mortality)[1]))) {
    stop(
      "params_mortality was renamed to mort_params_type.",
      call. = FALSE
    )
  }
  invisible(TRUE)
}


.shg_config_scalar_char <- function(x) {
  if (is.null(x) || length(x) != 1L)
    return("")
  s <- trimws(as.character(x)[1])
  if (is.na(s) || !nzchar(s))
    return("")
  s
}


.shg_parse_mort_params_type <- function(cfg) {
  raw <- cfg$mort_params_type
  if (is.null(raw) || length(raw) != 1L || is.na(raw[1]) ||
      !nzchar(trimws(as.character(raw)[1]))) {
    return("acm")
  }
  match.arg(trimws(as.character(raw)[1]), c("acm", "ocm"))
}


.shg_config_has_param_sources <- function(cfg) {
  nzchar(.shg_config_scalar_char(cfg$smok_params_source)) &&
    nzchar(.shg_config_scalar_char(cfg$mort_params_source))
}


.shg_value_empty <- function(v) {
  if (is.null(v) || length(v) == 0L)
    return(TRUE)
  if (is.list(v) && length(v) == 0L)
    return(TRUE)
  x1 <- v[[1L]]
  if (is.na(x1))
    return(TRUE)
  if (is.character(x1) && !nzchar(trimws(as.character(x1))))
    return(TRUE)
  FALSE
}


.shg_unnest_params_subtree <- function(x) {
  sub <- x$params
  if (is.null(sub) || !is.list(sub) || length(sub) == 0L)
    return(x)
  known <- .shg_param_keys_under_params()
  for (n in intersect(names(sub), known)) {
    if (!.shg_value_empty(x[[n]]))
      next
    x[[n]] <- sub[[n]]
  }
  x$params <- NULL
  x
}


.shg_lift_params_into_subtree <- function(cfg) {
  if (!is.null(cfg$params) && is.list(cfg$params))
    return(cfg)
  pk <- .shg_param_keys_under_params()
  hit <- intersect(names(cfg), pk)
  if (length(hit) == 0L)
    return(cfg)
  hit <- hit[!vapply(hit, function(n) .shg_value_empty(cfg[[n]]), NA)]
  if (length(hit) == 0L)
    return(cfg)
  sub <- cfg[hit]
  cfg <- cfg[!names(cfg) %in% hit]
  cfg$params <- sub
  cfg
}


.shg_sanitize_config_for_yaml <- function(cfg) {
  drop <- .shg_audit_field_names()
  out <- cfg[!names(cfg) %in% drop]
  if (is.data.frame(out[["results"]]))
    out[["results"]] <- NULL
  out
}


.shg_normalize_for_yaml_write <- function(cfg) {
  drop_always <- c(
    "timestamp", "output_file",
    "rng_state_fingerprint", "package_version", "package_source",
    "r_version", "platform", "memory_usage"
  )
  out <- cfg[!names(cfg) %in% drop_always]

  has_bundle <- .shg_config_has_param_sources(out)
  if (isTRUE(has_bundle)) {
    path_drop <- c(
      "input_data_folder", "initiation_filename", "cessation_filename",
      "mortality_filename", "cpd_filename"
    )
    out <- out[!names(out) %in% path_drop]
  }
  out <- .shg_rename_repeat_to_individuals(out)
  out <- .shg_format_integer_scalars_for_yaml(out)
  out <- .shg_format_individuals_for_yaml(out)
  out <- .shg_lift_params_into_subtree(out)
  .shg_reorder_config_fields(out)
}


.shg_rename_repeat_to_individuals <- function(cfg) {
  if (!is.null(cfg[["repeat"]]) && is.null(cfg[["individuals"]]))
    cfg[["individuals"]] <- cfg[["repeat"]]
  if (!is.null(cfg[["N"]]) && is.null(cfg[["individuals"]]))
    cfg[["individuals"]] <- cfg[["N"]]
  cfg[["repeat"]] <- NULL
  cfg[["N"]] <- NULL
  cfg
}


.shg_format_individuals_for_yaml <- function(cfg) {
  n <- cfg[["individuals"]]
  if (is.null(n) || length(n) != 1L)
    return(cfg)
  n_num <- suppressWarnings(as.numeric(n))
  if (!is.finite(n_num))
    return(cfg)
  # For larger runs, store count in compact scientific notation for readability.
  if (abs(n_num) >= 1e5) {
    s <- format(n_num, scientific = TRUE, trim = TRUE, digits = 15)
    s <- tolower(s)
    s <- sub("e\\+0*", "e", s)
    s <- sub("e-0*", "e-", s)
    cfg[["individuals"]] <- s
  }
  cfg
}


.shg_format_integer_scalars_for_yaml <- function(cfg) {
  int_fields <- c(
    "individuals", "race", "sex", "cohort_year",
    "immediate_cessation_year", "number_of_segments", "num_threads"
  )
  for (nm in int_fields) {
    v <- cfg[[nm]]
    if (is.null(v) || length(v) != 1L || is.character(v) || is.list(v))
      next
    vv <- suppressWarnings(as.numeric(v[[1]]))
    if (!is.finite(vv))
      next
    if (abs(vv - round(vv)) < 1e-9)
      cfg[[nm]] <- as.integer(round(vv))
  }
  cfg
}


.shg_reorder_config_fields <- function(cfg) {
  preferred <- c(
    "config_version", "rng_strategy", "legacy_rng_streams", "legacy_mortality_lookup", "cpd_category_values",
    "individuals",
    "race", "sex", "cohort_year", "immediate_cessation_year",
    "number_of_segments", "num_threads", "seeds",
    "params",
    "smok_params_source", "mort_params_source", "mort_params_type",
    "input_data_folder", "initiation_filename", "cessation_filename",
    "mortality_filename", "cpd_filename",
    "package_repro",
    "results",
    "repro_digest"
  )
  front <- preferred[preferred %in% names(cfg)]
  tail <- setdiff(names(cfg), front)
  cfg[c(front, tail)]
}


#' Build a config list suitable for inspection or advanced serialization
#'
#' Returns \code{shg$getConfig()}: engine fields, provenance, and run metadata
#' when available (e.g. after \code{\link{runSimFromFixedValues}}).
#'
#' @param shg An \code{SHGInterface} instance.
#' @return A plain list (see \code{\link{shg_save_config}} for portable YAML).
#' @seealso \code{\link{shg_save_config}}, \code{\link{shg_load_config}}, \code{\link{shg_run}}
#' @export
shg_config_bundle <- function(shg) {
  shg$getConfig()
}


#' Save a portable reproducibility config as YAML
#'
#' Writes a YAML file containing \code{smok_params_source}, \code{mort_params_source},
#' \code{mort_params_type}, engine settings (RNG, seeds, effective segment count),
#' fixed-run parameters (\code{repeat}, \code{race}, \code{sex}, \code{cohort_year}),
#' and \code{immediate_cessation_year}. Omits derived paths so the bundle stays
#' portable; those paths are restored by \code{\link{shg_load_params}}.
#'
#' @details
#' \strong{Prefer the method form} \code{shg$save_config(path)} (same implementation).
#' The functional form \code{shg_save_config(shg, path)} is a convenience wrapper.
#'
#' Saving reads \code{shg$getReproConfig(debug = FALSE)} after your workflow. Portable
#' save is allowed only when the \strong{last completed simulation} on this instance
#' was \code{\link{runSimFromFixedValues}} — a subsequent \code{runSimFromDataFrame}
#' (population run) clears that until you run \code{runSimFromFixedValues} again.
#' Use \code{shg$last_completed_sim_was_fixed_cohort()} to test programmatically.
#'
#' The run scalars (\code{repeat}, \code{race}, \code{sex}, \code{cohort_year}) come
#' from that fixed cohort run. Engine fields (\code{number_of_segments},
#' \code{rng_strategy}, \code{seeds}) reflect \strong{effective} values from it when
#' you used defaults or auto settings for segments. Thread count is intentionally
#' omitted from the portable repro file (outcomes must not depend on it). Optional
#' \code{results} adds content hashes and compact numeric summaries for verification.
#' If \code{results} is omitted, the YAML has no \code{results} block and no
#' \code{repro_digest} (only engine and cohort fields for portability).
#'
#' If the last run was not a fixed cohort simulation, or fixed cohort metadata are
#' missing, saving fails with an error.
#'
#' @param shg An \code{SHGInterface} instance.
#' @param path Destination file path (usually \code{.yml} or \code{.yaml}).
#' @param quiet If \code{TRUE}, suppress the explanatory message printed on save.
#' @param results Optional simulation result (a \code{data.frame}, or the
#'   \code{list(people, cpd)} returned with \code{cpd_format = "runs"}); when supplied, the YAML
#'   includes a \code{results} block (\code{content_md5}, \code{summary}) and a single
#'   \code{repro_digest} (MD5 of engine settings plus R session string) for verification
#'   (see run bundles from \code{\link{shg_run}} with \code{attach_run_info = TRUE}).
#'   Summary uses \code{never_smokers} / \code{ever_smokers} with \code{count} and
#'   \code{fraction} (YAML reserves bare \code{n}); \code{ever_smokers$cpd_mode} is the
#'   most common rounded CPD among ever smokers. Mean/sd blocks use \code{n_obs}
#'   (finite values excluding \code{-999}). Initiation and cessation means are among
#'   ever smokers only; \code{age_at_death$ever_smokers} holds death-age stats (not the
#'   same list as top-level \code{ever_smokers}). \code{age_at_death} subgroup
#'   \code{n_obs} can be smaller if age is missing or sentinel for some individuals.
#'   The simulator encodes never smokers with \code{smoking_initiation_age == -999},
#'   not \code{NA}; \code{NA} initiation is excluded from \code{never_smokers},
#'   top-level \code{ever_smokers}, and those ever-only means.
#' @return \code{path}, invisibly.
#' @seealso \code{\link{shg_load_config}}, \code{\link{shg_run}}
#' @examples
#' shg <- new(SHGInterface)
#' shg$input_data_folder <- system.file("extdata", "2018", package = "SmokingHistoryGenerator")
#' shg$smok_params_source <- "example-smoking"
#' shg$mort_params_source <- "example-mortality"
#' shg$mort_params_type <- "acm"
#' sim <- shg$runSimFromFixedValues(500, 0, 0, 1950)
#' tf <- tempfile(fileext = ".yml")
#' shg_save_config(shg, tf, results = sim)
#' @export
shg_save_config <- function(shg, path, quiet = FALSE, results = NULL) {
  if (!isTRUE(shg$last_completed_sim_was_fixed_cohort())) {
    stop(
      "Cannot save portable config: the most recent completed simulation on this ",
      "instance must be runSimFromFixedValues(). If you ran runSimFromDataFrame() ",
      "(a population run) after your last fixed cohort run, run runSimFromFixedValues() ",
      "again before saving.",
      call. = FALSE
    )
  }
  cfg <- shg$getReproConfig(FALSE)
  if (!is.null(.shg_people_frame(results)))
    cfg <- .shg_enrich_repro_config(cfg, results)
  portable <- .shg_portable_config_list(cfg)
  shg_write_config_yaml(portable, path)
  if (!isTRUE(quiet)) {
    message(
      "Portable YAML saved: configuration reflects the last completed runSimFromFixedValues() ",
      "(repeat, race, sex, cohort year, and effective engine settings)."
    )
  }
  invisible(path)
}


#' Load engine state and parameters from a YAML config file
#'
#' Reads the YAML file, applies engine settings with \code{useConfig()}, then
#' restores parameter tables via \code{\link{shg_load_params}} when the cache is
#' missing or stale (using \code{smok_params_source}, \code{mort_params_source}, and
#' \code{mort_params_type} stored in the file).
#'
#' Private GitHub downloads use the \code{GITHUB_PAT} environment variable when
#' needed (same as \code{\link{shg_load_params}}).
#'
#' @param shg An \code{SHGInterface} instance.
#' @param path Path to a YAML file produced by \code{\link{shg_save_config}} or
#'   compatible hand-written YAML.
#' @return The parsed config list (same object to pass to \code{\link{shg_run}} /
#'   \code{runSim}). Return value is visible so you can assign:
#'   \code{config <- shg_load_config(shg, "my-run.yml")}.
#' @seealso \code{\link{shg_save_config}}, \code{\link{shg_run}}
#' @export
shg_load_config <- function(shg, path) {
  if (!is.character(path) || length(path) != 1 || is.na(path[1]) || !nzchar(path[1]))
    stop("'path' must be a single non-empty path to a YAML file.")
  path <- enc2utf8(path[1])
  if (!isTRUE(file.exists(path)))
    stop("YAML file not found: ", path)

  bundle <- yaml::read_yaml(path)
  if (!is.list(bundle) || length(bundle) == 0)
    stop("YAML did not parse to a non-empty mapping.")

  bundle <- .shg_normalize_config_list(bundle)
  .shg_apply_config_bundle(shg, bundle)
  bundle
}


#' Backwards-compatible alias for \code{shg_load_config}
#'
#' @rdname shg_load_config
#' @export
shg_use_config_bundle <- shg_load_config


#' Run a fixed cohort simulation from a config list
#'
#' \code{shg_run()} and \code{SHGInterface$runSim()} call the same implementation.
#' Validates required keys and calls \code{\link{runSimFromFixedValues}}.
#' If \code{repeat}, \code{individuals}, and \code{N} are all omitted,
#' \code{repeat} defaults to \code{1000L}.
#' If \code{config} is a single string, it is treated as a path and read with
#' \code{\link[yaml]{read_yaml}} (use after \code{\link{shg_load_config}} with the
#' returned list is preferred).
#'
#' @param shg An \code{SHGInterface} instance.
#' @param config Named list from \code{\link{shg_load_config}}, or a YAML path.
#' @param attach_run_info If \code{TRUE} (default), returns a run bundle list; set to
#'   \code{FALSE} to return only the simulation \code{data.frame}.
#' @return If \code{attach_run_info} is \code{FALSE}, the \code{data.frame} from
#'   \code{\link{runSimFromFixedValues}}. If \code{TRUE}, a list with four components:
#'   \describe{
#'     \item{results}{Simulation \code{data.frame} (see \code{\link{runSimFromFixedValues}}).}
#'     \item{original_config}{Intent list passed into the run (cohort scalars,
#'       \code{smok_params_source}, \code{mort_params_source}, \code{mort_params_type},
#'       engine options); for \code{runSim}/\code{shg_run}, the config list or parsed YAML.}
#'     \item{repro_config}{Effective post-run settings from \code{\link{getReproConfig}}
#'       (resolved segments/threads, RNG, paths, bundle provenance, cohort metadata).}
#'     \item{run_info}{Execution metadata (UTC time, host, R and package/engine versions;
#'       built by internal \code{.shg_build_run_info()}).}
#'   }
#' @seealso \code{\link{shg_load_config}}, \code{\link{shg_save_config}}
#' @export
shg_run <- function(shg, config, attach_run_info = TRUE) {
  .shg_run_sim(shg, config, attach_run_info)
}


# Called from SHGInterface$runSim in zzz.R
.shg_run_sim <- function(shg, config, attach_run_info = TRUE) {
  if (missing(config) || is.null(config))
    stop("'config' must be a list from shg_load_config() or yaml::read_yaml().")

  if (is.character(config) && length(config) == 1 && nzchar(config[1])) {
    cf <- config[1]
    if (!isTRUE(file.exists(cf)))
      stop("Config file not found: ", cf)
    config <- yaml::read_yaml(cf)
    config <- .shg_normalize_config_list(config)
  }

  if (!is.list(config))
    stop("'config' must be a list or a path to YAML.")

  .shg_reject_removed_config_keys(config)
  if (isTRUE(.shg_config_has_param_sources(config))) {
    shg_apply_config(shg, config)
  }

  original_config <- config
  if (!is.null(original_config[["mortality"]]) && is.null(original_config[["mort_params_type"]]))
    original_config[["mort_params_type"]] <- original_config[["mortality"]]
  original_config[["mortality"]] <- NULL

  if (is.null(config[["repeat"]]) && !is.null(config[["individuals"]]))
    config[["repeat"]] <- config[["individuals"]]
  if (is.null(config[["repeat"]]) && !is.null(config[["N"]]))
    config[["repeat"]] <- config[["N"]]
  if (is.null(config[["repeat"]]))
    config[["repeat"]] <- 1000L
  if (is.null(config[["race"]]))
    config[["race"]] <- 0L
  if (is.null(config[["sex"]]))
    config[["sex"]] <- 0L

  req <- c("repeat", "race", "sex", "cohort_year")
  miss <- character(0)
  for (f in req) {
    v <- config[[f]]
    if (is.null(v)) {
      miss <- c(miss, f)
      next
    }
    if (is.list(v))
      v <- unlist(v, use.names = FALSE)
    if (length(v) < 1 || is.na(v[1]))
      miss <- c(miss, f)
  }
  if (length(miss))
    stop("Config missing required run field(s): ", paste(miss, collapse = ", "))

  if (!is.null(config$immediate_cessation_year))
    shg$immediate_cessation_year <- as.integer(config$immediate_cessation_year)

  output_file <- config[["output_file"]]
  if (is.null(output_file) || length(output_file) != 1L || is.na(output_file[[1]]))
    output_file <- ""
  output_file <- as.character(output_file[[1]])

  # Windows: wrapper forbids disk output with multi-threaded defaults (num_threads != 1).
  # shg_run does not call shg_apply_config() unless param sources are set, so the
  # interface keeps num_threads=-1 unless we align here when num_threads was omitted.
  if (nzchar(output_file) && .Platform$OS.type == "windows" &&
      is.null(config[["num_threads"]])) {
    shg$num_threads <- 1L
  }

  shg$runSimFromFixedValues(
    as.integer(config[["repeat"]]),
    as.integer(config[["race"]]),
    as.integer(config[["sex"]]),
    as.integer(config[["cohort_year"]]),
    attach_run_info,
    original_config,
    output_file
  )
}


# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

.shg_apply_config_bundle <- function(shg, bundle) {
  repro_meta <- bundle$package_repro
  bundle$package_repro <- NULL
  .shg_reset_then_apply_config_list(shg, bundle, repro_meta, strip_derived_paths = TRUE)
}


#' @keywords internal
#' @noRd
.shg_reset_then_apply_config_list <- function(shg,
                                               cfg,
                                               repro_meta,
                                               strip_derived_paths) {
  .shg_reject_removed_config_keys(cfg)
  meta_mot <- .shg_parse_mort_params_type(cfg)
  smok_src <- .shg_config_scalar_char(cfg$smok_params_source)
  mort_src <- .shg_config_scalar_char(cfg$mort_params_source)
  has_sources <- nzchar(smok_src) && nzchar(mort_src)

  shg$reset_to_factory_defaults()

  if (has_sources) {
    shg$smok_params_source <- smok_src
    shg$mort_params_source <- mort_src
    shg$mort_params_type <- meta_mot
  }

  cfg_use <- cfg
  if (isTRUE(strip_derived_paths))
    cfg_use <- .shg_strip_derived_input_paths(cfg_use)
  cfg_use <- .shg_strip_bundle_for_useconfig(cfg_use)

  if (has_sources)
    shg$input_data_folder <- ""

  shg$useConfig(cfg_use)

  need <- !.shg_params_paths_exist(shg)

  if (has_sources) {
    combined <- .shg_params_combined_cache_path(smok_src, mort_src)
    if (need && !.shg_merged_cache_intact(combined, meta_mot)) {
      message(
        "Parameter cache or paths missing; re-loading bundles from:\n  ",
        smok_src, "\n  ", mort_src
      )
      if (dir.exists(combined))
        unlink(combined, recursive = TRUE)
    }
    shg_load_params(
      shg,
      smoking_url = smok_src,
      mortality_url = mort_src,
      mort_params_type = meta_mot
    )
  } else if (need) {
    warning(
      "Configured paths are missing on disk and no smok_params_source/mort_params_source ",
      "were saved; call shg_load_params() first, or save with shg$save_config() after ",
      "load_params().",
      call. = FALSE
    )
  }

  .shg_warn_if_repro_mismatch(repro_meta)
  invisible(TRUE)
}


.shg_strip_derived_input_paths <- function(bundle) {
  drop <- c(
    "input_data_folder", "initiation_filename", "cessation_filename",
    "mortality_filename", "cpd_filename"
  )
  i <- names(bundle) %in% drop
  bundle[!i]
}


.shg_strip_bundle_for_useconfig <- function(bundle) {
  drop <- c(
    "smok_params_source", "mort_params_source", "mort_params_type", "mortality",
    "N", "individuals",
    "package_repro",
    "rng_state_fingerprint", "package_version", "package_source",
    "r_version", "platform", "memory_usage",
    "results", "repro_digest",
    "results_content_md5", "results_summary", "repro_engine_md5", "r_session_md5"
  )
  i <- names(bundle) %in% drop
  bundle[!i]
}


.shg_portable_config_list <- function(cfg) {
  if (is.null(cfg[["repeat"]]) && !is.null(cfg[["individuals"]]))
    cfg[["repeat"]] <- cfg[["individuals"]]
  if (is.null(cfg[["repeat"]]) && !is.null(cfg[["N"]]))
    cfg[["repeat"]] <- cfg[["N"]]

  drop <- c(
    "input_data_folder", "initiation_filename", "cessation_filename",
    "mortality_filename", "cpd_filename", "timestamp", "output_file",
    "rng_state_fingerprint", "package_version", "package_source",
    "r_version", "platform", "memory_usage"
  )
  out <- cfg[!names(cfg) %in% drop]

  smok <- out$smok_params_source
  mort <- out$mort_params_source
  if (is.null(smok) || length(smok) != 1 || is.na(smok) || !nzchar(trimws(as.character(smok)))) {
    stop(
      "Cannot save portable config: smok_params_source is missing or NA. ",
      "Call shg_load_params() (or shg$load_params()) first.",
      call. = FALSE
    )
  }
  if (is.null(mort) || length(mort) != 1 || is.na(mort) || !nzchar(trimws(as.character(mort)))) {
    stop(
      "Cannot save portable config: mort_params_source is missing or NA. ",
      "Call shg_load_params() (or shg$load_params()) first.",
      call. = FALSE
    )
  }

  req_run <- c("repeat", "race", "sex", "cohort_year")
  na_run <- character(0)
  for (nm in req_run) {
    v <- out[[nm]]
    if (is.null(v) || length(v) != 1 || is.na(v))
      na_run <- c(na_run, nm)
  }
  if (length(na_run)) {
    stop(
      "Cannot save portable config: no complete fixed cohort run is recorded on this instance ",
      "(missing or NA: ", paste(na_run, collapse = ", "), "). ",
      "Call runSimFromFixedValues() once before save_config(); the YAML stores that run's ",
      "repeat/race/sex/cohort_year and effective engine settings (segments, RNG, seeds) ",
      "from after that simulation."
    )
  }

  out <- .shg_rename_repeat_to_individuals(out)
  out <- .shg_format_individuals_for_yaml(out)
  .shg_reorder_config_fields(out)
}


.shg_normalize_config_list <- function(x) {
  if (!is.list(x))
    stop("Config must be a list from YAML.")
  if (is.null(names(x)) || any(names(x) == ""))
    stop("YAML root must be a named mapping (key/value pairs).")

  x <- .shg_unnest_params_subtree(x)

  if (!is.null(x$results_content_md5) || !is.null(x$results_summary)) {
    if (is.null(x$results) || !is.list(x$results))
      x$results <- list()
    if (!is.null(x$results_content_md5) && is.null(x$results$content_md5))
      x$results$content_md5 <- x$results_content_md5
    if (!is.null(x$results_summary) && is.null(x$results$summary))
      x$results$summary <- x$results_summary
    x$results_content_md5 <- NULL
    x$results_summary <- NULL
  }
  x$repro_engine_md5 <- NULL
  x$r_session_md5 <- NULL

  if (is.null(x[["repeat"]]) && !is.null(x[["individuals"]]))
    x[["repeat"]] <- x[["individuals"]]
  if (is.null(x[["repeat"]]) && !is.null(x[["N"]]))
    x[["repeat"]] <- x[["N"]]
  x[["individuals"]] <- NULL
  x[["N"]] <- NULL

  .shg_reject_removed_config_keys(x)

  if (is.null(x$mort_params_type) || (length(x$mort_params_type) == 1 && is.na(x$mort_params_type))) {
    mo <- x[["mortality"]]
    if (!is.null(mo))
      x$mort_params_type <- mo
  }
  x[["mortality"]] <- NULL

  if (!is.null(x$seeds)) {
    s <- x$seeds
    if (is.list(s))
      s <- unlist(s, use.names = FALSE)
    s <- as.numeric(s)
    can_int <- length(s) > 0 && all(is.finite(s)) &&
      all(abs(s - round(s)) < 1e-9) &&
      all(s <= .Machine$integer.max & s >= -.Machine$integer.max)
    x$seeds <- if (can_int) as.integer(round(s)) else s
  }

  int_fields <- c(
    "number_of_segments", "num_threads", "immediate_cessation_year",
    "repeat", "race", "sex", "cohort_year"
  )
  for (f in int_fields) {
    if (is.null(x[[f]]))
      next
    v <- x[[f]]
    if (is.list(v))
      v <- unlist(v, use.names = FALSE)
    if (length(v) >= 1) {
      vv <- v[[1]]
      vv_num <- suppressWarnings(as.numeric(vv))
      if (!is.na(vv_num))
        x[[f]] <- as.integer(round(vv_num))
    }
  }

  x
}


.shg_params_paths_exist <- function(shg) {
  root <- shg$input_data_folder
  if (!nzchar(root) || !dir.exists(root))
    return(FALSE)
  rel <- trimws(
    c(
      as.character(shg$initiation_filename),
      as.character(shg$cessation_filename),
      as.character(shg$cpd_filename),
      as.character(shg$mortality_filename)
    )
  )
  if (length(rel) != 4L || any(is.na(rel)) || any(!nzchar(rel)))
    return(FALSE)
  paths <- file.path(root, rel)
  isTRUE(all(file.exists(paths)))
}

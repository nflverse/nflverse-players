# strip nflverse attributes for tests because timestamp and version cause failures
# .internal.selfref is a data.table attribute that is not necessary in this case
strip_nflverse_attributes <- function(df) {
  input_attrs <- names(attributes(df))
  input_remove <- input_attrs[grepl("nflverse|.internal.selfref", input_attrs)]
  attributes(df)[input_remove] <- NULL
  df
}

# Attributes that the build attaches for checks and reports. They must never
# be released: the check result holds subsets of the released data, so each
# release would contain all previous check results (#55).
strip_internal_attributes <- function(df) {
  internal <- c("players_check", "players_patch_results", "id_patches_applied")
  attributes(df)[intersect(internal, names(attributes(df)))] <- NULL
  df
}

# Drops ALL rows of an ID that is listed more than once (an ambiguous ID can't
# be trusted for any of the rows). Missing IDs (NA or "") are dropped as well.
remove_duplicated <- function(df, id) {
  id <- rlang::arg_match(id, c(validate_ids(), "key"))
  df |>
    dplyr::filter(!is.na(.data[[id]]), .data[[id]] != "") |>
    dplyr::filter(dplyr::n() == 1, .by = tidyselect::all_of(id))
}

identify_duplicated <- function(df, id, verbose = TRUE) {
  id <- rlang::arg_match(id, c(validate_ids(), "key"))
  mults <- df |>
    dplyr::filter(!is.na(.data[[id]]), .data[[id]] != "") |>
    dplyr::filter(dplyr::n() > 1, .by = tidyselect::all_of(id)) |>
    dplyr::arrange(.data[[id]])
  if (nrow(mults) > 0 && isTRUE(verbose)) {
    cli::cli_alert_warning("Found duplicated {.val {id}s}")
    print(mults)
  }
  invisible(mults)
}

# IDs that can be overwritten manually and that are joined from other sources
relevant_ids <- function() {
  c("gsis_id", "pfr_id", "pff_id", "otc_id", "espn_id", "nfl_id")
}

# IDs that must be unique in the final dataset. esb_id and smart_id are NFL IDs
# that come with the basis data. They are not overwritable, but a duplicated
# esb_id or smart_id means a player is listed twice (see #25).
validate_ids <- function() c(relevant_ids(), "esb_id", "smart_id")

# The internal key of a player: the esb_id, or the gsis_id for the few players
# without esb_id. Unlike the gsis_id, it doesn't change when a player without
# gsis_id (listed with the esb_id as placeholder gsis_id) gets one later.
# The key is never stored, every release can derive it.
.player_key <- function(df) {
  if (!"esb_id" %in% names(df)) {
    return(as.character(df$gsis_id))
  }
  dplyr::coalesce(
    dplyr::na_if(as.character(df$esb_id), ""),
    as.character(df$gsis_id)
  )
}

# Translate gsis IDs (e.g. of a released mapping or a patch keyed by gsis_id)
# to the key of the player in `basis`. A known `esb_id` is the key. Otherwise
# the key of the basis player with this gsis_id is used. That covers players
# who got an esb_id after they were stored with the gsis_id as key. Unknown
# gsis IDs stay as they are: a placeholder gsis_id is the esb_id, i.e. the key.
.translate_key <- function(gsis_ids, basis, esb_ids = NA_character_) {
  gsis_ids <- as.character(gsis_ids)
  dplyr::coalesce(
    dplyr::na_if(as.character(esb_ids), ""),
    .player_key(basis)[match(gsis_ids, basis$gsis_id)],
    gsis_ids
  )
}

.convert_ids <- function(df) {
  df |>
    dplyr::mutate(
      dplyr::across(
        tidyselect::any_of(c("pff_id", "espn_id", "otc_id", "nfl_id")),
        as.character
      )
    )
}

fix_headshot_url <- function(data) {
  if ("headshot" %in% names(data)) {
    data <- data |>
      dplyr::mutate(
        headshot = gsub(
          "\\{formatInstructions\\}",
          "f_auto,q_auto",
          headshot
        )
      )
  }
  data
}

upload_no_overwrites <- function(data, release = FALSE) {
  if (!is.null(attr(data, "id_patches_applied"))) {
    cli::cli_abort("Won't upload files with applied ID patches!")
  }

  if (isTRUE(release)) {
    cli::cli_alert_info("Upload {.val players_full_no_overwrites.rds}")
    .players_save(
      data,
      file_name = "players_full_no_overwrites",
      nflverse_type = "nflverse Players Data",
      release_tag = "players_components",
      file_types = "rds",
      repo = "nflverse/nflverse-players"
    )
  }

  data
}

.ensure_dir <- function(path) {
  if (!dir.exists(path)) {
    dir.create(path, recursive = TRUE)
  }
  invisible(path)
}

# Download season files ("{prefix}{season}.rds") of a release tag to
# ./build/{dir}. Returns local file paths ordered by season so that code
# relying on the row order (e.g. the first season of a player) is stable,
# no matter if files were cached locally or downloaded.
.download_release_files <- function(
  tag,
  prefix,
  seasons,
  dir = tag,
  overwrite = !interactive()
) {
  file_names <- paste0(prefix, seasons, ".rds")
  to_load <- file.path(
    "https://github.com/nflverse/nflverse-players/releases/download",
    tag,
    file_names,
    fsep = "/"
  )

  save_dir <- .ensure_dir(file.path(getwd(), "build", dir))
  save_to <- file.path(save_dir, file_names)

  needs_download <- if (isFALSE(overwrite)) {
    !file.exists(save_to)
  } else {
    rep(TRUE, length(save_to))
  }
  if (any(!needs_download)) {
    cli::cli_alert_info(
      "Going to skip {.file {file_names[!needs_download]}} because the files \\
      exist locally and {.arg overwrite} is set to {.val FALSE}"
    )
  }

  available <- !needs_download
  if (any(needs_download)) {
    status <- curl::multi_download(
      to_load[needs_download],
      save_to[needs_download]
    )
    ok <- status$success %in% TRUE & status$status_code == 200
    if (any(!ok)) {
      cli::cli_alert_warning(
        "Failed to download the following {cli::qty(sum(!ok))}file{?s}: \\
        {.url {status$url[!ok]}}"
      )
      unlink(status$destfile[!ok])
    }
    available[needs_download] <- ok
  }

  if (!any(available)) {
    cli::cli_abort(
      "No successful downloads and no local copies available. \\
                   It doesn't make sense to continue at this point."
    )
  }

  save_to[available]
}

# Dry Run -----------------------------------------------------------------

#' Run Code Without Uploading Data
#'
#' Evaluates `code` in dry-run mode. Every function of this package that would
#' upload data to a GitHub release writes the files to `dir` instead.
#' [players_download()] prefers files in `dir` over released files, so
#' multiple steps can be chained locally, e.g. release basis, then pfr, then
#' build the full dataset, without touching any release.
#'
#' Dry-run mode can also be activated with the environment variable
#' `NFLVERSE_PLAYERS_DRY_RUN` (a directory path, or `"true"` for the default
#' directory) or the option `nflverse.players.dry_run`.
#'
#' @param code Code to evaluate.
#' @param dir Directory where files are written. Files are saved to
#'   `{dir}/{release_tag}/{file_name}`.
#'
#' @return The result of `code`.
#' @export
#' @examples
#' \dontrun{
#' players_dry_run({
#'   players_basis_release()
#'   players_pfr_release()
#'   players_build_dataset(release = TRUE)
#' })
#' }
players_dry_run <- function(code, dir = file.path("build", "dry_run")) {
  old <- options(nflverse.players.dry_run = dir)
  on.exit(options(old), add = TRUE)
  .ensure_dir(dir)
  cli::cli_alert_info("Dry run. Files will be written to {.path {dir}}")
  force(code)
}

.dry_run_dir <- function() {
  dir <- getOption(
    "nflverse.players.dry_run",
    Sys.getenv("NFLVERSE_PLAYERS_DRY_RUN", "")
  )
  if (
    is.null(dir) ||
      isFALSE(dir) ||
      identical(dir, "") ||
      tolower(dir) %in% c("false", "0")
  ) {
    return(NULL)
  }
  if (isTRUE(dir) || tolower(dir) %in% c("true", "1")) {
    dir <- file.path("build", "dry_run")
  }
  dir
}

.is_dry_run <- function() !is.null(.dry_run_dir())

# All uploads of this package go through the following two functions. In dry
# run mode, nothing is uploaded.
.players_save <- function(
  data,
  file_name,
  nflverse_type,
  release_tag,
  file_types = "rds",
  repo = "nflverse/nflverse-players"
) {
  data <- strip_internal_attributes(data)
  dir <- .dry_run_dir()
  if (is.null(dir)) {
    return(.nflverse_save(
      data,
      file_name = file_name,
      nflverse_type = nflverse_type,
      release_tag = release_tag,
      file_types = file_types,
      repo = repo
    ))
  }
  out_dir <- .ensure_dir(file.path(dir, release_tag))
  path <- file.path(out_dir, paste0(file_name, ".rds"))
  saveRDS(data, path)
  cli::cli_alert_info(
    "Dry run: saved {.val {file_name}} ({nrow(data)} rows) to {.path {path}} \\
    instead of uploading to {.val {repo}}@{.val {release_tag}}"
  )
  invisible(path)
}

.players_upload <- function(
  file_paths,
  tag,
  repo = "nflverse/nflverse-players"
) {
  dir <- .dry_run_dir()
  if (is.null(dir)) {
    return(.nflverse_upload(file_paths, tag = tag, repo = repo))
  }
  out_dir <- .ensure_dir(file.path(dir, tag))
  file.copy(file_paths, out_dir, overwrite = TRUE)
  cli::cli_alert_info(
    "Dry run: copied {length(file_paths)} file{?s} to {.path {out_dir}} \\
    instead of uploading to {.val {repo}}@{.val {tag}}"
  )
  invisible(file_paths)
}

# nflapi and nflverse.espn are private packages. They are suggested (not
# imported) so that the package can be installed and checked without access to
# them, e.g. in pull requests from forks. Only the functions that query new raw
# data need them.
.check_private_package <- function(pkg) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    cli::cli_abort(
      "Package {.pkg {pkg}} is required to query new raw data. It's a \\
      private nflverse package that needs a GitHub token with read access."
    )
  }
  invisible(TRUE)
}

# Thin wrappers around functions of other packages. Tests mock these instead
# of the namespaces of other packages.
.current_season <- function() nflreadr::most_recent_season(roster = TRUE)
.nflverse_save <- function(...) nflversedata::nflverse_save(...)
.nflverse_upload <- function(...) nflversedata::nflverse_upload(...)

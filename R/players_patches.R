# Patches of single values, see .github/CONTRIBUTING.md
#
# inst/players_patches.dcf lists fixes of single values with a reason, one
# record per value. inst/players_id_crosswalk.csv lists thousands of IDs
# (mostly of retired players) that no automatic source provides, without
# reason. Both are read by players_patches(), crosswalk rows are ID patches.
#
# - ID patches (`overwrite_ids()`) are always applied, in
#   players_build_dataset() after all components are joined. The IDs they
#   assign are never matched to another player (.patch_reserved_ids()). If the
#   data already has the value `to`, the patch is obsolete (except for
#   removals, they keep a wrong match from coming back).
# - Patches of other values (`.patch_value_columns()`) need `from` and are only
#   applied if the current value is `from`. If it is `to`, the patch is
#   obsolete, otherwise it doesn't fit. They are applied whenever basis is read
#   (.basis_patched()), so the matching sees them, but never stored in basis:
#   a basis with the patch would make it look obsolete.
#
# .apply_patches() attaches the result of every patch, players_check() turns
# it into errors and warnings (.check_patches()).

#' Load the Patch Files
#'
#' Reads the patches of single values in `inst/players_patches.dcf` and the ID
#' crosswalk in `inst/players_id_crosswalk.csv`. See the contribution guide
#' for the format. The function aborts if a file is malformed, e.g. if a record
#' has a field twice, misses a required field, or isn't sorted.
#'
#' If the installed package has no patch file, the files are downloaded from
#' the master branch on GitHub.
#'
#' @param file Path of the patch file in DCF format.
#' @param crosswalk Path of the ID crosswalk in CSV format, or `NULL` for none.
#'
#' @return A tibble with one row per patch and the variables `esb_id`,
#'   `gsis_id` (the key, exactly one of them is set), `column`, `from`, `to`,
#'   `reason`, `evidence`, and `source` (`"patch"` or `"crosswalk"`). All
#'   values are character, `NA` means missing.
#' @export
players_patches <- function(
  file = .patch_file("players_patches.dcf"),
  crosswalk = .patch_file("players_id_crosswalk.csv")
) {
  patches <- .read_players_patches(file)
  if (!is.null(crosswalk)) {
    patches <- dplyr::bind_rows(patches, .read_id_crosswalk(crosswalk))
  }
  patches
}

# Path of a patch file of the installed package. Downloads it from GitHub if
# it doesn't exist.
.patch_file <- function(name) {
  local_file <- system.file(name, package = "nflverse.players")
  if (file.exists(local_file)) {
    return(local_file)
  }
  cli::cli_alert_warning(
    "Can't find {.file {name}}. Going to fetch it from GitHub."
  )
  temp_file <- tempfile(fileext = paste0(".", tools::file_ext(name)))
  curl::curl_download(
    paste0(
      "https://github.com/nflverse/nflverse-players/raw/refs/heads/master/inst/",
      name
    ),
    temp_file
  )
  temp_file
}

overwrite_ids <- function() c("pff_id", "pfr_id", "otc_id", "espn_id", "nfl_id")

# Columns of basis that can be patched besides IDs, with the format of their
# values
.patch_value_columns <- function() {
  c(
    birth_date = "^\\d{4}-\\d{2}-\\d{2}$",
    display_name = ".",
    common_first_name = ".",
    first_name = ".",
    last_name = ".",
    college_name = ".",
    height = "^\\d+$",
    weight = "^\\d+$"
  )
}

.patch_fields <- function() {
  c("esb_id", "gsis_id", "column", "from", "to", "reason", "evidence")
}

.empty_patches <- function() {
  fields <- c(.patch_fields(), "source")
  tibble::as_tibble(
    stats::setNames(rep(list(character()), length(fields)), fields)
  )
}

.read_players_patches <- function(file) {
  fields <- .patch_fields()
  # read.dcf() accepts comment lines only since R 4.6.0
  lines <- readLines(file)
  lines <- lines[!startsWith(lines, "#")]
  records <- read.dcf(textConnection(lines))
  # read.dcf() silently keeps only the last value of a repeated field. Every
  # field in the file must be one value of records. Lines that start with
  # whitespace continue a value.
  n_fields <- sum(grepl("^[^[:space:]]", lines))
  if (n_fields != sum(!is.na(records))) {
    cli::cli_abort(
      "A record of the patch file has a field more than once. Is the empty \\
      line between two records missing?",
      call = NULL
    )
  }
  unknown <- setdiff(colnames(records), fields)
  if (length(unknown) > 0) {
    cli::cli_abort(
      "Unknown field{?s} {.field {unknown}} in the patch file.",
      call = NULL
    )
  }
  patches <- tibble::as_tibble(lapply(stats::setNames(nm = fields), \(f) {
    if (f %in% colnames(records)) {
      unname(records[, f])
    } else {
      rep(NA, nrow(records))
    }
  }))
  patches[] <- lapply(patches, as.character)
  # A field without value (e.g. `to:`) is missing
  patches[] <- lapply(patches, \(x) dplyr::na_if(x, ""))

  missing <- is.na(patches$column) | is.na(patches$to) | is.na(patches$reason)
  .patch_abort(
    patches,
    missing,
    "{.field column}, {.field to}, and {.field reason} are required."
  )
  # "NA" means a missing value. A patch can remove a value (`to: NA`) or set
  # a value that is missing (`from: NA`).
  has_from <- !is.na(patches$from)
  patches$from[patches$from %in% "NA"] <- NA_character_
  patches$to[patches$to %in% "NA"] <- NA_character_
  patches$source <- rep("patch", nrow(patches))

  .check_patch_keys(patches, "patch file")
  is_id <- patches$column %in% overwrite_ids()
  .patch_abort(
    patches,
    !is_id & !patches$column %in% names(.patch_value_columns()),
    "Can't patch {.field column} {.val {unique(bad$column)}}. Columns that \\
    can be patched: {.field {c(overwrite_ids(), names(.patch_value_columns()))}}."
  )
  .patch_abort(
    patches,
    is_id & has_from,
    "Patches of IDs can't have a {.field from} value: they are always applied."
  )
  .patch_abort(
    patches,
    !is_id & !has_from,
    "Patches of {.field {unique(bad$column)}} need a {.field from} value."
  )
  formats <- .patch_value_columns()
  bad_value <- function(x) {
    check <- which(!is_id & !is.na(x))
    bad <- logical(length(x))
    bad[check] <- !vapply(
      check,
      \(i) grepl(formats[[patches$column[i]]], x[i]),
      logical(1)
    )
    bad
  }
  .patch_abort(
    patches,
    bad_value(patches$from) | bad_value(patches$to),
    "Values must have the format of their column (dates are YYYY-MM-DD, \\
    height and weight are numbers)."
  )
  .check_patch_order(patches, "patch file")
  patches
}

.read_id_crosswalk <- function(file) {
  crosswalk <- utils::read.csv(
    file,
    colClasses = "character",
    na.strings = "",
    check.names = FALSE
  )
  expected <- c("esb_id", "gsis_id", "column", "to")
  if (!identical(names(crosswalk), expected)) {
    cli::cli_abort(
      "The columns of the ID crosswalk must be {.field {expected}}.",
      call = NULL
    )
  }
  patches <- .empty_patches()[rep(NA_integer_, nrow(crosswalk)), ]
  patches[expected] <- crosswalk
  patches$source <- rep("crosswalk", nrow(patches))
  .check_patch_keys(patches, "ID crosswalk")
  .patch_abort(
    patches,
    !patches$column %in% overwrite_ids() | is.na(patches$to),
    "The ID crosswalk can only set IDs ({.field {overwrite_ids()}}).",
    where = "ID crosswalk"
  )
  .check_patch_order(patches, "ID crosswalk")
  patches
}

.check_patch_keys <- function(patches, where) {
  has_esb <- !is.na(patches$esb_id)
  has_gsis <- !is.na(patches$gsis_id)
  .patch_abort(
    patches,
    has_esb == has_gsis,
    "Every record needs exactly one of {.field esb_id} and {.field gsis_id}.",
    where = where
  )
  .patch_abort(
    patches,
    (has_esb & !grepl("^[A-Z]{3}\\d{6}$", patches$esb_id)) |
      (has_gsis & !grepl("^00-\\d{7}$", patches$gsis_id)),
    "Invalid key. An {.field esb_id} is 3 letters and 6 digits, a \\
    {.field gsis_id} \"00-\" and 7 digits.",
    where = where
  )
}

# Records are sorted by key, then column, so that changes are easy to review
# and duplicates stand next to each other
.check_patch_order <- function(patches, where) {
  key <- dplyr::coalesce(patches$esb_id, patches$gsis_id)
  # position of every record in the sorted file
  pos <- order(order(key, patches$column, method = "radix"))
  wrong <- which(diff(pos) < 0)
  if (length(wrong) > 0) {
    first <- patches[wrong[1] + 1, ]
    cli::cli_abort(
      c(
        "The {where} must be sorted by key ({.field esb_id} or \\
      {.field gsis_id}), then {.field column}.",
        i = "The first record out of place is {.val {(.patch_label(first))}}."
      ),
      call = NULL
    )
  }
}

.patch_label <- function(patches) {
  paste(dplyr::coalesce(patches$esb_id, patches$gsis_id), patches$column)
}

.patch_abort <- function(
  patches,
  bad,
  msg,
  where = "patch file",
  .envir = parent.frame()
) {
  if (!any(bad)) {
    return(invisible())
  }
  bad <- patches[bad, ]
  # msg can refer to the bad records
  msg_env <- rlang::env(.envir, bad = bad)
  cli::cli_abort(
    c(
      cli::format_inline(msg, .envir = msg_env),
      x = "In the {where}: {.val {(.patch_label(bad))}}."
    ),
    call = NULL
  )
}

.id_patches <- function(patches) patches[patches$column %in% overwrite_ids(), ]

.value_patches <- function(patches) {
  patches[!patches$column %in% overwrite_ids(), ]
}

# Player keys of patches (see .player_key()). A gsis_id key is translated to
# the key of the player with this gsis_id.
.patch_keys <- function(patches, players) {
  dplyr::coalesce(
    patches$esb_id,
    .translate_key(patches$gsis_id, players)
  )
}

# Identifies a patch, e.g. to find it in the base version of the patch file
.patch_id <- function(patches) {
  paste(
    patches$esb_id,
    patches$gsis_id,
    patches$column,
    patches$from,
    patches$to,
    sep = "\r"
  )
}

# Applies patches to the columns of df that they patch. The result of every
# patch is attached as attribute "players_patch_results": the patches with
# their `key` and `status`:
# - "applied"
# - "obsolete": the value is `to` already (the patch changes nothing). Never
#   for patches that remove an ID.
# - "not_fitting": a patch of another value whose `from` isn't the value
# - "unknown_key": no player has the key
.apply_patches <- function(df, patches) {
  keys <- .patch_keys(patches, df)
  rows <- match(keys, .player_key(df))
  status <- rep(NA_character_, nrow(patches))
  status[is.na(rows)] <- "unknown_key"
  for (col in intersect(unique(patches$column), names(df))) {
    idx <- which(patches$column == col & !is.na(rows))
    if (length(idx) == 0) {
      next
    }
    values <- df[[col]]
    current <- values[rows[idx]]
    to <- .patch_convert(patches$to[idx], values, col)
    obsolete <- .is_value(current, to)
    fits <- if (col %in% overwrite_ids()) {
      # A removed ID is never obsolete: the patch keeps a wrong match from
      # coming back
      obsolete <- obsolete & !is.na(to)
      rep(TRUE, length(idx))
    } else {
      .is_value(current, .patch_convert(patches$from[idx], values, col))
    }
    status[idx] <- dplyr::case_when(
      obsolete ~ "obsolete",
      fits ~ "applied",
      TRUE ~ "not_fitting"
    )
    apply <- fits & !obsolete
    values[rows[idx][apply]] <- to[apply]
    df[[col]] <- values
  }
  results <- patches
  results$key <- keys
  results$status <- status
  attr(df, "players_patch_results") <- results[!is.na(status), ]
  df
}

# Basis with the patches of other values than IDs. Used by the matching and
# players_build_dataset(), never released. With keep_results, the result of
# every patch is attached (see .apply_patches()).
.basis_patched <- function(patches = players_patches(), keep_results = FALSE) {
  basis <- players_download("basis")
  # The basis never contains ID patches. If it did, they would look obsolete.
  if (!is.null(attr(basis, "id_patches_applied"))) {
    cli::cli_abort(
      "The basis data contains ID patches. They must only be applied to the \\
      full dataset."
    )
  }
  basis <- .apply_patches(basis, .value_patches(patches))
  if (!isTRUE(keep_results)) {
    attr(basis, "players_patch_results") <- NULL
  }
  basis
}

# Whether x is value, where NA is a value too
.is_value <- function(x, value) {
  (is.na(x) & is.na(value)) | (!is.na(x) & !is.na(value) & x == value)
}

# Converts the text of patch values to the class of their column
.patch_convert <- function(x, column_values, column) {
  switch(
    typeof(column_values),
    character = x,
    integer = as.integer(x),
    double = as.numeric(x),
    cli::cli_abort(
      "Can't patch column {.field {column}} of type \\
      {.cls {typeof(column_values)}}."
    )
  )
}

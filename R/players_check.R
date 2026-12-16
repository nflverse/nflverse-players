#' Check Players Data Before a Release
#'
#' Runs data sanity checks on a players table. The same checks gate the
#' releases of basis and the full dataset, and run on pull requests and in dry
#' runs, so a broken dataset is never released and contributors see the effect
#' of their changes before a merge.
#'
#' Problems that a change introduces are errors. Problems that already exist
#' in the released data (`old`) or in the base version of the patch files
#' (`old_patches`) are warnings. This way, a check doesn't block a change for
#' problems it didn't create.
#'
#' @details
#' The following checks are run.
#' \describe{
#'  \item{`duplicated_ids`}{Every value of
#'  `r cli::ansi_collapse(validate_ids())` must be unique, and so must the
#'  player key (`esb_id`, or `gsis_id` for players without `esb_id`).}
#'  \item{`missing_gsis_id`}{Every row needs a `gsis_id`.}
#'  \item{`invalid_ids`}{IDs must match the format of their ID type, e.g.
#'  ESPN IDs are numbers. Catches IDs in the wrong column, URLs, and blanks.}
#'  \item{`dropped_players`}{Only with `old`. Players of `old` that are missing
#'  in `new`. Players are compared by key, so a player who gets a `gsis_id`
#'  isn't dropped. Error if more than `max_change_share` of players dropped.}
#'  \item{`gsis_id_changes`}{Only with `old`. Players whose `gsis_id` changed
#'  although their `esb_id` didn't, other than a placeholder `gsis_id` that
#'  was replaced. Always a warning: it means that the key assumption (an
#'  `esb_id` never changes) might be wrong.}
#'  \item{`id_changes`}{Only with `old`. Share of released IDs that were
#'  changed or removed. Error if more than `max_change_share` per ID type.}
#'  \item{`patch_*`}{Only with `patches`. A player and column must have one
#'  patch only, an ID must not be assigned twice, and IDs must be valid.
#'  Every patch must be applied in `new`: `new` must have the value of ID
#'  patches, and patches of other values must have a result in the attribute
#'  `"players_patch_results"` (see [players_build_dataset()]), otherwise the
#'  check fails even for old patches. Warnings: keys that don't exist in `new`
#'  (the patch does nothing), obsolete patches (`new` has the value without
#'  the patch), and patches of other values that don't fit (the value is
#'  neither `from` nor `to`).}
#' }
#'
#' @param new Players data to check.
#' @param old Released players data to compare with. Optional.
#' @param patches Patches (see [players_patches()]) that were applied to
#'   `new`. Optional.
#' @param old_patches Base version of `patches`, e.g. of the target branch of
#'   a pull request. Optional.
#' @param max_change_share Largest share of dropped players or changed IDs
#'   that is accepted. Defaults to the environment variable
#'   `PLAYERS_MAX_CHANGE_SHARE` or `0.05`.
#'
#' @return A tibble of class `players_check` with one row per check and ID
#'   type and the variables `check`, `id_type`, `status` (`"pass"`,
#'   `"warning"`, or `"error"`), `n` (number of affected values), `message`,
#'   and `rows` (a list of the affected rows).
#' @seealso [players_check_report()] to print the result,
#'   [players_check_abort()] to stop on errors.
#' @export
players_check <- function(
  new,
  old = NULL,
  patches = NULL,
  old_patches = NULL,
  max_change_share = .max_change_share()
) {
  patch_results <- attr(new, "players_patch_results")
  new <- .check_prepare(new)
  old <- if (!is.null(old)) .check_prepare(old)
  # players are compared by key (see .player_key())
  keyed <- .with_keys(old, new)
  old <- keyed$old
  new <- keyed$new

  out <- dplyr::bind_rows(
    .check_duplicates(new, old),
    .check_missing_gsis(new),
    .check_formats(new, old),
    if (!is.null(old)) .check_dropped_players(new, old, max_change_share),
    if (!is.null(old)) .check_gsis_changes(new, old),
    if (!is.null(old)) .check_id_changes(new, old, max_change_share),
    if (!is.null(patches)) {
      .check_patches(new, patches, old_patches, patch_results)
    }
  )
  class(out) <- c("players_check", class(out))
  out
}

#' @rdname players_check
#' @param check Output of [players_check()].
#' @param n_rows Maximum number of affected rows printed per failed check.
#' @export
players_check_report <- function(check, n_rows = 10) {
  for (i in seq_len(nrow(check))) {
    label <- paste0(
      check$check[i],
      if (!is.na(check$id_type[i])) paste0(" (", check$id_type[i], ")")
    )
    switch(
      check$status[i],
      pass = cli::cli_alert_success("{label}: {check$message[i]}"),
      warning = cli::cli_alert_warning("{label}: {check$message[i]}"),
      error = cli::cli_alert_danger("{label}: {check$message[i]}")
    )
    rows <- check$rows[[i]]
    if (check$status[i] != "pass" && NROW(rows) > 0) {
      print(utils::head(as.data.frame(rows), n_rows), row.names = FALSE)
    }
  }
  invisible(check)
}

#' @rdname players_check
#' @export
players_check_abort <- function(check) {
  errors <- check[check$status == "error", ]
  if (nrow(errors) > 0) {
    labels <- paste0(
      errors$check,
      ifelse(is.na(errors$id_type), "", paste0(" (", errors$id_type, ")")),
      ": ",
      errors$message
    )
    # messages contain regular expressions, cli must not interpolate them
    labels <- gsub(
      "}",
      "}}",
      gsub("{", "{{", labels, fixed = TRUE),
      fixed = TRUE
    )
    cli::cli_abort(c(
      "Players data failed {nrow(errors)} check{?s}.",
      rlang::set_names(labels, rep("x", length(labels)))
    ))
  }
  invisible(check)
}

#' @rdname players_check
#' @export
players_check_markdown <- function(check) {
  # GitHub emoji shortcodes keep the package ASCII
  icon <- c(pass = ":white_check_mark:", warning = ":warning:", error = ":x:")
  c(
    "| | Check | ID | Affected | Message |",
    "|---|---|---|---:|---|",
    sprintf(
      "| %s | %s | %s | %s | %s |",
      icon[check$status],
      check$check,
      ifelse(is.na(check$id_type), "", check$id_type),
      check$n,
      .md_escape(check$message)
    )
  )
}

# A "|" ends a markdown table cell, e.g. in the regular expressions of the
# messages of invalid_ids.
.md_escape <- function(x) gsub("|", "\\|", x, fixed = TRUE)

.max_change_share <- function() {
  share <- suppressWarnings(as.numeric(
    Sys.getenv("PLAYERS_MAX_CHANGE_SHARE", "0.05")
  ))
  if (is.na(share)) 0.05 else share
}

# Formats of ID types. They are deliberately permissive: the goal is to catch
# IDs in the wrong column, blanks, and copy & paste errors, not to validate
# every detail of a source's ID scheme.
.id_formats <- function() {
  c(
    gsis_id = "^(00-\\d{7}|[A-Z]{3}\\d{6})$",
    esb_id = "^[A-Z]{3}\\d{6}$",
    smart_id = "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$",
    pfr_id = "^[A-Za-z][A-Za-z._'-]{3,8}\\d{1,3}$",
    espn_id = "^\\d+$",
    pff_id = "^\\d+$",
    otc_id = "^\\d+$",
    nfl_id = "^\\d+$"
  )
}

# Keeps only the attributes of a plain tibble. Otherwise the rows in the check
# result would carry attributes of `new` and `old`, e.g. the check result of
# the released data (#55).
.check_prepare <- function(df) {
  df <- tibble::as_tibble(df)
  attributes(df) <- attributes(df)[c("names", "row.names", "class")]
  ids <- intersect(validate_ids(), names(df))
  df[ids] <- lapply(df[ids], as.character)
  df
}

.check_row <- function(check, id_type, status, n, message, rows = NULL) {
  tibble::tibble(
    check = check,
    id_type = id_type,
    status = status,
    n = as.integer(n),
    message = message,
    rows = list(rows)
  )
}

.check_context <- function(df) {
  intersect(c("gsis_id", "display_name", "rookie_season"), names(df))
}

.check_duplicates <- function(new, old = NULL) {
  ids <- c(intersect(validate_ids(), names(new)), "key")
  rows <- lapply(ids, function(id) {
    mults <- identify_duplicated(new, id, verbose = FALSE)
    if (id == "key") {
      # duplicated esb IDs and gsis IDs are reported already
      reported <- unlist(lapply(
        intersect(c("esb_id", "gsis_id"), names(new)),
        \(x) new[[x]][duplicated(new[[x]]) & !is.na(new[[x]])]
      ))
      mults <- mults[!mults$key %in% reported, ]
    }
    values <- unique(mults[[id]])
    # duplicates that were released before are warnings, see players_check()
    known <- if (!is.null(old) && id %in% names(old)) {
      values %in% identify_duplicated(old, id, verbose = FALSE)[[id]]
    } else {
      rep(FALSE, length(values))
    }
    .check_row(
      "duplicated_ids",
      id,
      if (!all(known)) {
        "error"
      } else if (any(known)) {
        "warning"
      } else {
        "pass"
      },
      length(values),
      if (length(values) > 0) {
        paste0(
          sum(!known),
          " new and ",
          sum(known),
          " released duplicated values"
        )
      } else {
        "all values unique"
      },
      mults[unique(c(.check_context(new), id))]
    )
  })
  dplyr::bind_rows(rows)
}

.check_missing_gsis <- function(new) {
  missing <- is.na(new$gsis_id) | new$gsis_id == ""
  .check_row(
    "missing_gsis_id",
    NA_character_,
    if (any(missing)) "error" else "pass",
    sum(missing),
    if (any(missing)) {
      paste(sum(missing), "rows without gsis_id")
    } else {
      "every row has a gsis_id"
    },
    new[missing, ]
  )
}

# TRUE where (key, value) also exists in old, i.e. the problem was released
# before.
.check_known <- function(key, value, old_key, old_value) {
  paste(key, value) %in% paste(old_key, old_value)
}

.check_formats <- function(new, old = NULL) {
  formats <- .id_formats()
  ids <- intersect(names(formats), names(new))
  rows <- lapply(ids, function(id) {
    value <- new[[id]]
    invalid <- !is.na(value) & !grepl(formats[[id]], value)
    known <- if (!is.null(old) && id %in% names(old)) {
      invalid & .check_known(new$key, value, old$key, old[[id]])
    } else {
      rep(FALSE, length(value))
    }
    introduced <- invalid & !known
    .check_row(
      "invalid_ids",
      id,
      if (any(introduced)) {
        "error"
      } else if (any(known)) {
        "warning"
      } else {
        "pass"
      },
      sum(invalid),
      if (any(invalid)) {
        paste0(
          sum(introduced),
          " new and ",
          sum(known),
          " released values don't match ",
          formats[[id]]
        )
      } else {
        "all values valid"
      },
      new[invalid, unique(c(.check_context(new), id))]
    )
  })
  dplyr::bind_rows(rows)
}

.check_dropped_players <- function(new, old, max_change_share) {
  dropped <- old[!old$key %in% new$key, ]
  share <- nrow(dropped) / max(nrow(old), 1)
  .check_row(
    "dropped_players",
    NA_character_,
    if (share > max_change_share) {
      "error"
    } else if (nrow(dropped) > 0) {
      "warning"
    } else {
      "pass"
    },
    nrow(dropped),
    sprintf(
      "%s of %s released players dropped (%.2f%%, limit %.2f%%)",
      nrow(dropped),
      nrow(old),
      100 * share,
      100 * max_change_share
    ),
    dropped[.check_context(dropped)]
  )
}

.check_gsis_changes <- function(new, old) {
  changed <- old |>
    dplyr::select("key", old_gsis_id = "gsis_id") |>
    dplyr::inner_join(
      new[unique(c("key", .check_context(new)))],
      by = "key"
    ) |>
    # a placeholder gsis_id is the key. Duplicated keys are reported by
    # .check_duplicates().
    dplyr::filter(
      old_gsis_id != gsis_id,
      old_gsis_id != key,
      !key %in% key[duplicated(key)]
    )
  .check_row(
    "gsis_id_changes",
    NA_character_,
    if (nrow(changed) > 0) "warning" else "pass",
    nrow(changed),
    paste(nrow(changed), "players got a new gsis_id with the same esb_id"),
    changed
  )
}

.check_id_changes <- function(new, old, max_change_share) {
  ids <- intersect(
    setdiff(relevant_ids(), "gsis_id"),
    intersect(names(new), names(old))
  )
  if (length(ids) == 0) {
    return(NULL)
  }
  diff <- players_diff(old, new, ids = ids)
  rows <- lapply(ids, function(id) {
    lost <- diff[
      diff$id_type == id & diff$change %in% c("changed", "removed"),
    ]
    added <- sum(diff$id_type == id & diff$change %in% c("added", "new_player"))
    released <- sum(!is.na(old[[id]]))
    share <- nrow(lost) / max(released, 1)
    .check_row(
      "id_changes",
      id,
      if (share > max_change_share) "error" else "pass",
      nrow(lost),
      sprintf(
        "%s added, %s changed or removed of %s released (%.2f%%, limit %.2f%%)",
        added,
        nrow(lost),
        released,
        100 * share,
        100 * max_change_share
      ),
      lost
    )
  })
  dplyr::bind_rows(rows)
}

.check_patches <- function(new, patches, old_patches = NULL, results = NULL) {
  patches$key <- .patch_keys(patches, new)
  n <- nrow(patches)
  patch_id <- .patch_id(patches)
  # "new" patches aren't in the base version of the patch file
  known <- if (!is.null(old_patches)) {
    patch_id %in% .patch_id(old_patches)
  } else {
    rep(FALSE, n)
  }
  status <- function(problem, known) {
    if (any(problem & !known)) {
      "error"
    } else if (any(problem)) {
      "warning"
    } else {
      "pass"
    }
  }
  shown <- c("esb_id", "gsis_id", "key", "column", "from", "to", "source")
  rows <- match(patches$key, new$key)
  is_id <- patches$column %in% overwrite_ids()

  # two patches for the same player and column: only one of them applies
  pair <- paste(patches$key, patches$column)
  dup <- pair %in% pair[duplicated(pair)]

  # the same ID assigned to more than one player
  assigns <- is_id & !is.na(patches$to)
  value <- paste(patches$column, patches$to)
  assigned <- unique(data.frame(key = patches$key, value = value)[assigns, ])
  dup_value <- assigns & value %in% assigned$value[duplicated(assigned$value)]

  formats <- .id_formats()
  invalid <- logical(n)
  invalid[which(assigns)] <- !vapply(
    which(assigns),
    \(i) grepl(formats[[patches$column[i]]], patches$to[i]),
    logical(1)
  )

  # keys that don't exist in the data do nothing (yet)
  unknown_key <- is.na(rows)

  # Every patch must be applied (catches data that was built without patches).
  # The final data must have the value of ID patches, patches of other values
  # must have a result (they don't apply if they don't fit).
  actual <- rep(NA_character_, n)
  for (col in intersect(overwrite_ids(), names(new))) {
    i <- which(patches$column == col & !unknown_key)
    actual[i] <- as.character(new[[col]][rows[i]])
  }
  result <- if (!is.null(results)) {
    results$status[match(patch_id, .patch_id(results))]
  } else {
    rep(NA_character_, n)
  }
  not_applied <- !unknown_key &
    ifelse(
      is_id,
      patches$column %in% names(new) & !.is_value(actual, patches$to),
      is.na(result)
    )
  obsolete <- result %in% "obsolete"
  not_fitting <- result %in% "not_fitting"

  dplyr::bind_rows(
    .check_row(
      "patch_duplicated",
      NA_character_,
      status(dup, known),
      sum(dup),
      paste(sum(dup), "patches of a player and column that another patch has"),
      patches[dup, shown]
    ),
    .check_row(
      "patch_duplicated_ids",
      NA_character_,
      status(dup_value, known),
      sum(dup_value),
      paste(sum(dup_value), "patches assign an ID that another patch assigns"),
      patches[dup_value, shown]
    ),
    .check_row(
      "patch_invalid_ids",
      NA_character_,
      status(invalid, known),
      sum(invalid),
      paste(sum(invalid), "patches with an invalid ID"),
      patches[invalid, shown]
    ),
    .check_row(
      "patch_not_applied",
      NA_character_,
      if (any(not_applied)) "error" else "pass",
      sum(not_applied),
      paste(sum(not_applied), "patches are not reflected in the data"),
      dplyr::mutate(patches[not_applied, shown], actual = actual[not_applied])
    ),
    .check_row(
      "patch_unknown_keys",
      NA_character_,
      # harmless, the patch does nothing (yet). Often players that are not in
      # the released data yet.
      if (any(unknown_key)) "warning" else "pass",
      sum(unknown_key),
      paste(
        sum(unknown_key),
        "patches with a key that doesn't exist in the data"
      ),
      patches[unknown_key, shown]
    ),
    .check_row(
      "patch_obsolete",
      NA_character_,
      if (any(obsolete)) "warning" else "pass",
      sum(obsolete),
      # c() drops the hint if it's NULL, paste() would leave a trailing space
      paste(
        c(
          sum(obsolete),
          "patches are obsolete (the data has their value without them)",
          if (any(obsolete & is_id)) {
            paste(
              "- before deleting an ID patch, run a dry run: it frees the",
              "reserved ID for the matching"
            )
          }
        ),
        collapse = " "
      ),
      patches[obsolete, shown]
    ),
    .check_row(
      "patch_not_fitting",
      NA_character_,
      if (any(not_fitting)) "warning" else "pass",
      sum(not_fitting),
      paste(
        sum(not_fitting),
        "patches don't fit (the value is neither `from` nor `to`)"
      ),
      patches[not_fitting, shown]
    )
  )
}

# The release gate needs the released data. Without it, the checks for dropped
# players and changed IDs can't run, so a failed download aborts the release.
.released_for_check <- function(type, call = rlang::caller_env()) {
  tryCatch(
    players_download(type, local_first = FALSE),
    error = function(e) {
      cli::cli_abort(
        "Couldn't load the released {.val {type}} data. Refusing to release \\
        without comparing to it.",
        parent = e,
        call = call
      )
    }
  )
}

# Print problems of a component check and abort on errors. Used before
# component releases.
.players_check_gate <- function(check, label) {
  problems <- check[check$status != "pass", ]
  if (nrow(problems) > 0) {
    cli::cli_h3("{label} checks")
    players_check_report(problems)
  }
  players_check_abort(check)
}

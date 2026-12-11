#' Check Players Data Before a Release
#'
#' Runs data sanity checks on a players table. The same checks gate the
#' releases of basis and the full dataset, and run on pull requests and in dry
#' runs, so a broken dataset is never released and contributors see the effect
#' of their changes before a merge.
#'
#' Problems that a change introduces are errors. Problems that already exist
#' in the released data (`old`) or in the base version of the manual overwrite
#' file (`old_manual_ids`) are warnings. This way, a check doesn't block a
#' change for problems it didn't create.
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
#'  \item{`manual_*`}{Only with `manual_ids`. Entries of the manual overwrite
#'  file must have unique keys, must not assign the same ID twice, must have
#'  valid IDs, and must be applied in `new` (i.e. `new` must contain the
#'  overwrites). Keys that don't exist in `new` are a warning only because
#'  they do nothing. So are entries for both the placeholder and the new
#'  `gsis_id` of a player: the entry of the new `gsis_id` applies.}
#' }
#'
#' @param new Players data to check.
#' @param old Released players data to compare with. Optional.
#' @param manual_ids Manual overwrites (see [players_manual_ids_fetch()]) that
#'   were applied to `new`. Optional.
#' @param old_manual_ids Base version of `manual_ids`, e.g. of the target
#'   branch of a pull request. Optional.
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
  manual_ids = NULL,
  old_manual_ids = NULL,
  max_change_share = .max_change_share()
) {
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
    if (!is.null(manual_ids)) .check_manual(new, manual_ids, old_manual_ids)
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

.check_prepare <- function(df) {
  df <- tibble::as_tibble(df)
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

.check_manual <- function(new, manual_ids, old_manual_ids = NULL) {
  manual_ids <- tibble::as_tibble(manual_ids) |> .convert_ids()
  ids <- intersect(overwrite_ids(), names(manual_ids))
  long <- function(m) {
    m |>
      dplyr::select(
        tidyselect::any_of(c("gsis_id", "key")),
        tidyselect::all_of(ids)
      ) |>
      dplyr::mutate(dplyr::across(tidyselect::all_of(ids), as.character)) |>
      tidyr::pivot_longer(
        tidyselect::all_of(ids),
        names_to = "id_type",
        values_to = "value"
      ) |>
      dplyr::filter(!is.na(value))
  }
  entries <- long(manual_ids)
  known_entry <- if (!is.null(old_manual_ids)) {
    old_entries <- long(tibble::as_tibble(old_manual_ids) |> .convert_ids())
    paste(entries$gsis_id, entries$id_type, entries$value) %in%
      paste(old_entries$gsis_id, old_entries$id_type, old_entries$value)
  } else {
    rep(FALSE, nrow(entries))
  }
  known_key <- if (!is.null(old_manual_ids)) {
    manual_ids$gsis_id %in% old_manual_ids$gsis_id
  } else {
    rep(FALSE, nrow(manual_ids))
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

  # two entries for the same player: only one of them applies. Entries for a
  # placeholder and the new gsis_id of a player are a warning only:
  # .manual_keys() applies the entry of the new gsis_id, and the duplicate can
  # appear through a data change alone, without a change of the file.
  keys <- .translate_key(manual_ids$gsis_id, new)
  dup_key <- keys %in% keys[duplicated(keys)]
  dup_gsis <- manual_ids$gsis_id %in%
    manual_ids$gsis_id[duplicated(manual_ids$gsis_id)]

  # keys that don't exist in the data do nothing (typo?)
  unknown_key <- !keys %in% new$key

  # the same ID assigned to more than one player
  assigned <- entries[entries$value != "", ]
  dup_value <- paste(assigned$id_type, assigned$value) %in%
    paste(assigned$id_type, assigned$value)[duplicated(paste(
      assigned$id_type,
      assigned$value
    ))]

  formats <- .id_formats()
  invalid <- entries$value != "" &
    !mapply(\(v, t) grepl(formats[[t]], v), entries$value, entries$id_type)

  # every entry must be applied (catches data that was built without
  # overwrites)
  translated <- manual_ids |>
    dplyr::mutate(key = .manual_keys(manual_ids, new)) |>
    dplyr::filter(!is.na(key)) |>
    long()
  lookup <- new |>
    dplyr::select("key", tidyselect::any_of(ids)) |>
    tidyr::pivot_longer(
      -"key",
      names_to = "id_type",
      values_to = "actual"
    )
  applied <- translated |>
    dplyr::inner_join(lookup, by = c("key", "id_type")) |>
    dplyr::mutate(
      expected = dplyr::na_if(value, ""),
      ok = (is.na(expected) & is.na(actual)) |
        (!is.na(expected) & !is.na(actual) & expected == actual)
    )
  not_applied <- applied[!applied$ok, ]

  dplyr::bind_rows(
    .check_row(
      "manual_duplicated_keys",
      NA_character_,
      status(dup_key, known_key | !dup_gsis),
      sum(dup_key),
      paste(
        sum(dup_key),
        "entries for a player who has another entry (gsis_id listed twice, or",
        "both the placeholder and the new gsis_id)"
      ),
      manual_ids[dup_key, ]
    ),
    .check_row(
      "manual_unknown_keys",
      NA_character_,
      # harmless, the entry does nothing (yet). Often players that are not in
      # the released data yet.
      if (any(unknown_key)) "warning" else "pass",
      sum(unknown_key),
      paste(
        sum(unknown_key),
        "entries with a gsis_id that doesn't exist in the data"
      ),
      manual_ids[unknown_key, ]
    ),
    .check_row(
      "manual_duplicated_ids",
      NA_character_,
      status(dup_value, known_entry[entries$value != ""]),
      sum(dup_value),
      paste(sum(dup_value), "entries assign an ID that another entry assigns"),
      assigned[dup_value, ]
    ),
    .check_row(
      "manual_invalid_ids",
      NA_character_,
      status(invalid, known_entry),
      sum(invalid),
      paste(sum(invalid), "entries with an invalid ID"),
      entries[invalid, ]
    ),
    .check_row(
      "manual_not_applied",
      NA_character_,
      if (nrow(not_applied) > 0) "error" else "pass",
      nrow(not_applied),
      paste(nrow(not_applied), "entries are not reflected in the data"),
      not_applied |> dplyr::select(gsis_id, id_type, expected, actual)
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

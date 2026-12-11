# Reconcile ID Mappings ----------------------------------------------------
#
# ID mappings (PFR, ESPN) are created by joining names and other variables.
# Historically, the daily workflow only filled missing IDs, i.e. a wrong match
# could never be corrected automatically, and a full rebuild threw away good
# matches that the current join logic can't reproduce anymore.
#
# Reconciling combines both: every run computes a complete fresh mapping and
# merges it with the previously released mapping.
#
# 1. Previous matches are re-checked with the same plausibility rules as fresh
#    matches (era, birth date, ID still available in the source). Matches that
#    fail the check are dropped.
# 2. Fresh and previous candidates are ranked by the strength of the method
#    that created them. Within the same strength, a match found by both runs
#    beats a previous-only match, which beats a fresh-only match (stability).
# 3. Candidates are assigned level by level. A player and an ID can only be
#    assigned once. Ambiguous candidates of a level (a player with multiple IDs
#    or an ID with multiple players) are not assigned at all.
#
# Players are identified by their key (see .player_key()), not the gsis_id: the
# key doesn't change when a player without gsis_id gets one.
#
# The result is a one-to-one mapping plus a report that explains every change
# compared to the previous mapping.

# Strength of match methods. "legacy" is used for previously released matches
# without a recorded method.
.match_strength <- function(method) {
  strong <- c(
    "name_rookie_season",
    "full_name_dob",
    "last_name_dob",
    "first_name_dob"
  )
  medium <- c("full_name_jersey", "full_name_weight", "legacy")
  dplyr::case_when(
    is.na(method) ~ NA_integer_,
    method %in% strong ~ 3L,
    method %in% medium ~ 2L,
    TRUE ~ 1L
  )
}

.id_mode <- function(rebuild_env) {
  rebuild <- tolower(Sys.getenv(rebuild_env, "false")) %in% c("true", "1")
  if (rebuild) "rebuild" else "reconcile"
}

# @param fresh tibble with key, id, method
# @param previous tibble with key, id, method, drop_reason (NA = valid)
# @param keep_previous if FALSE, previous matches are only used for reporting
# @param reserved tibble with key, id of manual overwrites. An ID that the
#   manual overwrite file assigns to a player is never matched automatically
#   to another player. Otherwise the overwrite would create a duplicate.
.reconcile_ids <- function(
  fresh,
  previous,
  keep_previous = TRUE,
  reserved = NULL
) {
  reserved_conflict <- function(df) {
    if (is.null(reserved) || nrow(reserved) == 0) {
      return(rep(FALSE, nrow(df)))
    }
    pair <- paste(df$key, df$id)
    df$id %in% reserved$id & !pair %in% paste(reserved$key, reserved$id)
  }

  fresh <- fresh |>
    dplyr::filter(!is.na(id), id != "") |>
    dplyr::select(key, id, method)
  fresh <- fresh[!reserved_conflict(fresh), ]
  previous <- previous |>
    dplyr::filter(!is.na(id), id != "") |>
    dplyr::mutate(method = dplyr::coalesce(method, "legacy")) |>
    dplyr::select(key, id, method, drop_reason)
  previous$drop_reason[
    is.na(previous$drop_reason) & reserved_conflict(previous)
  ] <-
    "id_reserved_by_manual_overwrite"

  valid_previous <- if (isTRUE(keep_previous)) {
    previous |>
      dplyr::filter(is.na(drop_reason)) |>
      dplyr::select(key, id, method)
  } else {
    previous[0, c("key", "id", "method")]
  }

  candidates <- dplyr::full_join(
    fresh,
    valid_previous,
    by = c("key", "id"),
    suffix = c("_fresh", "_previous")
  ) |>
    dplyr::mutate(
      origin = dplyr::case_when(
        !is.na(method_fresh) & !is.na(method_previous) ~ "both",
        !is.na(method_previous) ~ "previous",
        TRUE ~ "fresh"
      ),
      strength = pmax(
        .match_strength(method_fresh),
        .match_strength(method_previous),
        na.rm = TRUE
      ),
      # a fresh method is the better documentation of why a match exists
      method = dplyr::coalesce(method_fresh, method_previous),
      origin_rank = match(origin, c("both", "previous", "fresh"))
    ) |>
    dplyr::arrange(dplyr::desc(strength), origin_rank, key)

  levels <- candidates |>
    dplyr::distinct(strength, origin_rank)

  assigned <- candidates[0, ]
  ambiguous <- character()
  for (i in seq_len(nrow(levels))) {
    level <- candidates |>
      dplyr::filter(
        strength == levels$strength[i],
        origin_rank == levels$origin_rank[i],
        !key %in% assigned$key,
        !id %in% assigned$id
      )
    # count both directions before dropping anything, otherwise dropping one
    # side of a conflict would make the other side look unique
    is_ambiguous <- level$key %in%
      level$key[duplicated(level$key)] |
      level$id %in% level$id[duplicated(level$id)]
    ambiguous <- c(ambiguous, paste(level$key, level$id)[is_ambiguous])
    assigned <- dplyr::bind_rows(assigned, level[!is_ambiguous, ])
  }

  mapping <- assigned |>
    dplyr::select(key, id, method, origin) |>
    dplyr::arrange(key)

  report <- dplyr::full_join(
    previous |> dplyr::select(key, previous_id = id, drop_reason),
    mapping |> dplyr::select(key, new_id = id, method, origin),
    by = "key"
  ) |>
    dplyr::mutate(
      status = dplyr::case_when(
        is.na(previous_id) ~ "added",
        is.na(new_id) ~ "removed",
        previous_id == new_id ~ "kept",
        TRUE ~ "changed"
      ),
      reason = dplyr::case_when(
        status %in% c("kept", "added") ~ NA_character_,
        !is.na(drop_reason) ~ drop_reason,
        !isTRUE(keep_previous) ~ "rebuild",
        paste(key, previous_id) %in% ambiguous ~ "ambiguous",
        TRUE ~ "conflict_with_stronger_match"
      )
    ) |>
    dplyr::select(
      key,
      previous_id,
      new_id,
      status,
      reason,
      method,
      origin
    ) |>
    dplyr::arrange(status, key)

  list(mapping = mapping, report = report)
}

# IDs that the manual overwrite file assigns to players (empty strings remove
# IDs and are not reserved).
.manual_reserved_ids <- function(
  id_col,
  basis,
  manual_ids = players_manual_ids_fetch()
) {
  if (!id_col %in% names(manual_ids)) {
    return(tibble::tibble(key = character(), id = character()))
  }
  tibble::tibble(
    key = .translate_key(manual_ids$gsis_id, basis),
    id = as.character(manual_ids[[id_col]])
  ) |>
    dplyr::filter(!is.na(id), id != "")
}

.reconcile_report_summary <- function(report, label) {
  counts <- table(factor(
    report$status,
    levels = c("kept", "added", "changed", "removed")
  ))
  cli::cli_alert_info(
    "{label} reconcile: {counts[['kept']]} kept, {counts[['added']]} added, \\
    {counts[['changed']]} changed, {counts[['removed']]} removed."
  )
  reasons <- report |>
    dplyr::filter(!is.na(reason)) |>
    dplyr::count(reason, sort = TRUE)
  if (nrow(reasons) > 0) {
    cli::cli_bullets(rlang::set_names(
      paste0(reasons$reason, ": ", reasons$n),
      rep("*", nrow(reasons))
    ))
  }
  invisible(report)
}

# Load the previously released mapping and translate it to player keys.
# Mappings released before the switch to the key only list the gsis_id, see
# .translate_key().
#
# If the previous mapping is `required` (reconcile mode), a failed download
# aborts. Continuing without it would silently turn the run into a rebuild and
# the released result would lose all matches that only the previous run had.
.previous_mapping <- function(
  type,
  id_col,
  method_col,
  basis,
  required = TRUE
) {
  # the released mapping, never the output of an earlier dry run
  previous <- tryCatch(
    players_download(type, local_first = FALSE),
    error = function(e) {
      if (isTRUE(required)) {
        cli::cli_abort(
          "Couldn't load the previous {.val {type}} mapping. Refusing to \\
          reconcile without it because previous matches would be lost. \\
          Use the rebuild mode to start from scratch.",
          parent = e
        )
      }
      cli::cli_alert_warning(
        "Couldn't load previous {.val {type}} mapping. Starting from scratch."
      )
      NULL
    }
  )
  if (is.null(previous) || nrow(previous) == 0) {
    return(tibble::tibble(
      key = character(),
      id = character(),
      method = character()
    ))
  }
  if (!method_col %in% names(previous)) {
    previous[[method_col]] <- NA_character_
  }

  tibble::tibble(
    key = .mapping_key(previous, basis),
    id = as.character(previous[[id_col]]),
    method = previous[[method_col]]
  ) |>
    dplyr::filter(!is.na(id), id != "")
}

# Player keys of a released mapping (gsis_id, and esb_id since the switch to
# the key)
.mapping_key <- function(mapping, basis) {
  esb_ids <- if ("esb_id" %in% names(mapping)) mapping$esb_id else NA_character_
  .translate_key(mapping$gsis_id, basis, esb_ids)
}

# The released mapping lists gsis_id and esb_id. The key is derived again.
.mapping_release <- function(mapping, basis, id_col, method_col) {
  ids <- tibble::tibble(
    key = .player_key(basis),
    gsis_id = basis$gsis_id,
    esb_id = basis$esb_id
  )
  out <- mapping |>
    dplyr::left_join(ids, by = "key") |>
    dplyr::select(gsis_id, esb_id, id, method) |>
    dplyr::arrange(gsis_id)
  names(out)[3:4] <- c(id_col, method_col)
  out
}

# gsis_id of the player as context in the reconcile report
.report_with_gsis <- function(report, basis) {
  report |>
    dplyr::left_join(
      tibble::tibble(key = .player_key(basis), gsis_id = basis$gsis_id),
      by = "key"
    ) |>
    dplyr::relocate(gsis_id, .after = key)
}

# Abort if the source lost a large share of previously matched IDs. This
# protects the mapping from a broken or truncated source download.
.check_source_coverage <- function(
  previous_ids,
  source_ids,
  label,
  max_missing = 0.05
) {
  if (length(previous_ids) == 0) {
    return(invisible(TRUE))
  }
  missing_share <- mean(!previous_ids %in% source_ids)
  if (missing_share > max_missing) {
    cli::cli_abort(
      "{round(100 * missing_share, 1)}% of previously matched {label} IDs are \\
      missing in the {label} source. The source is probably incomplete. \\
      Refusing to continue."
    )
  }
  invisible(TRUE)
}

.save_reconcile_report <- function(report, label) {
  dir <- .dry_run_dir()
  if (is.null(dir)) {
    return(invisible(NULL))
  }
  out_dir <- .ensure_dir(file.path(dir, "reports"))
  path <- file.path(out_dir, paste0(label, "_reconcile_report.csv"))
  utils::write.csv(report, path, row.names = FALSE, na = "")
  cli::cli_alert_info("Dry run: saved reconcile report to {.path {path}}")
  invisible(path)
}

# Abort if a run changes or removes a large share of previous matches. That
# usually means broken input data. Set the environment variable
# PLAYERS_MAX_CHANGE_SHARE to accept larger changes on purpose.
.check_reconcile_changes <- function(
  report,
  label,
  max_change_share = .max_change_share()
) {
  previous <- sum(!is.na(report$previous_id))
  lost <- sum(report$status %in% c("changed", "removed"))
  share <- lost / max(previous, 1)
  if (share > max_change_share) {
    cli::cli_abort(
      "{label} reconcile changed or removed {lost} of {previous} previous \\
      matches ({round(100 * share, 2)}%), more than the limit of \\
      {round(100 * max_change_share, 2)}%. Refusing to release. Set \\
      {.envvar PLAYERS_MAX_CHANGE_SHARE} to accept this."
    )
  }
  invisible(report)
}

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
# 3. Candidates are assigned level by level. A gsis_id and an ID can only be
#    assigned once. Ambiguous candidates of a level (a gsis_id with multiple IDs
#    or an ID with multiple gsis_ids) are not assigned at all.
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

# @param fresh tibble with gsis_id, id, method
# @param previous tibble with gsis_id, id, method, drop_reason (NA = valid)
# @param keep_previous if FALSE, previous matches are only used for reporting
# @param reserved tibble with gsis_id, id of manual overwrites. An ID that the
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
    key <- paste(df$gsis_id, df$id)
    df$id %in% reserved$id & !key %in% paste(reserved$gsis_id, reserved$id)
  }

  fresh <- fresh |>
    dplyr::filter(!is.na(id), id != "") |>
    dplyr::select(gsis_id, id, method)
  fresh <- fresh[!reserved_conflict(fresh), ]
  previous <- previous |>
    dplyr::filter(!is.na(id), id != "") |>
    dplyr::mutate(method = dplyr::coalesce(method, "legacy")) |>
    dplyr::select(gsis_id, id, method, drop_reason)
  previous$drop_reason[
    is.na(previous$drop_reason) & reserved_conflict(previous)
  ] <-
    "id_reserved_by_manual_overwrite"

  valid_previous <- if (isTRUE(keep_previous)) {
    previous |>
      dplyr::filter(is.na(drop_reason)) |>
      dplyr::select(gsis_id, id, method)
  } else {
    previous[0, c("gsis_id", "id", "method")]
  }

  candidates <- dplyr::full_join(
    fresh,
    valid_previous,
    by = c("gsis_id", "id"),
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
    dplyr::arrange(dplyr::desc(strength), origin_rank, gsis_id)

  levels <- candidates |>
    dplyr::distinct(strength, origin_rank)

  assigned <- candidates[0, ]
  ambiguous <- character()
  for (i in seq_len(nrow(levels))) {
    level <- candidates |>
      dplyr::filter(
        strength == levels$strength[i],
        origin_rank == levels$origin_rank[i],
        !gsis_id %in% assigned$gsis_id,
        !id %in% assigned$id
      )
    # count both directions before dropping anything, otherwise dropping one
    # side of a conflict would make the other side look unique
    is_ambiguous <- level$gsis_id %in%
      level$gsis_id[duplicated(level$gsis_id)] |
      level$id %in% level$id[duplicated(level$id)]
    ambiguous <- c(ambiguous, paste(level$gsis_id, level$id)[is_ambiguous])
    assigned <- dplyr::bind_rows(assigned, level[!is_ambiguous, ])
  }

  mapping <- assigned |>
    dplyr::select(gsis_id, id, method, origin) |>
    dplyr::arrange(gsis_id)

  report <- dplyr::full_join(
    previous |> dplyr::select(gsis_id, previous_id = id, drop_reason),
    mapping |> dplyr::select(gsis_id, new_id = id, method, origin),
    by = "gsis_id"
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
        paste(gsis_id, previous_id) %in% ambiguous ~ "ambiguous",
        TRUE ~ "conflict_with_stronger_match"
      )
    ) |>
    dplyr::select(
      gsis_id,
      previous_id,
      new_id,
      status,
      reason,
      method,
      origin
    ) |>
    dplyr::arrange(status, gsis_id)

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
    return(tibble::tibble(gsis_id = character(), id = character()))
  }
  tibble::tibble(
    gsis_id = .translate_placeholder_gsis(manual_ids$gsis_id, basis),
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

# Load the previously released mapping and translate gsis IDs. Players without
# a gsis_id are listed with their esb_id until the NFL assigns a gsis_id. Once
# that happens, the mapping is moved to the new gsis_id.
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
      gsis_id = character(),
      id = character(),
      method = character()
    ))
  }
  if (!method_col %in% names(previous)) {
    previous[[method_col]] <- NA_character_
  }

  tibble::tibble(
    gsis_id = .translate_placeholder_gsis(previous$gsis_id, basis),
    id = as.character(previous[[id_col]]),
    method = previous[[method_col]]
  ) |>
    dplyr::filter(!is.na(id), id != "")
}

# Translate gsis IDs that are actually esb_ids (placeholders for players
# without a gsis_id) to the gsis_id that the player got later.
.translate_placeholder_gsis <- function(gsis_ids, basis) {
  lookup <- basis |>
    dplyr::filter(!is.na(esb_id), gsis_id != esb_id) |>
    dplyr::distinct(esb_id, .keep_all = TRUE)
  lookup <- rlang::set_names(lookup$gsis_id, lookup$esb_id)
  translate <- !gsis_ids %in% basis$gsis_id & gsis_ids %in% names(lookup)
  gsis_ids[translate] <- unname(lookup[gsis_ids[translate]])
  gsis_ids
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

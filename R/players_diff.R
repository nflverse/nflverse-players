#' Compare Two Versions of Players Data
#'
#' Compares player IDs (and optionally other variables) of two versions of a
#' players table (e.g. the released `players_full` and the result of a dry run)
#' and lists every difference. Players are identified by their `esb_id`, or
#' their `gsis_id` if they have no `esb_id`. So a player who gets a `gsis_id`
#' is still the same player.
#' Use it to review the effect of code changes or a rebuild before anything
#' gets released.
#'
#' @param old,new Data frames with the variable `gsis_id`, optionally
#'   `esb_id`, and at least one of the variables listed in `ids`.
#' @param ids ID variables to compare. Variables missing in one of the tables
#'   are skipped.
#' @param vars Other variables to compare, e.g. `c("display_name",
#'   "birth_date")`. Their values are compared as text. Variables missing in
#'   one of the tables are skipped.
#' @param context Variables of `new` (or `old` if a row is missing in `new`)
#'   that are added to the output to make it easier to review changes.
#'
#' @return A tibble with one row per changed value and the variables
#'   `gsis_id` (of `new` if the player is in `new`), `id_type` (the compared
#'   variable), `old`, `new`, `change` (one of `"added"`, `"removed"`,
#'   `"changed"`, `"new_player"`, `"dropped_player"`) and the `context`
#'   variables.
#' @export
players_diff <- function(
  old,
  new,
  ids = setdiff(validate_ids(), "gsis_id"),
  vars = character(),
  context = c("display_name", "rookie_season", "last_season")
) {
  ids <- intersect(c(ids, vars), intersect(names(old), names(new)))
  old <- .with_key(old, new)
  new <- .with_key(new, old)

  long <- function(df) {
    df |>
      .convert_ids() |>
      dplyr::select("key", tidyselect::all_of(ids)) |>
      dplyr::mutate(dplyr::across(tidyselect::all_of(ids), as.character)) |>
      tidyr::pivot_longer(
        tidyselect::all_of(ids),
        names_to = "id_type",
        values_to = "value"
      ) |>
      dplyr::mutate(value = dplyr::na_if(value, ""))
  }

  compared <- dplyr::full_join(
    long(old),
    long(new),
    by = c("key", "id_type"),
    suffix = c("_old", "_new")
  ) |>
    dplyr::mutate(
      in_old = key %in% old$key,
      in_new = key %in% new$key
    ) |>
    dplyr::filter(
      !(is.na(value_old) & is.na(value_new)),
      is.na(value_old) | is.na(value_new) | value_old != value_new
    ) |>
    dplyr::mutate(
      change = dplyr::case_when(
        !in_old ~ "new_player",
        !in_new ~ "dropped_player",
        is.na(value_old) ~ "added",
        is.na(value_new) ~ "removed",
        TRUE ~ "changed"
      )
    ) |>
    dplyr::select(key, id_type, old = value_old, new = value_new, change)

  context <- setdiff(context, c("gsis_id", "key"))
  ctx <- dplyr::bind_rows(
    new |> dplyr::select("key", "gsis_id", tidyselect::any_of(context)),
    old |> dplyr::select("key", "gsis_id", tidyselect::any_of(context))
  ) |>
    dplyr::distinct(key, .keep_all = TRUE)

  compared |>
    dplyr::left_join(ctx, by = "key") |>
    dplyr::select(
      gsis_id,
      id_type,
      old,
      new,
      change,
      tidyselect::any_of(context)
    ) |>
    dplyr::arrange(id_type, change, gsis_id)
}

# Add the player key (see .player_key()) to `df`. The esb_id is only used if
# `other`, the data `df` is compared with, has it too.
.with_key <- function(df, other) {
  df <- tibble::as_tibble(df)
  if (!"esb_id" %in% names(other)) {
    df$key <- as.character(df$gsis_id)
  } else {
    df$key <- .player_key(df)
  }
  df
}

#' @rdname players_diff
#' @param diff Output of `players_diff()`.
#' @export
players_diff_summary <- function(diff) {
  diff |>
    dplyr::count(id_type, change) |>
    tidyr::pivot_wider(names_from = change, values_from = n, values_fill = 0L)
}

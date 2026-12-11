# Converts inst/players_manual_overwrite.json to the patch file
# inst/players_patches.dcf and the ID crosswalk inst/players_id_crosswalk.csv
# (plan in data-raw/plan_dcf_patches.md, step 4).
#
# - One record per value of the JSON. "" (remove the ID) becomes `to: NA`.
# - Keys are translated from gsis_id to esb_id. Players without esb_id keep
#   their gsis_id, a placeholder gsis_id is the esb_id.
# - nfl_id and pff_id values that fill a gap of the automatic data (or belong
#   to players that aren't in the data) go into the crosswalk: they are a bulk
#   import from dynastyprocess, not hand-made fixes. Everything else goes into
#   the patch file, with the commit that added the value as reason.
#
# build/pr_check.R sources this file with
# `options(json_to_dcf.functions_only = TRUE)` to convert the base version of
# the JSON while the base branch still has it.
#
# Run from the package root:
#   Rscript data-raw/json_to_dcf.R

json_to_patches <- function(json_file, basis) {
  json <- jsonlite::read_json(json_file, simplifyVector = TRUE) |>
    dplyr::mutate(dplyr::across(dplyr::everything(), as.character))
  ids <- intersect(
    c("pff_id", "pfr_id", "otc_id", "espn_id", "nfl_id"),
    names(json)
  )
  long <- json |>
    tidyr::pivot_longer(
      tidyselect::all_of(ids),
      names_to = "column",
      values_to = "to"
    ) |>
    dplyr::filter(!is.na(to))

  is_placeholder <- grepl("^[A-Z]{3}\\d{6}$", long$gsis_id)
  esb <- basis$esb_id[match(long$gsis_id, basis$gsis_id)]
  esb <- dplyr::coalesce(
    ifelse(is_placeholder, long$gsis_id, NA_character_),
    dplyr::na_if(esb, "")
  )
  patches <- tibble::tibble(
    esb_id = esb,
    gsis_id = ifelse(is.na(esb), long$gsis_id, NA_character_),
    column = long$column,
    from = NA_character_,
    to = dplyr::na_if(long$to, ""),
    reason = "migrated from players_manual_overwrite.json",
    evidence = NA_character_,
    source = "patch",
    json_gsis_id = long$gsis_id
  )
  key <- dplyr::coalesce(patches$esb_id, patches$gsis_id)
  patches[order(key, patches$column, method = "radix"), ]
}

# nfl_id and pff_id values that fill a gap of the automatic data. Needs the
# package loaded with pkgload::load_all() (internal functions).
crosswalk_rows <- function(patches, no_overwrites) {
  keys <- dplyr::coalesce(
    patches$esb_id,
    .translate_key(patches$gsis_id, no_overwrites)
  )
  row <- match(keys, .player_key(no_overwrites))
  auto <- rep(NA_character_, nrow(patches))
  for (col in c("nfl_id", "pff_id")) {
    i <- which(patches$column == col)
    auto[i] <- as.character(no_overwrites[[col]][row[i]])
  }
  patches$column %in% c("nfl_id", "pff_id") & !is.na(patches$to) & is.na(auto)
}

# The commit that added a value to the JSON (before and after it moved to
# inst/), as reason and evidence
commit_reasons <- function(patches) {
  paths <- c(
    "inst/players_manual_overwrite.json",
    "players_manual_overwrite.json"
  )
  # The first version (78e5137, e09e72b) was imported from dynastyprocess, see
  # data-raw/initial_manual_overwrite.R
  bulk <- c("78e5137", "e09e72b")
  needle <- ifelse(
    is.na(patches$to),
    paste0("\"", patches$json_gsis_id, "\""),
    patches$to
  )
  commits <- vapply(
    needle,
    \(x) {
      out <- system2(
        "git",
        c(
          "log",
          "--reverse",
          "--format=%h%x09%s",
          shQuote(paste0("-S", x)),
          "master",
          "--",
          paths
        ),
        stdout = TRUE
      )
      if (length(out) == 0) NA_character_ else out[1]
    },
    character(1)
  )
  hash <- sub("\t.*", "", commits)
  subject <- sub("^[^\t]*\t", "", commits)
  patches$reason <- dplyr::case_when(
    is.na(commits) ~ patches$reason,
    hash %in% bulk ~ paste(
      patches$reason,
      "(bulk import from dynastyprocess, see data-raw/initial_manual_overwrite.R)"
    ),
    TRUE ~ paste0(patches$reason, ", added in ", hash, ": ", subject)
  )
  patches$evidence <- ifelse(
    is.na(commits) | hash %in% bulk,
    NA_character_,
    paste0("https://github.com/nflverse/nflverse-players/commit/", hash)
  )
  patches
}

write_players_patches <- function(patches, file) {
  header <- c(
    "# Patches of single values of the players data, see \"Fix a wrong or",
    "# missing value\" in .github/CONTRIBUTING.md. One record per value, records",
    "# separated by an empty line and sorted by key (esb_id, or gsis_id for",
    "# players without esb_id), then column.",
    ""
  )
  fields <- c("esb_id", "gsis_id", "column", "from", "to", "reason", "evidence")
  records <- vapply(
    seq_len(nrow(patches)),
    \(i) {
      p <- patches[i, ]
      lines <- character()
      for (f in fields) {
        v <- p[[f]]
        if (!is.na(v)) {
          lines <- c(lines, paste0(f, ": ", v))
        } else if (
          f == "to" ||
            (f == "from" &&
              !p$column %in%
                c(
                  "pff_id",
                  "pfr_id",
                  "otc_id",
                  "espn_id",
                  "nfl_id"
                ))
        ) {
          lines <- c(lines, paste0(f, ": NA"))
        }
      }
      paste(lines, collapse = "\n")
    },
    character(1)
  )
  writeLines(c(header, paste(records, collapse = "\n\n")), file)
}

write_id_crosswalk <- function(patches, file) {
  utils::write.csv(
    patches[c("esb_id", "gsis_id", "column", "to")],
    file,
    row.names = FALSE,
    quote = FALSE,
    na = ""
  )
}

if (!isTRUE(getOption("json_to_dcf.functions_only"))) {
  pkgload::load_all(quiet = TRUE)
  basis <- players_download("basis", local_first = FALSE)
  no_overwrites <- players_download("no_overwrites", local_first = FALSE)

  patches <- json_to_patches("inst/players_manual_overwrite.json", basis)
  to_crosswalk <- crosswalk_rows(patches, no_overwrites)
  dcf <- commit_reasons(patches[!to_crosswalk, ])
  write_players_patches(dcf, "inst/players_patches.dcf")
  write_id_crosswalk(patches[to_crosswalk, ], "inst/players_id_crosswalk.csv")

  # Both files must read back to the same patches
  back <- players_patches(
    "inst/players_patches.dcf",
    "inst/players_id_crosswalk.csv"
  )
  stopifnot(
    nrow(back) == nrow(patches),
    setequal(.patch_id(back), .patch_id(patches))
  )
  cli::cli_alert_success(
    "{nrow(dcf)} patches and {sum(to_crosswalk)} crosswalk rows written."
  )
}

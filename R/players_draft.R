#' Release Players Draft File
#'
#' This function downloads yearly draft files from the release tag `draft`
#' in the nflverse-players repo, and summarizes the data (uses the latest season
#' of each player) to the players draft dataset. Yearly draft data is saved locally.
#' Set argument `overwrite` to `TRUE` to always download the latest data.
#' The function finishes by releasing the players draft data to the release tag
#' `players_components` of the nflverse-players repo.
#'
#' @param overwrite If `TRUE` overwrites all existing draft files in the
#' directory `./build/draft`.
#'
#' @return Returns the players draft dataset invisibly
#' @export
players_draft_release <- function(overwrite = !interactive()){
  draft_files <- .draft_download(overwrite = overwrite)
  draft <- purrr::map(draft_files, readRDS) |>
    purrr::list_rbind() |>
    dplyr::mutate(
      join_id = data.table::fifelse(is.na(esb_id), pfr_id, esb_id),
      pfr_id = NULL,
      esb_id = NULL
    )

  .players_save(
    draft,
    file_name = "players_draft",
    nflverse_type = "Draft Data",
    release_tag = "players_components",
    file_types = "rds",
    repo = "nflverse/nflverse-players"
  )

  invisible(draft)
}

#' Release Single Season Draft Data
#'
#' This function scrapes the PFR draft websites to obtain relevant draft data
#' by year of the draft. Currently it looks for the following information:
#' \itemize{
#'  \item{pfr_id (used to join the data to the players dataset)}
#'  \item{draft_year}
#'  \item{draft_round}
#'  \item{draft_pick}
#'  \item{draft_team}
#' }
#'
#' The function finishes by releasing a table with the above listed data to the
#' release tag `draft` of the nflverse-players repo.
#'
#' @param years One or more draft years to scrape data for. The function will
#' loop over a vector of years.
#'
#' @return `TRUE` invisibly
#' @export
.draft_release_season <- function(years){
  draft_dir <- file.path(getwd(), "build", "draft")
  .ensure_dir(draft_dir)

  # returns "failed_{year}" if the scrape failed
  file_paths <- purrr::map_chr(
    years,
    function(s, draft_dir) {
      save_to <- file.path(draft_dir, paste0("draft_", s, ".rds"))
      d <- purrr::possibly(
        # especially due to missing pfr_id <-> gsis_id mappings,
        # using pfr draft data wasn't satisfying. That's why we use api draft data
        # whenever possible, i.e. for all years 2008+
        if (s >= 2008) .draft_query else .draft_scrape,
        otherwise = .draft_template()
      )(s)
      if (any(is.na(d$draft_year))) {
        return(paste0("failed_", s))
      }
      saveRDS(d, save_to)
      save_to
    },
    draft_dir = draft_dir,
    .progress = FALSE
  )
  # failed scrapes returned failed_{year}". Capture them here for reporting and
  # drop the paths. Exit if no files are left
  # This happens, when we try to scrape a new draft where data isn't ready yet
  failed_years <- file_paths[grepl("failed_", file_paths)] |>
    sub("failed_", "", x = _) |>
    as.integer()
  file_paths <- file_paths[!grepl("failed_", file_paths)]

  if (length(failed_years) > 0){
    cli::cli_alert_warning(
      "Scraping {.val {failed_years}} draft data failed."
    )
  }
  if (length(file_paths) == 0) return(invisible(FALSE))

  .players_upload(
    file_paths,
    tag = "draft",
    repo = "nflverse/nflverse-players"
  )

  invisible(TRUE)
}

.draft_scrape <- function(year) {
  scrape_from <- file.path(
    "https://www.pro-football-reference.com/years",
    year,
    "draft.htm",
    fsep = "/"
  )
  cli::cli_progress_step(
    "Scraping {.url {scrape_from}}"
  )
  # Make sure PFR doesn't get mad at us
  Sys.sleep(3)

  undercover_response <- paste0(
    "https://www.pro-football-reference.com/years/",
    year,
    "/draft.htm"
  ) |>
    undercover::scrapeops_request(
      scrapeops_options = list(optimize_request = "TRUE")
    )

  raw_html <- attr(undercover_response, "response") |>
    httr::content(as = "text") |>
    xml2::read_html() |>
    xml2::xml_find_all("//table/tbody/tr[not(@class='thead')]")

  draft_round <- raw_html |>
    xml2::xml_find_all("./*[contains(concat(' ',normalize-space(@data-stat),' '),'draft_round')]") |>
    xml2::xml_text() |>
    as.integer()

  draft_pick <- raw_html |>
    xml2::xml_find_all("./*[contains(concat(' ',normalize-space(@data-stat),' '),'draft_pick')]") |>
    xml2::xml_text() |>
    as.integer()

  draft_team <- raw_html |>
    xml2::xml_find_all("./td[contains(concat(' ',normalize-space(@data-stat),' '),' team ')]") |>
    xml2::xml_text()

  pfr_id <- raw_html |>
    xml2::xml_find_all("./*[contains(concat(' ',normalize-space(@data-stat),' '),'player')]") |>
    xml2::xml_attr("data-append-csv")

  tbl <- tibble::tibble(
    pfr_id = pfr_id,
    draft_year = as.integer(year),
    draft_round = draft_round,
    draft_pick = draft_pick,
    draft_team = draft_team
  )

  cli::cli_progress_done()

  tbl
}

.draft_query <- function(year) {
  .check_private_package("nflapi")
  df <- nflapi::nflapi_draft_report(year = year)
  df |>
    dplyr::mutate(
      esb_id = .draft_extract_esb(person_id),
      draft_team = unname(team)
    ) |>
    dplyr::select(
      esb_id,
      draft_year = year,
      draft_round,
      draft_pick = draft_number_overall,
      draft_team
    )
}

.draft_extract_esb <- function(id_vec) {
  name_abbr <- gsisdecoder::decode_ids(id_vec) |> substr(1, 3)
  id_no <- stringr::str_remove_all(id_vec, "-") |>
    stringr::str_sub(11, 16)
  esb_id <- paste0(name_abbr, id_no)
  esb_id
}

.draft_template <- function(...){
  tibble::tibble(
    pfr_id = NA_character_,
    draft_year = NA_integer_,
    draft_round = NA_integer_,
    draft_pick = NA_integer_,
    draft_team = NA_character_
  )
}

.draft_download <- function(overwrite = !interactive()) {
  .download_release_files(
    tag = "draft",
    prefix = "draft_",
    seasons = seq(1974, nflreadr::most_recent_season(roster = TRUE)),
    dir = "draft",
    overwrite = overwrite
  )
}

# This is used to decide wether or not we should try to scrape draft data.
# The draft usually starts on a Thursday at the end of April, but it was as
# late as May 8-10 (2014). We run the scrapers from April 20th to May 20th.
.draft_date_range <- function(year = format(Sys.Date(), "%Y")){
  first_day <- as.Date(paste(year, "04", "20", sep = "-"))
  last_day <- as.Date(paste(year, "05", "20", sep = "-"))
  seq(first_day, last_day, by = 1)
}


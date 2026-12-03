# =============================================================================
# 01_collect_bfro_bc.R
# Collect British Columbia sighting reports from the BFRO geographic database
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# What this does
#   1. Reads the BFRO British Columbia listing page and extracts report IDs.
#   2. Visits each report page, one at a time, with a 5 to 10 second pause
#      between requests.
#   3. Keeps only: report ID, class, year, season, month, day, nearest town,
#      and coordinates (where an investigator has added them).
#   4. Appends each parsed row to data-raw/bfro_bc_reports.csv, so the
#      script can be stopped and rerun without repeating requests.
#
# What this deliberately does NOT keep
#   - Witness names ("Submitted by ...")
#   - Report narratives (OBSERVED, ALSO NOTICED, etc.), which are copyrighted
#   - Free-text location details and nearest road, which can include house
#     numbers. Coordinates are extracted from the location details and the
#     text itself is discarded.
#   - Raw HTML. Pages are parsed in memory and never written to disk.
#
# Access notes (checked 2026-12-03; see notes/data-sources.md)
#   - bfro.net has no robots.txt and no terms-of-use page.
#   - Output stays in data-raw/, which is gitignored. Point-level coordinates
#     are never published; the site uses generalised (gridded) locations.
#
# Run time: about 125 reports x 7.5 s average pause = roughly 15 to 20 min.
# =============================================================================

library(httr2)    # polite HTTP requests (user agent, retries)
library(rvest)    # HTML parsing
library(dplyr)
library(purrr)
library(stringr)
library(readr)

# ---- Settings ---------------------------------------------------------------

base_url    <- "https://www.bfro.net/GDB/"
listing_url <- paste0(base_url, "show_county_reports.asp?state=ca-bc")

out_file   <- "data-raw/bfro_bc_reports.csv"   # one row per report
fail_file  <- "data-raw/bfro_bc_failures.csv"  # IDs that could not be fetched

pause_min  <- 5    # seconds between requests (lower bound)
pause_max  <- 10   # seconds between requests (upper bound)

# Identify the project honestly in every request
user_agent <- paste(
  "bc-sasquatch species distribution modelling project",
  "(non-commercial research; github.com/emmabranch)"
)

# Rough bounding box for BC, used to sanity-check coordinates
bc_lat <- c(48.2, 60.1)
bc_lon <- c(-139.1, -114.0)

dir.create("data-raw", showWarnings = FALSE)

# ---- Helper: fetch one page politely ----------------------------------------

# BFRO pages declare charset=iso-8859-1 and are decoded by browsers as
# windows-1252. Reading them as UTF-8 fails on any page containing a degree
# sign or accented letter, so we read the raw bytes with the right encoding.
fetch_html <- function(url) {
  request(url) |>
    req_user_agent(user_agent) |>
    req_timeout(30) |>
    req_retry(max_tries = 3, backoff = function(i) 30 * i) |>  # wait 30, 60 s
    req_perform() |>
    resp_body_raw() |>
    read_html(encoding = "windows-1252")
}

# ---- Helper: pull report IDs from the BC listing page -----------------------
# The listing defaults to "Class A, B, & C Reports", so all classes appear.

get_report_ids <- function(listing_html) {
  listing_html |>
    html_elements("a") |>
    html_attr("href") |>
    str_subset("(?i)show_report\\.asp\\?id=\\d+") |>
    str_extract("(?i)(?<=id=)\\d+") |>
    as.integer() |>
    unique()
}

# ---- Helper: read a labelled field (e.g. "YEAR:") from a report page --------
# Report fields look like: <p><span class="field">YEAR:</span> 2020</p>

get_field <- function(report_html, label) {
  paras <- html_elements(report_html, "p")
  labels <- paras |> html_element("span.field") |> html_text2() |> str_squish()
  hit <- which(labels == label)
  if (length(hit) == 0) return(NA_character_)
  # Drop the label itself and tidy whitespace
  html_text2(paras[[hit[1]]]) |>
    str_remove(fixed(label)) |>
    str_squish()
}

# ---- Helper: extract coordinates from the location details text -------------
# Investigator notes use "Longitude/Latitude coordinates: 49.897, -117.379",
# i.e. latitude first despite the label. To be safe, assign each number by
# its range rather than its position, and flag anything unexpected.

# Degrees-minutes-seconds pattern, e.g. 50°50'14.83" N  or  120°03'20.36"W
# Also matches degrees and decimal minutes (50°50.25'). Seconds and the
# hemisphere letter are optional.
dms_pattern <- paste0(
  "(\\d{2,3})\\s*°\\s*",                 # degrees + degree sign
  "(\\d{1,2}(?:\\.\\d+)?)\\s*['’′]?\\s*",  # minutes
  "(?:(\\d{1,2}(?:\\.\\d+)?)\\s*[\"”″]|'')?\\s*",  # seconds (optional)
  "([NSEWnsew])?"                             # hemisphere (optional)
)

dms_to_decimal <- function(deg, min, sec, hemi) {
  sec <- ifelse(is.na(sec) | sec == "", 0, as.numeric(sec))
  dd  <- as.numeric(deg) + as.numeric(min) / 60 + sec / 3600
  ifelse(toupper(hemi) %in% c("S", "W"), -dd, dd)
}

parse_coords <- function(location_text) {
  empty <- tibble(lat = NA_real_, lon = NA_real_, coord_flag = "none")
  if (is.na(location_text)) return(empty)

  # 1. Decimal degrees, e.g. "49.897063, -117.379723"
  nums <- str_match(
    location_text,
    "(-?\\d{2,3}\\.\\d+)\\s*[,;/ ]\\s*(-?\\d{2,3}\\.\\d+)"
  )

  # 2. Degrees-minutes-seconds: needs two matches (latitude and longitude)
  if (is.na(nums[1, 1])) {
    dms <- str_match_all(location_text, dms_pattern)[[1]]
    if (nrow(dms) >= 2) {
      a <- dms_to_decimal(dms[1, 2], dms[1, 3], dms[1, 4], dms[1, 5])
      b <- dms_to_decimal(dms[2, 2], dms[2, 3], dms[2, 4], dms[2, 5])
      nums <- matrix(c(NA, a, b), nrow = 1)  # same shape as the decimal match
    }
  }

  if (is.na(nums[1, 2])) {
    # Text mentions coordinates but in a format we did not parse.
    # Word boundaries avoid false hits on words like "later" or "long".
    flag <- if (str_detect(location_text, "(?i)coordinat|\\blat\\b|latitude|longitude|\\bgps\\b|°")) {
      "text_unparsed"
    } else {
      "none"
    }
    return(mutate(empty, coord_flag = flag))
  }

  a <- as.numeric(nums[1, 2])
  b <- as.numeric(nums[1, 3])
  in_lat <- function(x) between(x, bc_lat[1], bc_lat[2])
  in_lon <- function(x) between(x, bc_lon[1], bc_lon[2])

  if (in_lat(a) && in_lon(b)) return(tibble(lat = a, lon = b, coord_flag = "ok"))
  if (in_lat(b) && in_lon(a)) return(tibble(lat = b, lon = a, coord_flag = "ok_swapped"))
  if (in_lat(a) && in_lon(-b)) return(tibble(lat = a, lon = -b, coord_flag = "sign_fixed"))

  # Parsed but outside BC: keep the raw values for manual review
  tibble(lat = a, lon = b, coord_flag = "outside_bc")
}

# ---- Helper: parse one report page into a single row ------------------------

parse_report <- function(report_html, id) {
  class <- report_html |>
    html_element("span.reportclassification") |>
    html_text2() |>
    str_extract("(?<=Class )[ABC]")

  location_text <- get_field(report_html, "LOCATION DETAILS:")

  bind_cols(
    tibble(
      report_id    = id,
      class        = class,
      year         = get_field(report_html, "YEAR:"),   # kept as text: values
      season       = get_field(report_html, "SEASON:"), # such as "1983 or 84"
      month        = get_field(report_html, "MONTH:"),  # are cleaned in step 3
      day          = get_field(report_html, "DATE:"),
      nearest_town = get_field(report_html, "NEAREST TOWN:")
    ),
    parse_coords(location_text)
  ) |>
    mutate(retrieved = as.character(Sys.Date()))
  # location_text goes out of scope here and is never saved
}

# ---- Main -------------------------------------------------------------------

main <- function() {
  message("Reading BC listing page")
  ids <- get_report_ids(fetch_html(listing_url))
  message(length(ids), " report IDs found on the listing page")

  # Resume: skip IDs already saved by an earlier run. Rows whose coordinates
  # could not be parsed are dropped and fetched again, so improvements to the
  # parser apply to them. Earlier failures are retried, so the old failure
  # log is cleared.
  done <- integer()
  if (file.exists(out_file)) {
    saved <- read_csv(out_file, show_col_types = FALSE) |>
      filter(coord_flag != "text_unparsed")
    write_csv(saved, out_file)
    done <- saved$report_id
  }
  if (file.exists(fail_file)) file.remove(fail_file)
  todo <- setdiff(ids, done)
  message(length(done), " already saved; ", length(todo), " to fetch")

  for (i in seq_along(todo)) {
    id <- todo[i]
    Sys.sleep(runif(1, pause_min, pause_max))  # polite pause before every request

    row <- tryCatch(
      parse_report(fetch_html(paste0(base_url, "show_report.asp?id=", id)), id),
      error = function(e) {
        write_csv(tibble(report_id = id, error = conditionMessage(e), when = as.character(Sys.time())),
                  fail_file, append = file.exists(fail_file))
        NULL
      }
    )

    if (!is.null(row)) {
      write_csv(row, out_file, append = file.exists(out_file))
    }
    message(sprintf("[%d/%d] report %d %s", i, length(todo), id,
                    if (is.null(row)) "FAILED" else paste0("class ", row$class, ", coords: ", row$coord_flag)))
  }

  # ---- Summary for the step 2 "done" check ----
  reports <- read_csv(out_file, show_col_types = FALSE)
  message("\nSaved reports: ", nrow(reports), " of ", length(ids), " listed")
  print(count(reports, class))
  print(count(reports, coord_flag))
  if (file.exists(fail_file)) message("Some requests failed: see ", fail_file, " and rerun to retry")
}

# Run the collection. (For testing the parsers only, set skip_main <- TRUE
# before sourcing this file.)
if (!exists("skip_main")) main()

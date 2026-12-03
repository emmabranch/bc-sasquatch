# =============================================================================
# 02_download_bfro_kmz.R
# Download BFRO's Google Earth file of all geocoded reports
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# What this does
#   Makes ONE request to bfro.net for AllBFROReports.kmz (about 551 KB on
#   2026-12-03), saves it in data-raw/, and unzips the map file (doc.kml)
#   so its contents can be checked.
#
# Why
#   The timothyrenner/bfro_sightings_data pipeline (MIT licence) takes its
#   coordinates from this file rather than from report pages. Only 5 of 125
#   BC report pages carry coordinates, so this file may give better BC
#   locations. What it contains is checked in the next step.
#
# Notes
#   - Output stays in data-raw/, which is gitignored and never published.
#   - The download date is recorded, since BFRO regenerates the file.
# =============================================================================

library(httr2)

kmz_url  <- "http://www.bfro.net/app/AllReportsKMZ.aspx"
kmz_file <- "data-raw/AllBFROReports.kmz"
kml_dir  <- "data-raw/bfro_kmz"

user_agent <- paste(
  "bc-sasquatch species distribution modelling project",
  "(non-commercial research; github.com/emmabranch)"
)

dir.create("data-raw", showWarnings = FALSE)

# ---- Download (single request) ----------------------------------------------

if (file.exists(kmz_file)) {
  message("Already downloaded: ", kmz_file, " (delete it to download again)")
} else {
  request(kmz_url) |>
    req_user_agent(user_agent) |>
    req_timeout(60) |>
    req_perform(path = kmz_file)
  message("Saved ", kmz_file, " (", round(file.size(kmz_file) / 1024), " KB)")
}

# Record when the file was retrieved
writeLines(as.character(Sys.Date()), file.path("data-raw", "AllBFROReports_retrieved.txt"))

# ---- Unzip ------------------------------------------------------------------
# A KMZ file is a zip archive containing a KML (XML) file, usually doc.kml

unzip(kmz_file, exdir = kml_dir)
message("Unzipped to ", kml_dir, ": ", paste(list.files(kml_dir), collapse = ", "))

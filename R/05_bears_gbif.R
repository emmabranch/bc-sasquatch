# =============================================================================
# 05_bears_gbif.R
# American black bear (Ursus americanus) occurrences from GBIF
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Why
#   Lozier et al. (2009) found the Sasquatch niche statistically
#   indistinguishable from the black bear's. Fitting the same model to bear
#   records lets us test niche overlap in BC and the Pacific Northwest.
#
# Steps
#   1. Request a GBIF download (needs GBIF_USER, GBIF_PWD, GBIF_EMAIL in
#      ~/.Renviron). The request is made once; its key is saved, so rerunning
#      the script reuses the same download instead of making a new one.
#      Filters applied by GBIF:
#        - taxon: Ursus americanus (GBIF backbone), all subspecies
#        - inside a box around BC, WA, and OR
#        - has coordinates, no geospatial issues flagged by GBIF
#        - occurrence status PRESENT, year 1970 or later
#        - basis of record: human observation, preserved specimen,
#          machine observation (camera traps), or occurrence
#          (excludes fossils and living specimens such as zoo animals)
#      iNaturalist records reach GBIF only once they are research grade.
#   2. Wait for GBIF to prepare the file (minutes, sometimes longer), then
#      download and import it.
#   3. Clean, matching the Sasquatch rules where they apply:
#        - assign to BC, WA, or OR (same boundaries and 5 km snap)
#        - coordinate uncertainty 10 km or less, or not given
#        - drop coordinates given to 1 decimal place or fewer (about 11 km)
#   4. Thin to one record per 5' cell.
#
# Output
#   data-raw/gbif/                      download zip and key (gitignored)
#   data-interim/bears_clean.csv        cleaned, unthinned
#   data-interim/bears_thinned.csv      one per 5' cell (model input)
#   data-interim/bears_flow.csv         exclusion counts by region
#   notes/gbif-bear-citation.txt        DOI and citation (goes in Git)
#
# Data licence: individual records are CC0, CC BY, or CC BY-NC; GBIF asks
# that the download DOI is cited (saved by this script).
# =============================================================================

library(rgbif)
library(dplyr)
library(readr)
library(tidyr)

source("R/00_config.R")
source("R/00_functions.R")

gbif_dir <- "data-raw/gbif"
key_file <- file.path(gbif_dir, "bear_download_key.txt")
out_dir  <- "data-interim"

min_year   <- 1970
max_unc_m  <- 10000
# Box around BC, WA, and OR (counter-clockwise WKT, as GBIF requires)
study_wkt <- "POLYGON((-139.2 41.9,-116.3 41.9,-116.3 60.1,-139.2 60.1,-139.2 41.9))"

dir.create(gbif_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, showWarnings = FALSE)

# ---- 1. Request the download (once) -----------------------------------------

if (!exists("bears_raw")) {   # (bears_raw is predefined only when testing)

  if (file.exists(key_file)) {
    dl_key <- readLines(key_file)[1]
    message("Reusing existing GBIF download: ", dl_key)
  } else {
    # From rgbif 3.9.0, name_backbone() and occ_download() both default to
    # the Catalogue of Life Extended Release (COL XR), whose keys are
    # alphanumeric (older versions use the legacy GBIF Backbone and numeric
    # keys). Either way the key and the download use the same taxonomy.
    taxon_key <- name_backbone(name = "Ursus americanus", rank = "species")$usageKey
    message("Taxon key for Ursus americanus: ", taxon_key,
            " (rgbif ", packageVersion("rgbif"), ")")
    writeLines(c(taxon_key, as.character(packageVersion("rgbif"))),
               file.path(gbif_dir, "bear_taxon_key.txt"))

    dl <- occ_download(
      pred("taxonKey", taxon_key),
      pred_within(study_wkt),
      pred("hasCoordinate", TRUE),
      pred("hasGeospatialIssue", FALSE),
      pred("occurrenceStatus", "PRESENT"),
      pred_gte("year", min_year),
      pred_in("basisOfRecord", c("HUMAN_OBSERVATION", "PRESERVED_SPECIMEN",
                                 "MACHINE_OBSERVATION", "OCCURRENCE")),
      format = "SIMPLE_CSV"
    )
    dl_key <- as.character(dl)
    writeLines(dl_key, key_file)
    message("Requested GBIF download: ", dl_key)
  }

  # ---- 2. Wait, download, import --------------------------------------------
  occ_download_wait(dl_key, status_ping = 30)
  zip_path <- occ_download_get(dl_key, path = gbif_dir, overwrite = FALSE)
  bears_raw <- occ_download_import(zip_path)

  # Save the citation so it can be committed and quoted on the site
  meta <- occ_download_meta(dl_key)
  writeLines(c(
    paste("GBIF download key:", dl_key),
    paste("DOI:", meta$doi),
    paste("Records:", meta$totalRecords),
    paste("Created:", meta$created),
    "",
    paste0("GBIF.org (", format(as.Date(meta$created), "%d %B %Y"),
           ") GBIF Occurrence Download https://doi.org/", meta$doi)
  ), "notes/gbif-bear-citation.txt")
}

message(nrow(bears_raw), " records in the GBIF download")

# ---- 3. Clean ---------------------------------------------------------------

# Number of decimal places, read from each coordinate as text. Trailing
# zeros are lost once values are numeric, so a few genuine 2-decimal
# records ending in 0 (e.g. 49.10) are also dropped; this errs on the side
# of caution.
n_decimals <- function(x) {
  s <- as.character(x)   # element by element, up to 15 significant digits
  ifelse(grepl("\\.", s), nchar(sub(".*\\.", "", s)), 0L)
}

b0 <- bears_raw |>
  transmute(
    gbif_id   = as.character(gbifID),
    lat       = as.numeric(decimalLatitude),
    lon       = as.numeric(decimalLongitude),
    unc_m     = as.numeric(coordinateUncertaintyInMeters),
    year      = as.integer(year),
    month     = as.integer(month),
    basis     = basisOfRecord,
    dataset   = datasetKey,
    licence   = license
  ) |>
  filter(!is.na(lat), !is.na(lon))

if (!exists("regions")) regions <- get_regions(regions_keep)

b1 <- assign_regions(b0, regions)
b2 <- filter(b1, is.na(unc_m) | unc_m <= max_unc_m)
b3 <- filter(b2, pmin(n_decimals(lat), n_decimals(lon)) >= 2)

bears_clean <- add_cell_id(b3)

# ---- 4. Thin ----------------------------------------------------------------
# Within a cell keep the record with the smallest stated uncertainty
# (unknown last), then the lowest GBIF ID for reproducibility.
bears_thinned <- thin_cells(bears_clean, coalesce(unc_m, Inf), gbif_id)

flow <- bind_rows(
  count(b1, region) |> mutate(step = "1. In BC, WA, or OR"),
  count(b2, region) |> mutate(step = "2. Uncertainty <= 10 km or not given"),
  count(b3, region) |> mutate(step = "3. Coordinates to 2+ decimal places"),
  count(bears_thinned, region) |> mutate(step = "4. Thinned to one per 5' cell")
) |>
  pivot_wider(names_from = region, values_from = n, values_fill = 0) |>
  select(step, any_of(c("BC", "WA", "OR"))) |>
  mutate(total = rowSums(across(any_of(c("BC", "WA", "OR")))))

write_csv(bears_clean,   file.path(out_dir, "bears_clean.csv"))
write_csv(bears_thinned, file.path(out_dir, "bears_thinned.csv"))
write_csv(flow,          file.path(out_dir, "bears_flow.csv"))

message("\nRecords in GBIF download (study box): ", nrow(b0))
message("\nInclusion flow:")
print(flow, width = Inf)
message("\nThinned records by basis of record:")
print(count(bears_thinned, basis, sort = TRUE))
message("\nThinned records by licence:")
print(count(bears_thinned, licence, sort = TRUE))

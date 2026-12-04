# =============================================================================
# 07_target_group_gbif.R
# Target-group background: where people observe and report mammals
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Why
#   Sasquatch reports come from places people go. A target-group background
#   (Phillips et al. 2009) draws background points from records of other
#   species collected by a similar process, so the model compares Sasquatch
#   locations with places people were looking, not with the whole landscape.
#   Here the target group is human observations of any wild mammal (mostly
#   iNaturalist research-grade records) in the same study area and years.
#
# Steps
#   1. One GBIF download (key saved; rerunning reuses it):
#        class Mammalia; human observations only; study box; has
#        coordinates; no geospatial issues; present; 1970 or later
#   2. Same cleaning as the Sasquatch and bear data: uncertainty 10 km or
#      less or not given; coordinates to 2+ decimal places; assigned to
#      BC, WA, or OR
#   3. Collapse to unique 5' cells (one representative record per cell)
#
# Output
#   data-raw/gbif/mammal_download_key.txt    (gitignored)
#   data-interim/tg_mammal_cells.csv         one row per occupied cell
#   data-interim/tg_mammal_flow.csv          counts by region
#   data-interim/tg_mammal_top_species.csv   most-recorded species
#   notes/gbif-mammal-citation.txt           DOI and citation (in Git)
# =============================================================================

library(rgbif)
library(dplyr)
library(readr)
library(tidyr)

source("R/00_config.R")
source("R/00_functions.R")

gbif_dir <- "data-raw/gbif"
key_file <- file.path(gbif_dir, "mammal_download_key.txt")
out_dir  <- "data-interim"

min_year  <- 1970
max_unc_m <- 10000
study_wkt <- "POLYGON((-139.2 41.9,-116.3 41.9,-116.3 60.1,-139.2 60.1,-139.2 41.9))"

dir.create(gbif_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, showWarnings = FALSE)

# ---- 1. Download (once) -----------------------------------------------------

if (!exists("tg_raw")) {   # (tg_raw is predefined only when testing)

  if (file.exists(key_file)) {
    dl_key <- readLines(key_file)[1]
    message("Reusing existing GBIF download: ", dl_key)
  } else {
    mammal_key <- name_backbone(name = "Mammalia", rank = "class")$usageKey
    message("Taxon key for Mammalia: ", mammal_key, " (rgbif ", packageVersion("rgbif"), ")")

    dl <- occ_download(
      pred("taxonKey", mammal_key),
      pred_within(study_wkt),
      pred("hasCoordinate", TRUE),
      pred("hasGeospatialIssue", FALSE),
      pred("occurrenceStatus", "PRESENT"),
      pred_gte("year", min_year),
      pred("basisOfRecord", "HUMAN_OBSERVATION"),
      format = "SIMPLE_CSV"
    )
    dl_key <- as.character(dl)
    writeLines(c(dl_key, mammal_key), key_file)
    message("Requested GBIF download: ", dl_key)
  }

  occ_download_wait(dl_key, status_ping = 30)
  zip_path <- occ_download_get(dl_key, path = gbif_dir, overwrite = FALSE)
  tg_raw <- occ_download_import(zip_path)

  meta <- occ_download_meta(dl_key)
  writeLines(c(
    paste("GBIF download key:", dl_key),
    paste("DOI:", meta$doi),
    paste("Records:", meta$totalRecords),
    paste("Created:", meta$created),
    "",
    paste0("GBIF.org (", format(as.Date(meta$created), "%d %B %Y"),
           ") GBIF Occurrence Download https://doi.org/", meta$doi)
  ), "notes/gbif-mammal-citation.txt")
}

message(nrow(tg_raw), " records in the GBIF download")

# ---- 2. Clean ---------------------------------------------------------------

n_decimals <- function(x) {
  s <- as.character(x)
  ifelse(grepl("\\.", s), nchar(sub(".*\\.", "", s)), 0L)
}

t0 <- tg_raw |>
  transmute(
    gbif_id = as.character(gbifID),
    species = species,
    lat     = as.numeric(decimalLatitude),
    lon     = as.numeric(decimalLongitude),
    unc_m   = as.numeric(coordinateUncertaintyInMeters)
  ) |>
  filter(!is.na(lat), !is.na(lon)) |>
  filter(is.na(unc_m) | unc_m <= max_unc_m) |>
  filter(pmin(n_decimals(lat), n_decimals(lon)) >= 2) |>
  add_cell_id()

# ---- 3. Collapse to cells, then assign regions ------------------------------
# Region assignment is done on one representative record per cell (the one
# with the smallest stated uncertainty), which is much faster than testing
# every record and gives the same cells.
cell_counts <- count(t0, cell_id, name = "n_records")

tg_cells <- t0 |>
  thin_cells(coalesce(unc_m, Inf), gbif_id) |>
  assign_regions(regions = if (exists("regions")) regions else get_regions(regions_keep)) |>
  left_join(cell_counts, by = "cell_id") |>
  select(cell_id, region, lon, lat, n_records)

flow <- tg_cells |>
  group_by(region) |>
  summarise(cells = n(), records = sum(n_records), .groups = "drop")

top_species <- t0 |>
  filter(cell_id %in% tg_cells$cell_id) |>
  count(species, sort = TRUE, name = "records") |>
  mutate(share = round(records / sum(records), 3)) |>
  slice_head(n = 20)

write_csv(tg_cells,    file.path(out_dir, "tg_mammal_cells.csv"))
write_csv(flow,        file.path(out_dir, "tg_mammal_flow.csv"))
write_csv(top_species, file.path(out_dir, "tg_mammal_top_species.csv"))

message("\nCleaned records: ", nrow(t0))
message("Occupied 5' cells by region:")
print(flow)
message("\nTop 10 species by records:")
print(head(top_species, 10))

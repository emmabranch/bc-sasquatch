# =============================================================================
# 14_downloads.R
# Files offered for download on the Map page
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Decided 2026-12-03 (see notes/decisions.md):
#   - Offer the two Sasquatch suitability maps, report counts, the niche
#     overlap results, and the citations.
#   - Do NOT offer the black bear map as a file: most bear records are
#     CC BY-NC. It is shown on the site only.
#   - Do NOT offer WorldClim layers: WorldClim's terms do not allow
#     redistribution without permission (worldclim.org/about.html).
#   - Licence for outputs: CC BY-NC 4.0. Both GBIF downloads (bear and
#     target-group mammals) carry CC BY-NC, and the outputs derive from them.
#   - No report coordinates anywhere: counts only, on a coarse grid.
#
# Output: data/downloads/ (published with the site)
# =============================================================================

library(terra)
library(dplyr)
library(readr)

out <- "data/downloads"
dir.create(out, recursive = TRUE, showWarnings = FALSE)

# ---- Suitability maps (GeoTIFF) ---------------------------------------------
# Stored as whole numbers 0 to 100 (cloglog suitability x 100), which keeps
# the files small; 255 marks cells outside the study area.

write_suit <- function(src, dest) {
  r <- round(rast(src) * 100)
  names(r) <- "suitability_0_100"
  writeRaster(r, file.path(out, dest), overwrite = TRUE, datatype = "INT1U",
              NAflag = 255, gdal = c("COMPRESS=DEFLATE"))
}
write_suit("data-interim/sasq_tgb_pred_pnw.tif",      "sasquatch_suitability_corrected.tif")
write_suit("data-interim/sasq_baseline_pred_pnw.tif", "sasquatch_suitability_uncorrected.tif")

# ---- Report counts (CSV) ------------------------------------------------------

invisible(file.copy("data/reports_per_year.csv", file.path(out, "reports_per_year.csv"), overwrite = TRUE))

# Counts on the same coarse grid as the map overlay (0.5 x 0.75 degrees)
read_csv("data-interim/occurrences_clean.csv", show_col_types = FALSE) |>
  mutate(lat_south = floor(lat / 0.5) * 0.5,
         lon_west  = floor(lon / 0.75) * 0.75) |>
  group_by(region, lat_south, lon_west) |>
  summarise(reports = n(), class_a = sum(class == "A"), class_b = sum(class == "B"),
            .groups = "drop") |>
  arrange(region, lat_south, lon_west) |>
  write_csv(file.path(out, "reports_by_grid_square.csv"))

# ---- Niche overlap results (CSV) ----------------------------------------------

invisible(file.copy("data-interim/overlap_summary.csv", file.path(out, "niche_overlap.csv"), overwrite = TRUE))

# ---- README with units, sources, and citations ---------------------------------

writeLines(c(
  "Where would Sasquatch live? Downloadable files",
  "Emma Branch, https://emmabranch.github.io/bc-sasquatch/",
  paste("Created:", Sys.Date()),
  "",
  "FILES",
  "sasquatch_suitability_corrected.tif",
  "  Main model: MaxEnt (maxnet) with target-group background. Values 0 to 100",
  "  (cloglog suitability x 100); 255 = outside the study area. 5 arc-minute grid,",
  "  WGS 84 (EPSG:4326). BC, Washington, and Oregon.",
  "sasquatch_suitability_uncorrected.tif",
  "  Same model with uniform random background (no observer bias correction).",
  "reports_per_year.csv",
  "  Class A and B BFRO reports in BC, Washington, and Oregon per year, 1970 to 2025.",
  "reports_by_grid_square.csv",
  "  Reports used in modelling, counted per square of 0.5 degrees latitude by",
  "  0.75 degrees longitude (lat_south and lon_west give the square's corner).",
  "niche_overlap.csv",
  "  Schoener's D and Warren's I between the Sasquatch and black bear models, in",
  "  geographic and environmental space, with equivalency and similarity test p-values.",
  "",
  "READ THIS FIRST",
  "Suitability values rank places by how closely their climate and terrain match the",
  "places where reports were made. They are not probabilities that a Sasquatch is present.",
  "No report locations are included; counts only, on a coarse grid.",
  "",
  "SOURCES AND CITATIONS",
  "Sasquatch reports: Bigfoot Field Researchers Organization, https://www.bfro.net/",
  "  (geographic database and Google Earth file of geocoded reports, retrieved 2026-12-03).",
  "Black bear records: GBIF.org (03 December 2026) GBIF Occurrence Download",
  "  https://doi.org/10.15468/dl.8b6be6",
  "Mammal records (target-group background): GBIF.org (03 December 2026) GBIF Occurrence",
  "  Download https://doi.org/10.15468/dl.248szf",
  "Climate and elevation: Fick, S.E. and Hijmans, R.J. (2017). WorldClim 2: new 1-km",
  "  spatial resolution climate surfaces for global land areas. International Journal",
  "  of Climatology 37(12): 4302-4315.",
  "Boundaries: Natural Earth (public domain).",
  "Precedent: Lozier, J.D., Aniello, P. and Hickerson, M.J. (2009). Predicting the",
  "  distribution of Sasquatch in western North America: anything goes with ecological",
  "  niche modelling. Journal of Biogeography 36(9): 1623-1627.",
  "  https://doi.org/10.1111/j.1365-2699.2009.02152.x",
  "",
  "LICENCE",
  "Model outputs and summary tables in this folder: CC BY-NC 4.0 (credit Emma Branch).",
  "They are derived from GBIF records licensed CC BY-NC, so non-commercial terms apply.",
  "Underlying data remain under their providers' terms (see sources above)."
), file.path(out, "README.txt"))

# ---- Summary ----------------------------------------------------------------------

f <- list.files(out, full.names = TRUE)
print(tibble(file = basename(f), kb = round(file.size(f) / 1024, 1)))

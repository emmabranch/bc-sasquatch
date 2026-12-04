# =============================================================================
# 13_map_data.R
# Export compact, publishable data for the interactive map
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Everything written here goes in data/map/ and is published with the site,
# so it contains no report coordinates. Report locations appear only as
# counts on a coarse grid (0.5 degrees latitude by 0.75 degrees longitude,
# about 55 by 55 km in southern BC).
#
# Output
#   data/map/grid.json      one entry per 5' study-area cell (columnar arrays):
#                           cell centre, region, suitability under each model
#                           (0 to 100), Sasquatch vs bear agreement class,
#                           wildlife-observation effort, and climate values
#   data/map/reports.json   report counts on the coarse grid
#   data/map/meta.json      thresholds, model settings, and sources
#
# Agreement classes use each model's 10th-percentile training presence
# threshold (the value exceeded by 90% of its own presences):
#   3 = suitable for both, 2 = Sasquatch only, 1 = bear only, 0 = neither
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)
library(jsonlite)

source("R/00_config.R")
source("R/00_functions.R")

out_dir <- "data/map"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

# ---- Rasters (all on the same 5' WorldClim grid) ----------------------------

env <- rast(env_file)[[env_vars]]
# (c() without argument names, so terra returns one multi-layer raster)
preds <- c(
  rast("data-interim/sasq_tgb_pred_pnw.tif"),
  rast("data-interim/sasq_baseline_pred_pnw.tif"),
  rast("data-interim/bear_tgb_pred_pnw.tif"),
  rast("data-interim/sasq_sens_waor_pred_pnw.tif")
)
names(preds) <- c("main", "base", "bear", "waor")

# Region of each cell as a number (1 BC, 2 WA, 3 OR); touches = TRUE keeps
# coastal cells. A numeric field avoids terra's category labels.
region_code <- c(BC = 1L, WA = 2L, OR = 3L)
regions <- if (exists("regions")) regions else get_regions(regions_keep)
regions$code <- unname(region_code[regions$region])
reg_r <- rasterize(vect(regions), env[[1]], field = "code", touches = TRUE)
names(reg_r) <- "region"

# Cell centres from cell numbers, then values (as.data.frame(xy = TRUE)
# does not return coordinates in every terra version)
stack <- c(preds, env, reg_r)
xy    <- xyFromCell(stack, seq_len(ncell(stack)))
cells <- bind_cols(tibble(lon = xy[, 1], lat = xy[, 2]),
                   as.data.frame(values(stack))) |>
  filter(!is.na(main), !is.na(region))
message("Study-area cells: ", nrow(cells))

# ---- Agreement classes ------------------------------------------------------

thr10 <- function(pred, pts) {
  v <- terra::extract(pred, pts[, c("lon", "lat")], ID = FALSE)[, 1]
  unname(quantile(v, 0.10, na.rm = TRUE))
}
sasq_pts <- read_csv(occ_main_file, show_col_types = FALSE)
bear_pts <- read_csv("data-interim/bears_thinned.csv", show_col_types = FALSE)
thr_main <- thr10(preds$main, sasq_pts)
thr_bear <- thr10(preds$bear, bear_pts)

cells <- cells |>
  mutate(agree = 2L * (main >= thr_main) + 1L * (bear >= thr_bear))
# 2*TRUE + 1*TRUE = 3 both; 2 Sasquatch only; 1 bear only; 0 neither

# ---- Wildlife-observation effort (target-group records per cell) -----------

tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  select(cell_id, n_records)
cells <- cells |>
  add_cell_id() |>
  left_join(tg, by = "cell_id") |>
  mutate(effort = coalesce(n_records, 0L))

# ---- Write the grid (columnar arrays keep the file small) -------------------

pct <- function(x) as.integer(round(100 * x))

# Cells are stored by column and row number on the 5' grid, which is much
# smaller than repeating coordinates. The map rebuilds the cell centre as
#   lon = x0 + col * res,  lat = y0 - row * res
res <- 1 / 12
x0  <- min(cells$lon)
y0  <- max(cells$lat)

grid <- list(
  res    = res,
  x0     = x0,
  y0     = y0,
  col    = as.integer(round((cells$lon - x0) / res)),
  row    = as.integer(round((y0 - cells$lat) / res)),
  region = as.integer(cells$region),
  main   = pct(cells$main),
  base   = pct(cells$base),
  bear   = pct(cells$bear),
  waor   = pct(cells$waor),
  agree  = cells$agree,
  effort = as.integer(cells$effort),
  t_warm = round(cells$bio10, 1),   # mean temperature of warmest quarter (C)
  t_cold = round(cells$bio6, 1),    # min temperature of coldest month (C)
  p_year = as.integer(round(cells$bio12)),  # annual precipitation (mm)
  p_summ = as.integer(round(cells$bio18)),  # precipitation of warmest quarter (mm)
  p_seas = as.integer(round(cells$bio15)),  # precipitation seasonality (CV, %)
  elev   = as.integer(round(cells$elev))    # elevation (m)
)
write_json(grid, file.path(out_dir, "grid.json"), auto_unbox = TRUE, digits = NA)

# ---- Report counts on the coarse grid ---------------------------------------

d_lat <- 0.5
d_lon <- 0.75
reports <- read_csv("data-interim/occurrences_clean.csv", show_col_types = FALSE) |>
  mutate(
    lat0 = floor(lat / d_lat) * d_lat,
    lon0 = floor(lon / d_lon) * d_lon
  ) |>
  group_by(lat0, lon0) |>
  summarise(n = n(), n_a = sum(class == "A"), .groups = "drop")

write_json(list(d_lat = d_lat, d_lon = d_lon,
                lat0 = reports$lat0, lon0 = reports$lon0,
                n = reports$n, n_a = reports$n_a),
           file.path(out_dir, "reports.json"), auto_unbox = TRUE, digits = NA)

# ---- Metadata ---------------------------------------------------------------

opt_of <- function(tag) {
  read_csv(file.path("data-interim", paste0(tag, "_results.csv")), show_col_types = FALSE) |>
    filter(!is.na(or.10p.avg)) |>
    filter(or.10p.avg == min(or.10p.avg)) |>
    filter(auc.val.avg == max(auc.val.avg)) |>
    slice(1) |>
    pull(tune.args) |>
    as.character()
}

meta <- list(
  created = as.character(Sys.Date()),
  thresholds = list(main = round(thr_main, 3), bear = round(thr_bear, 3)),
  models = list(main = opt_of("sasq_tgb"), base = opt_of("sasq_baseline"),
                bear = opt_of("bear_tgb"), waor = opt_of("sasq_sens_waor")),
  report_grid = "0.5 degrees latitude by 0.75 degrees longitude",
  sources = c(
    "Sasquatch reports: Bigfoot Field Researchers Organization (bfro.net)",
    "Black bear records: GBIF.org (03 December 2026) GBIF Occurrence Download https://doi.org/10.15468/dl.8b6be6",
    "Mammal records (wildlife recording effort): GBIF.org (03 December 2026) GBIF Occurrence Download https://doi.org/10.15468/dl.248szf",
    "Climate and elevation: WorldClim 2.1 (Fick and Hijmans 2017)",
    "Boundaries: Natural Earth"
  )
)
write_json(meta, file.path(out_dir, "meta.json"), auto_unbox = TRUE, pretty = TRUE)

# ---- Summary ----------------------------------------------------------------

sizes <- file.size(file.path(out_dir, c("grid.json", "reports.json", "meta.json")))
message("Written to ", out_dir, ": grid ", round(sizes[1] / 1024), " KB, reports ",
        round(sizes[2] / 1024), " KB, meta ", round(sizes[3] / 1024), " KB")
message("Thresholds (10th percentile of training presences): Sasquatch ",
        round(thr_main, 3), ", bear ", round(thr_bear, 3))
message("Agreement classes (cells): ")
print(table(agreement = factor(cells$agree, 0:3,
                               c("neither", "bear only", "Sasquatch only", "both")),
            region = factor(cells$region, 1:3, c("BC", "WA", "OR"))))
message("Report grid cells: ", nrow(reports), " (", sum(reports$n), " reports)")

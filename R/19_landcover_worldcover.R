# =============================================================================
# 19_landcover_worldcover.R
# Land cover predictors from ESA WorldCover 2021, summarised to the 5' grid
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Data
#   ESA WorldCover 10 m 2021 v200 (Zanaga et al. 2022,
#   doi:10.5281/zenodo.7254221), 3 x 3 degree Cloud Optimized GeoTIFF
#   tiles on the AWS Open Data registry:
#   https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021/map/
#   Licence: CC BY 4.0. Attribution for published maps:
#   "(c) ESA WorldCover project 2021 / Contains modified Copernicus Sentinel
#   data (2021) processed by ESA WorldCover consortium"
#
# Steps
#   1. Find the tiles that intersect BC, WA, and OR (from the WorldCover
#      tile grid).
#   2. For each tile, read the built-in overview at 2,250 x 2,250 pixels
#      (4.8 arc-seconds, about 150 m north-south) instead of the full
#      36,000 x 36,000 pixels at 10 m. With about 3,900 overview pixels
#      per 5' cell, class shares are estimated precisely enough for a
#      5' model. Saved locally in data-raw/worldcover/ (not in Git).
#   3. Per 5' cell (same grid as env_pnw_5m.tif), calculate:
#        tree   share of land pixels that are tree cover (class 10)
#        built  share of land pixels that are built-up (class 50)
#      Land pixels are all valid pixels except permanent water (80) and
#      no data (0). Shares run from 0 to 1.
#   4. Add the two layers to the environmental stack.
#
# Output
#   data-raw/worldcover/*.tif             overview tiles (local only)
#   data-interim/landcover_pnw_5m.tif     tree and built shares, 5' grid
#   data-interim/env_lc_pnw_5m.tif        env_pnw_5m.tif plus tree, built
#
# Not published: per-cell values. Only model outputs derived from them.
# Run time: depends on connection; about 50 tiles of a few MB each.
# =============================================================================

library(terra)
library(sf)
library(dplyr)

source("R/00_config.R")
source("R/00_functions.R")

wc_url  <- "https://esa-worldcover.s3.eu-central-1.amazonaws.com/v200/2021"
out_dir <- "data-raw/worldcover"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

env     <- rast(env_file)
regions <- get_regions(regions_keep)

# ---- 1. Tiles intersecting the study area -----------------------------------

grid_file <- file.path(out_dir, "esa_worldcover_grid.geojson")
if (!file.exists(grid_file)) {
  download.file(file.path(wc_url, "esa_worldcover_grid.geojson"), grid_file, mode = "wb")
}
tiles <- st_read(grid_file, quiet = TRUE)
sf_use_s2(FALSE)   # simple planar intersection is fine for tile selection
tiles <- tiles[lengths(st_intersects(tiles, st_transform(regions, st_crs(tiles)))) > 0, ]
message("Tiles intersecting BC, WA, and OR: ", nrow(tiles))

# ---- 2. Read each tile's overview -------------------------------------------

ovr_size <- 2250
tile_files <- character(0)
for (t in tiles$ll_tile) {
  src <- sprintf("/vsicurl/%s/map/ESA_WorldCover_10m_2021_v200_%s_Map.tif", wc_url, t)
  dst <- file.path(out_dir, sprintf("wc2021_%s_ovr%d.tif", t, ovr_size))
  if (!file.exists(dst)) {
    message("Reading ", t)
    # gdal_translate with -outsize uses the matching overview; nearest
    # neighbour keeps class codes intact
    sf::gdal_utils("translate", src, dst,
                   options = c("-outsize", ovr_size, ovr_size, "-r", "nearest",
                               "-co", "COMPRESS=DEFLATE"))
  }
  tile_files <- c(tile_files, dst)
}

# ---- 3. Class shares per 5' cell --------------------------------------------

shares_for_tile <- function(f) {
  r <- rast(f)
  land  <- !(r %in% c(0, 80))
  tree  <- ifel(land, r == 10, NA)
  built <- ifel(land, r == 50, NA)
  # snap = "near": tile edges fall on 5' cell edges; "in" can drop an edge
  # column through floating-point rounding
  target <- crop(env[[1]], r, snap = "near")
  # Average of 0/1 land pixels within each 5' cell = share of land pixels
  s <- resample(c(tree, built), target, method = "average")
  names(s) <- c("tree", "built")
  s
}

lc_parts <- lapply(tile_files, shares_for_tile)
lc <- do.call(merge, lc_parts)
lc <- extend(lc, env) |> crop(env) |> mask(env[[1]])
names(lc) <- c("tree", "built")
writeRaster(lc, "data-interim/landcover_pnw_5m.tif", overwrite = TRUE)

# ---- 4. Combined stack ------------------------------------------------------

env_lc <- c(env, lc)
writeRaster(env_lc, "data-interim/env_lc_pnw_5m.tif", overwrite = TRUE)

message("\nStudy-area cells with land cover values: ",
        sum(!is.na(values(lc[["tree"]]))), " of ", sum(!is.na(values(env[[1]]))))
print(summary(lc))

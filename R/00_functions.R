# =============================================================================
# 00_functions.R
# Shared helper functions for occurrence data
# Source at the top of a script: source("R/00_functions.R")
#
# (03_clean_occurrences.R predates this file and has its own copies of the
#  same logic; results are identical.)
# =============================================================================

library(sf)
library(dplyr)

# ---- Study-area regions -----------------------------------------------------
# BC, WA, and OR from Natural Earth (public domain), repaired for s2.
get_regions <- function(regions_keep) {
  rnaturalearth::ne_states(country = c("Canada", "United States of America"),
                           returnclass = "sf") |>
    filter(iso_3166_2 %in% names(regions_keep)) |>
    transmute(region = unname(regions_keep[iso_3166_2])) |>
    st_make_valid()
}

# ---- Assign each point to a region ------------------------------------------
# Points inside a region polygon get that region. Points outside all regions
# but within `buffer_m` of one (e.g. small coastal islands missed by the
# generalised coastline) get the nearest region. Others are dropped.
assign_regions <- function(df, regions, buffer_m = 5000) {
  pts <- st_as_sf(df, coords = c("lon", "lat"), crs = 4326, remove = FALSE)

  inside  <- st_join(pts, regions, join = st_within, left = TRUE)
  outside <- filter(inside, is.na(region)) |> select(-region)

  if (nrow(outside) > 0) {
    nearest <- st_nearest_feature(outside, regions)
    dist_m  <- as.numeric(st_distance(outside, regions[nearest, ], by_element = TRUE))
    outside$region <- ifelse(dist_m <= buffer_m, regions$region[nearest], NA)
  }

  bind_rows(filter(inside, !is.na(region)), outside) |>
    st_drop_geometry() |>
    filter(!is.na(region))
}

# ---- Grid cells and thinning ------------------------------------------------
# Cell index on the WorldClim 5 arc-minute grid (origin at 180 W, 90 N).
add_cell_id <- function(df, cells_per_deg = 12) {
  df |>
    mutate(
      cell_col = floor((lon + 180) * cells_per_deg),
      cell_row = floor((90 - lat) * cells_per_deg),
      cell_id  = paste(cell_row, cell_col, sep = "_")
    )
}

# Keep one record per cell. `priority` columns are sorted ascending, so put
# the preferred record first (e.g. smaller uncertainty).
thin_cells <- function(df, ...) {
  df |>
    arrange(cell_id, ...) |>
    distinct(cell_id, .keep_all = TRUE)
}

# =============================================================================
# 10_model_bear.R
# American black bear model, fitted exactly as the main Sasquatch model
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Method
#   - Presences: thinned GBIF black bear records (05_bears_gbif.R),
#     2,614 cells (BC 1,688, WA 519, OR 407)
#   - Background: the same target-group cells as the main Sasquatch model
#     (human observations of wild mammals, 07_target_group_gbif.R), so both
#     species are compared against the same record of where people look
#   - Predictors, candidates, spatial blocks, selection, and prediction:
#     run_enm() in R/00_enm_functions.R
#
# Output: data-interim/bear_tgb_* (see run_enm)
# Run time: likely 10 to 20 minutes (more presences than the Sasquatch model)
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

set.seed(2009)

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

has_env <- function(df) {
  complete.cases(terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE))
}

bears <- read_csv("data-interim/bears_thinned.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
bears <- bears[has_env(bears), ]
message("Bear presences used: ", nrow(bears))

tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg <- tg[has_env(tg), ]
message("Target-group background cells: ", nrow(tg))

if (!exists("skip_model")) {
  fit <- run_enm(bears, tg, env, tag = "bear_tgb", bc_vect = bc)
  message("\nBC summary:")
  print(summarise_bc(fit$pred_bc))
}

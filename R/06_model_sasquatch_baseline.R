# =============================================================================
# 06_model_sasquatch_baseline.R
# Baseline MaxEnt model for Sasquatch (no observer bias correction)
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Purpose
#   The reference model. Background points are sampled uniformly across the
#   study area, which assumes every cell was equally likely to be searched.
#   The bias-corrected model (08) is compared against this one.
#
# Method
#   - Presences: main thinned set (617 reports; BC 56, WA 396, OR 165)
#   - Background: 10,000 cells sampled at random from the study area
#   - Predictors: bio10, bio6, bio12, bio18, bio15, elev (R/00_config.R)
#   - Fitting, tuning, selection, and prediction: run_enm() in
#     R/00_enm_functions.R (maxnet; 20 candidates; spatial block CV;
#     lowest 10th-percentile omission, then highest validation AUC)
#
# Output: data-interim/sasq_baseline_* (see run_enm)
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

n_bg <- 10000
set.seed(2009)   # Lozier et al. year; fixes the background sample

# ---- Data -------------------------------------------------------------------

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)

# Drop presences in cells with no environmental data (e.g. coastal edge)
keep <- complete.cases(terra::extract(env, occ[, c("longitude", "latitude")], ID = FALSE))
message(sum(!keep), " presences dropped for missing environmental data")
occ <- occ[keep, ]
message("Presences used: ", nrow(occ))

# Uniform random background across the study area
bg <- spatSample(env[[1]], size = n_bg, method = "random",
                 na.rm = TRUE, xy = TRUE, values = FALSE) |>
  as.data.frame()
names(bg) <- c("longitude", "latitude")

# ---- Fit --------------------------------------------------------------------

if (!exists("skip_model")) {   # (skip_model is set only when testing)
  fit <- run_enm(occ, bg, env, tag = "sasq_baseline", bc_vect = bc)
  message("\nBC summary:")
  print(summarise_bc(fit$pred_bc))
}

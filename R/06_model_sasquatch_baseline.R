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
#   That assumption is almost certainly wrong (people report from roads,
#   campsites, and towns); the bias-corrected model in a later step is
#   compared against this one to show how much the map depends on it.
#
# Method
#   - Presences: main thinned set (617 reports; BC 56, WA 396, OR 165)
#   - Background: 10,000 cells sampled at random from the study area
#   - Predictors: bio10, bio6, bio12, bio18, bio15, elev (R/00_config.R)
#   - Algorithm: maxnet (MaxEnt as a penalised GLM; Phillips et al. 2017)
#   - Tuning with ENMeval 2: feature classes L, LQ, LQH, H crossed with
#     regularisation multipliers 0.5, 1, 2, 3, 4 (20 candidate models)
#   - Validation: spatial block cross-validation (4 blocks split by
#     latitude and longitude lines, balanced by number of presences)
#   - Selection (sequential criteria, Radosavljevic and Anderson 2014):
#     lowest 10th-percentile training omission rate on held-out blocks,
#     then highest validation AUC. AICc is reported for comparison.
#
# Output (data-interim/, gitignored)
#   sasq_baseline_enmeval.rds        full ENMeval object
#   sasq_baseline_results.csv        all 20 candidate models
#   sasq_baseline_pred_pnw.tif       cloglog suitability, whole study area
#   sasq_baseline_pred_bc.tif        cropped to BC
#   sasq_baseline_quickmap.png       diagnostic map only (not for the site;
#                                    site maps will use the project theme)
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)
library(ENMeval)
library(maxnet)

source("R/00_config.R")
source("R/00_functions.R")

out_dir <- "data-interim"
n_bg    <- 10000
set.seed(2009)   # Lozier et al. year; fixes background sample and blocks

tune_args <- list(fc = c("L", "LQ", "LQH", "H"), rm = c(0.5, 1, 2, 3, 4))

# ---- Data -------------------------------------------------------------------

env <- rast(env_file)[[env_vars]]

occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)

# Drop presences in cells with no environmental data (e.g. coastal edge)
occ_env <- terra::extract(env, occ[, c("longitude", "latitude")], ID = FALSE)
keep    <- complete.cases(occ_env)
message(sum(!keep), " presences dropped for missing environmental data")
occ <- occ[keep, ]
message("Presences used: ", nrow(occ), " (",
        paste(names(table(occ$region)), table(occ$region), sep = " ", collapse = ", "), ")")

# Uniform random background across the study area
bg <- spatSample(env[[1]], size = n_bg, method = "random",
                 na.rm = TRUE, xy = TRUE, values = FALSE) |>
  as.data.frame()
names(bg) <- c("longitude", "latitude")
message("Background points: ", nrow(bg))

# ---- Tune and evaluate ------------------------------------------------------

if (!exists("skip_model")) {   # (skip_model is set only when testing)

  # Fitting takes about 10 minutes, so reuse a saved fit if there is one.
  # Delete data-interim/sasq_baseline_enmeval.rds to refit from scratch.
  e_file <- file.path(out_dir, "sasq_baseline_enmeval.rds")
  if (file.exists(e_file)) {
    message("Reusing saved ENMeval fit: ", e_file)
    e <- readRDS(e_file)
  } else {
    e <- ENMevaluate(
      occs       = as.data.frame(occ[, c("longitude", "latitude")]),
      envs       = env,
      bg         = bg,
      algorithm  = "maxnet",
      partitions = "block",
      tune.args  = tune_args
    )
    saveRDS(e, e_file)
  }

  res <- eval.results(e)
  write_csv(res, file.path(out_dir, "sasq_baseline_results.csv"))

  # Presences per spatial block, to check the folds are usable
  # (ENMeval can drop duplicate presences within a cell; our data are
  # already thinned, so the lengths should match, but check before tabling)
  message("\nPresences per spatial block:")
  if (length(eval.occs.grp(e)) == nrow(occ)) {
    print(table(block = eval.occs.grp(e), region = occ$region))
  } else {
    print(table(block = eval.occs.grp(e)))
  }

  # ---- Select -----------------------------------------------------------------
  opt <- res |>
    filter(!is.na(or.10p.avg)) |>
    filter(or.10p.avg == min(or.10p.avg)) |>
    filter(auc.val.avg == max(auc.val.avg)) |>
    slice(1)

  message("\nSelected model: ", opt$tune.args)
  # (ENMeval returns a plain data frame, so convert to a tibble to print;
  #  CBI needs the ecospat package and is NA without it)
  print(opt |>
          select(tune.args, auc.train, auc.val.avg, auc.val.sd, auc.diff.avg,
                 or.10p.avg, or.mtp.avg, delta.AICc, ncoef) |>
          mutate(across(where(is.numeric), \(x) round(x, 3))) |>
          as_tibble(),
        width = Inf)
  message("\nLowest-AICc model for comparison: ",
          res$tune.args[which.min(res$AICc)])

  # ---- Predict ----------------------------------------------------------------
  # Predict from the selected model rather than reading e@predictions:
  # terra rasters stored inside an .rds file lose their data pointer when
  # read back in. maxnet clamps predictors to the training range by default.
  mod  <- eval.models(e)[[as.character(opt$tune.args)]]
  pred <- terra::predict(env, mod, type = "cloglog", na.rm = TRUE)
  names(pred) <- "suitability"
  saveRDS(mod, file.path(out_dir, "sasq_baseline_model.rds"))   # plain R object, safe to reload
  writeRaster(pred, file.path(out_dir, "sasq_baseline_pred_pnw.tif"), overwrite = TRUE)

  bc <- get_regions(regions_keep) |> filter(region == "BC") |> vect()
  pred_bc <- pred |> crop(bc, snap = "out") |> mask(bc, touches = TRUE)
  writeRaster(pred_bc, file.path(out_dir, "sasq_baseline_pred_bc.tif"), overwrite = TRUE)

  # Diagnostic map (terra defaults; not a site figure)
  png(file.path(out_dir, "sasq_baseline_quickmap.png"), width = 1400, height = 1000, res = 150)
  plot(pred, main = paste("Baseline Sasquatch suitability (cloglog),", opt$tune.args))
  points(occ$longitude, occ$latitude, pch = 20, cex = 0.3)
  dev.off()

  message("\nSaved predictions and diagnostic map in ", out_dir)
}

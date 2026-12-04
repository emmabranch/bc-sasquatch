# =============================================================================
# 00_enm_functions.R
# Shared model fitting, selection, and prediction (maxnet via ENMeval)
# Source in model scripts: source("R/00_enm_functions.R")
#
# Every model in the project goes through run_enm(), so baseline,
# bias-corrected, sensitivity, and black bear models are fitted, selected,
# and mapped identically.
# =============================================================================

library(terra)
library(dplyr)
library(readr)
library(ENMeval)
library(maxnet)

# Candidate settings: 4 feature classes x 5 regularisation multipliers
default_tune_args <- list(fc = c("L", "LQ", "LQH", "H"), rm = c(0.5, 1, 2, 3, 4))

# ---- run_enm ----------------------------------------------------------------
# occ: data frame with longitude, latitude (and optionally region)
# bg:  data frame with longitude, latitude
# env: SpatRaster of predictors
# tag: short name used for output files, e.g. "sasq_baseline"
#
# Fits all candidates with spatial block cross-validation, selects the model
# with the lowest 10th-percentile omission rate on held-out blocks (ties
# broken by highest validation AUC), predicts cloglog suitability, and saves:
#   <tag>_enmeval.rds, <tag>_results.csv, <tag>_model.rds,
#   <tag>_pred_pnw.tif, <tag>_pred_bc.tif, <tag>_quickmap.png
# A saved fit is reused if present; delete <tag>_enmeval.rds to refit.
run_enm <- function(occ, bg, env, tag, bc_vect,
                    out_dir = "data-interim",
                    tune_args = default_tune_args) {

  f <- function(x) file.path(out_dir, paste0(tag, x))

  # --- Fit (or reuse) ---
  if (file.exists(f("_enmeval.rds"))) {
    message("Reusing saved ENMeval fit: ", f("_enmeval.rds"))
    e <- readRDS(f("_enmeval.rds"))
  } else {
    if (!requireNamespace("ecospat", quietly = TRUE)) {
      warning("ecospat is not installed, so the Continuous Boyce Index will be NA")
    }
    e <- ENMevaluate(
      occs       = as.data.frame(occ[, c("longitude", "latitude")]),
      envs       = env,
      bg         = as.data.frame(bg[, c("longitude", "latitude")]),
      algorithm  = "maxnet",
      partitions = "block",
      tune.args  = tune_args
    )
    saveRDS(e, f("_enmeval.rds"))
  }

  res <- eval.results(e)
  write_csv(res, f("_results.csv"))

  # --- Blocks by region (check that folds are usable) ---
  message("\nPresences per spatial block:")
  grp <- eval.occs.grp(e)
  if ("region" %in% names(occ) && length(grp) == nrow(occ)) {
    print(table(block = grp, region = occ$region))
  } else {
    print(table(block = grp))
  }

  # --- Select ---
  opt <- res |>
    filter(!is.na(or.10p.avg)) |>
    filter(or.10p.avg == min(or.10p.avg)) |>
    filter(auc.val.avg == max(auc.val.avg)) |>
    slice(1)

  message("\n[", tag, "] selected model: ", opt$tune.args)
  print(opt |>
          select(tune.args, auc.train, auc.val.avg, auc.val.sd, auc.diff.avg,
                 cbi.val.avg, or.10p.avg, or.mtp.avg, delta.AICc, ncoef) |>
          mutate(across(where(is.numeric), \(x) round(x, 3))) |>
          as_tibble(),
        width = Inf)
  message("Lowest-AICc model for comparison: ", res$tune.args[which.min(res$AICc)])

  # --- Predict ---
  # From the model object, not e@predictions: terra rasters stored in an .rds
  # lose their data pointer on reload. maxnet clamps to the training range.
  mod  <- eval.models(e)[[as.character(opt$tune.args)]]
  pred <- terra::predict(env, mod, type = "cloglog", na.rm = TRUE)
  names(pred) <- "suitability"
  saveRDS(mod, f("_model.rds"))
  writeRaster(pred, f("_pred_pnw.tif"), overwrite = TRUE)

  pred_bc <- pred |> crop(bc_vect, snap = "out") |> mask(bc_vect, touches = TRUE)
  writeRaster(pred_bc, f("_pred_bc.tif"), overwrite = TRUE)

  # Diagnostic map only (terra defaults; site figures use the project theme)
  png(f("_quickmap.png"), width = 1400, height = 1000, res = 150)
  plot(pred, main = paste0(tag, " suitability (cloglog), ", opt$tune.args))
  points(occ$longitude, occ$latitude, pch = 20, cex = 0.3)
  dev.off()

  message("Saved ", tag, " outputs in ", out_dir)
  invisible(list(e = e, res = res, opt = opt, model = mod, pred = pred, pred_bc = pred_bc))
}

# ---- Summarise a BC prediction ----------------------------------------------
summarise_bc <- function(pred_bc) {
  v <- values(pred_bc, na.rm = TRUE)[, 1]
  tibble(
    median      = median(v),
    p90         = unname(quantile(v, 0.9)),
    share_ge_05 = mean(v >= 0.5)
  ) |> mutate(across(everything(), \(x) round(x, 3)))
}

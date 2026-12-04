# =============================================================================
# 08_model_sasquatch_tgb.R
# Bias-corrected Sasquatch model (target-group background) and comparison
# with the baseline
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Method
#   Identical to the baseline (06) except for the background:
#   - Background: cells with at least one human observation of a wild mammal
#     on GBIF (from 07), sampled to at most 10,000 cells. Background
#     therefore follows where people go and report wildlife.
#   - Same presences, predictors, candidates, spatial blocks, selection rule,
#     and prediction (run_enm in R/00_enm_functions.R).
#
# Comparison with the baseline (both predictions must exist)
#   - Spearman rank correlation between the two suitability surfaces
#   - BC summaries (median, 90th percentile, share of cells >= 0.5)
#   - Difference map (corrected minus baseline)
#
# Output
#   data-interim/sasq_tgb_*                    model outputs (see run_enm)
#   data-interim/sasq_compare_bias.csv         comparison table
#   data-interim/sasq_diff_tgb_minus_baseline_bc.tif
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

n_bg <- 10000
set.seed(2009)

# ---- Data -------------------------------------------------------------------

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
keep <- complete.cases(terra::extract(env, occ[, c("longitude", "latitude")], ID = FALSE))
occ  <- occ[keep, ]
message("Presences used: ", nrow(occ))

# Target-group background: occupied mammal-observation cells with env data
tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg <- tg[complete.cases(terra::extract(env, tg[, c("longitude", "latitude")], ID = FALSE)), ]

bg <- if (nrow(tg) > n_bg) slice_sample(tg, n = n_bg) else tg
message("Target-group background cells: ", nrow(bg), " of ", nrow(tg), " available (",
        paste(names(table(bg$region)), table(bg$region), sep = " ", collapse = ", "), ")")

# ---- Fit --------------------------------------------------------------------

if (!exists("skip_model")) {
  fit <- run_enm(occ, bg, env, tag = "sasq_tgb", bc_vect = bc)

  # ---- Compare with baseline ------------------------------------------------
  base_pnw <- rast("data-interim/sasq_baseline_pred_pnw.tif")
  base_bc  <- rast("data-interim/sasq_baseline_pred_bc.tif")
  base_res <- read_csv("data-interim/sasq_baseline_results.csv", show_col_types = FALSE)

  both <- c(base_pnw, fit$pred) |> as.data.frame(na.rm = TRUE)
  rho  <- cor(both[[1]], both[[2]], method = "spearman")

  base_opt <- base_res |>
    filter(!is.na(or.10p.avg)) |>
    filter(or.10p.avg == min(or.10p.avg)) |>
    filter(auc.val.avg == max(auc.val.avg)) |>
    slice(1)

  compare <- bind_rows(
    tibble(model = "Baseline (uniform background)",
           settings = as.character(base_opt$tune.args),
           auc_val = base_opt$auc.val.avg, cbi_val = base_opt$cbi.val.avg,
           or10 = base_opt$or.10p.avg) |>
      bind_cols(summarise_bc(base_bc)),
    tibble(model = "Target-group background",
           settings = as.character(fit$opt$tune.args),
           auc_val = fit$opt$auc.val.avg, cbi_val = fit$opt$cbi.val.avg,
           or10 = fit$opt$or.10p.avg) |>
      bind_cols(summarise_bc(fit$pred_bc))
  ) |>
    rename(bc_median = median, bc_p90 = p90, bc_share_ge_05 = share_ge_05) |>
    mutate(across(where(is.numeric), \(x) round(x, 3)))

  write_csv(compare, "data-interim/sasq_compare_bias.csv")

  diff_bc <- fit$pred_bc - base_bc
  names(diff_bc) <- "tgb_minus_baseline"
  writeRaster(diff_bc, "data-interim/sasq_diff_tgb_minus_baseline_bc.tif", overwrite = TRUE)

  message("\nSpearman rank correlation, baseline vs corrected (whole study area): ",
          round(rho, 3))
  message("\nComparison:")
  print(as.data.frame(compare))
  message("\nNote: AUC values are not directly comparable between the two models,")
  message("because each is calculated against its own background.")
}

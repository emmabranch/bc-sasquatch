# =============================================================================
# 09_sensitivity.R
# Sensitivity analyses for the main (target-group background) Sasquatch model
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Main model: 08_model_sasquatch_tgb.R (tag sasq_tgb). Each analysis below
# changes one thing and is fitted with run_enm() exactly as the main model.
#
#   A. Class A only        presences restricted to Class A reports
#   B. BC up to 20 km      BC presences with uncertainty boxes up to 20 km
#                          (WA and OR unchanged at 10 km)
#   C. Transfer to BC      trained on WA and OR only (presences and
#                          background), then evaluated on BC presences it
#                          never saw, against BC target-group background
#
# For each: selected settings, cross-validation statistics, and agreement
# with the main BC map (Spearman rho, BC median, share of BC cells >= 0.5).
# For C, independent BC evaluation: AUC (presences vs BC target-group
# background), Continuous Boyce Index, and omission of BC presences at the
# 10th-percentile training presence threshold.
#
# Output
#   data-interim/sasq_sens_*                  model outputs (see run_enm)
#   data-interim/sasq_sensitivity_summary.csv
# Run time: about 25 to 30 minutes for all three fits.
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

set.seed(2009)

# ---- Shared data ------------------------------------------------------------

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

has_env <- function(df) {
  complete.cases(terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE))
}

read_occ <- function(file) {
  d <- read_csv(file, show_col_types = FALSE) |>
    transmute(longitude = lon, latitude = lat, region, class)
  d[has_env(d), ]
}

occ_main <- read_occ(occ_main_file)
occ_bc20 <- read_occ(occ_bc20_file)

tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg <- tg[has_env(tg), ]   # 8,629 cells; all used, as in the main model

main_bc <- rast("data-interim/sasq_tgb_pred_bc.tif")

# Agreement of a BC prediction with the main BC map
compare_to_main <- function(pred_bc) {
  v <- c(main_bc, pred_bc) |> as.data.frame(na.rm = TRUE)
  summarise_bc(pred_bc) |>
    mutate(rho_vs_main_bc = round(cor(v[[1]], v[[2]], method = "spearman"), 3))
}

# Simple AUC: probability a random presence scores higher than a random
# background point (Mann-Whitney form; ties count half)
auc_mw <- function(pres, bg) {
  r <- rank(c(pres, bg))
  (sum(r[seq_along(pres)]) - length(pres) * (length(pres) + 1) / 2) /
    (length(pres) * length(bg))
}

row_for <- function(label, occ, fit, extra = NULL) {
  tibble(
    analysis  = label,
    n_pres    = nrow(occ),
    n_pres_bc = sum(occ$region == "BC"),
    settings  = as.character(fit$opt$tune.args),
    auc_val   = fit$opt$auc.val.avg,
    cbi_val   = fit$opt$cbi.val.avg,
    or10      = fit$opt$or.10p.avg
  ) |>
    bind_cols(compare_to_main(fit$pred_bc)) |>
    bind_cols(extra)
}

if (!exists("skip_model")) {

  # ---- A. Class A only ------------------------------------------------------
  occ_A <- filter(occ_main, class == "A")
  message("\n=== A. Class A only: ", nrow(occ_A), " presences ===")
  fit_A <- run_enm(occ_A, tg, env, tag = "sasq_sens_classA", bc_vect = bc)

  # ---- B. BC uncertainty up to 20 km ----------------------------------------
  message("\n=== B. BC up to 20 km: ", nrow(occ_bc20), " presences (BC ",
          sum(occ_bc20$region == "BC"), ") ===")
  fit_B <- run_enm(occ_bc20, tg, env, tag = "sasq_sens_bc20", bc_vect = bc)

  # ---- C. Train on WA and OR, evaluate on BC --------------------------------
  occ_C <- filter(occ_main, region != "BC")
  tg_C  <- filter(tg, region != "BC")
  message("\n=== C. Trained on WA and OR: ", nrow(occ_C), " presences, ",
          nrow(tg_C), " background cells ===")
  fit_C <- run_enm(occ_C, tg_C, env, tag = "sasq_sens_waor", bc_vect = bc)

  # Independent evaluation on BC
  bc_pres <- filter(occ_main, region == "BC")
  bc_bg   <- filter(tg, region == "BC")
  p_pres  <- terra::extract(fit_C$pred, bc_pres[, c("longitude", "latitude")], ID = FALSE)[, 1]
  p_bg    <- terra::extract(fit_C$pred, bc_bg[, c("longitude", "latitude")], ID = FALSE)[, 1]

  # 10th-percentile training presence threshold (from WA and OR presences)
  p_train <- terra::extract(fit_C$pred, occ_C[, c("longitude", "latitude")], ID = FALSE)[, 1]
  thr10   <- quantile(p_train, 0.10, na.rm = TRUE)

  cbi_bc <- if (requireNamespace("ecospat", quietly = TRUE)) {
    ecospat::ecospat.boyce(fit = p_bg, obs = p_pres, PEplot = FALSE)$cor
  } else NA_real_

  extra_C <- tibble(
    bc_indep_auc  = auc_mw(p_pres, p_bg),
    bc_indep_cbi  = cbi_bc,
    bc_indep_or10 = mean(p_pres < thr10)
  )

  # ---- Summary --------------------------------------------------------------
  main_res <- read_csv("data-interim/sasq_tgb_results.csv", show_col_types = FALSE)
  main_opt <- main_res |>
    filter(!is.na(or.10p.avg)) |>
    filter(or.10p.avg == min(or.10p.avg)) |>
    filter(auc.val.avg == max(auc.val.avg)) |>
    slice(1)

  summary_tbl <- bind_rows(
    tibble(analysis = "Main (target-group background)",
           n_pres = nrow(occ_main), n_pres_bc = sum(occ_main$region == "BC"),
           settings = as.character(main_opt$tune.args),
           auc_val = main_opt$auc.val.avg, cbi_val = main_opt$cbi.val.avg,
           or10 = main_opt$or.10p.avg) |>
      bind_cols(summarise_bc(main_bc) |> mutate(rho_vs_main_bc = 1)),
    row_for("A. Class A only", occ_A, fit_A),
    row_for("B. BC uncertainty up to 20 km", occ_bc20, fit_B),
    row_for("C. Trained on WA and OR only", occ_C, fit_C, extra_C)
  ) |>
    rename(bc_median = median, bc_p90 = p90, bc_share_ge_05 = share_ge_05) |>
    mutate(across(where(is.numeric), \(x) round(x, 3)))

  write_csv(summary_tbl, "data-interim/sasq_sensitivity_summary.csv")
  message("\nSensitivity summary:")
  print(as.data.frame(summary_tbl))
}

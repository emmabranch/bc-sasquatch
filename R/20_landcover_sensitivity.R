# =============================================================================
# 20_landcover_sensitivity.R
# Sensitivity analysis D: main Sasquatch model with land cover added
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Adds two land cover predictors from ESA WorldCover 2021
# (19_landcover_worldcover.R) to the six climate and elevation predictors:
#   tree   share of land that is tree cover
#   built  share of land that is built-up
#
# Steps
#   1. Rescreen all eight predictors across study-area cells: pairwise
#      Pearson correlations (flag |r| > 0.7) and VIF (threshold 10), as in
#      04_env_layers.R.
#   2. Fit with run_enm() exactly as the main model (08), same presences
#      and target-group background (all cells, so no sampling).
#   3. Compare with the main model: cross-validation statistics, Spearman
#      rho with the main BC map, BC median, and share of BC cells >= 0.5.
#      Also the fitted land cover coefficients and a simple response check:
#      mean BC suitability with one land cover layer held at a low and a
#      high value (tree: 10th and 90th percentiles; built: 0 and the 99th
#      percentile, because most cells have no built-up land).
#
# Caveat: WorldCover is a 2021 snapshot, while reports span 1970 to 2025
# and the climate layers are 1970-2000 averages.
#
# Output (data-interim/)
#   env_lc_screening.csv          correlations and VIF for the 8 predictors
#   sasq_sens_lc_*                model outputs (see run_enm)
#   sasq_sens_lc_summary.csv      comparison with the main model
# Run time: about 10 minutes.
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

set.seed(2009)

lc_vars <- c(env_vars, "tree", "built")
env <- rast("data-interim/env_lc_pnw_5m.tif")[[lc_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

# ---- 1. Rescreen ------------------------------------------------------------

vals <- na.omit(as.data.frame(env))

# VIF for each variable: 1 / (1 - R^2) from regressing it on the others
vif_all <- function(d) {
  sapply(names(d), function(j) {
    1 / (1 - summary(lm(reformulate(setdiff(names(d), j), j), data = d))$r.squared)
  })
}
r <- cor(vals)
screening <- tibble(
  variable        = lc_vars,
  vif             = round(vif_all(vals), 2),
  max_abs_r       = round(apply(abs(r) - diag(length(lc_vars)), 1, max), 2),
  r_with_tree     = round(r[, "tree"], 2),
  r_with_built    = round(r[, "built"], 2)
)
write_csv(screening, "data-interim/env_lc_screening.csv")
message("Screening across ", nrow(vals), " study-area cells:")
print(screening)
stopifnot(all(screening$vif < 10), all(screening$max_abs_r <= 0.7))

# ---- 2. Fit -----------------------------------------------------------------

has_env <- function(df) {
  complete.cases(terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE))
}
occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
occ <- occ[has_env(occ), ]
tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg <- tg[has_env(tg), ]
message("Presences: ", nrow(occ), "; background cells: ", nrow(tg))

fit <- run_enm(occ, tg, env, tag = "sasq_sens_lc", bc_vect = bc)

# ---- 3. Compare with the main model -----------------------------------------

main_bc <- rast("data-interim/sasq_tgb_pred_bc.tif")
v <- c(main_bc, fit$pred_bc) |> as.data.frame(na.rm = TRUE)

# Response of the fitted model to one land cover layer: mean prediction
# across BC with that layer set to a low and a high value (others as is)
response_range <- function(var, probs) {
  q <- quantile(vals[[var]], probs)
  sapply(q, function(x) {
    e2 <- env
    e2[[var]] <- ifel(is.na(e2[[var]]), NA, x)
    p <- predict(e2, fit$model, type = "cloglog", na.rm = TRUE)
    mean(values(mask(crop(p, bc, snap = "out"), bc, touches = TRUE)), na.rm = TRUE)
  })
}

summary_tbl <- tibble(
  analysis   = "D. Land cover added (tree, built)",
  n_pres     = nrow(occ),
  n_pres_bc  = sum(occ$region == "BC"),
  n_bg       = nrow(tg),
  settings   = as.character(fit$opt$tune.args),
  auc_val    = fit$opt$auc.val.avg,
  cbi_val    = fit$opt$cbi.val.avg,
  or10       = fit$opt$or.10p.avg,
  ncoef      = fit$opt$ncoef,
  uses_tree  = any(grepl("tree", names(fit$model$betas))),
  uses_built = any(grepl("built", names(fit$model$betas)))
) |>
  bind_cols(summarise_bc(fit$pred_bc)) |>
  mutate(rho_vs_main_bc = round(cor(v[[1]], v[[2]], method = "spearman"), 3))

write_csv(summary_tbl, "data-interim/sasq_sens_lc_summary.csv")
print(as.data.frame(summary_tbl))

message("\nCoefficients involving land cover:")
b <- fit$model$betas
print(round(b[grepl("tree|built", names(b))], 3))

message("\nMean BC suitability, land cover layer low vs high:")
message("tree (10th vs 90th percentile): ",
        paste(round(response_range("tree", c(0.1, 0.9)), 3), collapse = " vs "))
message("built (0 vs 99th percentile): ",
        paste(round(response_range("built", c(0, 0.99)), 3), collapse = " vs "))

# ---- 4. Same settings as the main model -------------------------------------
# The selection rule (lowest 10th-percentile omission, then highest AUC)
# picks among models whose omission rates differ by only a few hundredths,
# so the selected model can change in complexity when a predictor is added.
# For a like-for-like comparison, also report the land cover model with the
# main model's settings (LQ, rm 1) and the nearest LQ alternative (rm 0.5).

for (k in c("fc.LQ_rm.0.5", "fc.LQ_rm.1")) {
  m  <- fit$e@models[[k]]
  p  <- predict(env, m, type = "cloglog", na.rm = TRUE)
  pb <- mask(crop(p, bc, snap = "out"), bc, touches = TRUE)
  vv <- c(main_bc, pb) |> as.data.frame(na.rm = TRUE)
  rr <- filter(fit$res, tune.args == k)
  message("\n", k, ": validation AUC ", round(rr$auc.val.avg, 3),
          ", CBI ", round(rr$cbi.val.avg, 3), ", OR10 ", round(rr$or.10p.avg, 3),
          ", rho vs main (BC) ", round(cor(vv[[1]], vv[[2]], method = "spearman"), 3))
  print(summarise_bc(pb))
  print(round(m$betas[grepl("tree|built", names(m$betas))], 3))
}

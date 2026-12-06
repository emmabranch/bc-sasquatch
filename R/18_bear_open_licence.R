# =============================================================================
# 18_bear_open_licence.R
# Sensitivity check: black bear model and niche overlap using only openly
# licensed GBIF records (CC0 and CC BY)
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Most thinned bear records (2,156 of 2,614) are CC BY-NC. This check refits
# the bear model with CC0 and CC BY records only and repeats the overlap
# measures, to see whether the bear results depend on the CC BY-NC records.
# Note: the target-group background (07_target_group_gbif.R) also comes from
# a CC BY-NC download, so this check does not make the outputs CC BY.
#
# Method (same as 05, 10, and 11 except for the licence filter)
#   - Start from the cleaned, unthinned records (bears_clean.csv), keep
#     CC0 and CC BY, then thin to one per 5' cell with the 05 rule (smallest
#     stated uncertainty, then lowest GBIF ID). Filtering before thinning
#     keeps open records in cells where the main set kept a CC BY-NC one.
#   - Fit with run_enm() against the same target-group background.
#   - Compare with the main bear model (bear_tgb): Spearman rho over BC cells,
#     BC median, share of BC cells >= 0.5.
#   - Overlap with the main Sasquatch model (sasq_tgb): geographic D and I,
#     environmental D and I (PCA calibrated on the background, as in 11),
#     the equivalency and similarity tests (1,000 reps), and BC cells
#     suitable for both at each model's 10th-percentile training presence
#     threshold.
#
# Output (data-interim/)
#   bear_open_*                       model outputs (see run_enm)
#   bear_open_thinned.csv             presences used
#   bear_open_summary.csv             comparison with the main results
# Run time: about 15 to 40 minutes (model fit plus the two tests).
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)
library(ecospat)
library(ade4)

source("R/00_config.R")
source("R/00_functions.R")
source("R/00_enm_functions.R")

set.seed(2009)
n_rep   <- 1000
n_grid  <- 100
n_cores <- max(1, parallel::detectCores() - 1)
open_licences <- c("CC0_1_0", "CC_BY_4_0")

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

has_env <- function(df) {
  complete.cases(terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE))
}

# ---- Presences: open licences, then thin ------------------------------------

bear_open <- read_csv("data-interim/bears_clean.csv", show_col_types = FALSE) |>
  filter(licence %in% open_licences) |>
  thin_cells(coalesce(unc_m, Inf), gbif_id)
write_csv(bear_open, "data-interim/bear_open_thinned.csv")
message("Open-licence bear cells: ", nrow(bear_open))
print(count(bear_open, region))
print(count(bear_open, licence))

occ <- bear_open |> transmute(longitude = lon, latitude = lat, region)
occ <- occ[has_env(occ), ]

tg <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg <- tg[has_env(tg), ]

# ---- Fit --------------------------------------------------------------------

fit <- run_enm(occ, tg, env, tag = "bear_open", bc_vect = bc)

bear_main_bc <- rast("data-interim/bear_tgb_pred_bc.tif")
sasq_bc      <- rast("data-interim/sasq_tgb_pred_bc.tif")
sasq_pnw     <- rast("data-interim/sasq_tgb_pred_pnw.tif")

v <- c(bear_main_bc, fit$pred_bc) |> as.data.frame(na.rm = TRUE)
rho_bc <- cor(v[[1]], v[[2]], method = "spearman")

# ---- Geographic overlap with Sasquatch --------------------------------------

overlap_DI <- function(a, b) {
  ok <- !is.na(a) & !is.na(b)
  p1 <- a[ok] / sum(a[ok])
  p2 <- b[ok] / sum(b[ok])
  c(D = 1 - 0.5 * sum(abs(p1 - p2)),
    I = 1 - 0.5 * sum((sqrt(p1) - sqrt(p2))^2))
}
g_pnw <- overlap_DI(values(sasq_pnw)[, 1], values(fit$pred)[, 1])
g_bc  <- overlap_DI(values(sasq_bc)[, 1],  values(fit$pred_bc)[, 1])

# BC cells suitable for both, at each model's 10th-percentile training
# presence threshold (as on the Sasquatch or bear? page)
thr10 <- function(pred, df) {
  quantile(terra::extract(pred, df[, c("longitude", "latitude")], ID = FALSE)[, 1],
           0.10, na.rm = TRUE)
}
sasq_occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
sasq_occ <- sasq_occ[has_env(sasq_occ), ]

thr_sasq <- thr10(sasq_pnw, sasq_occ)
thr_bear <- thr10(fit$pred, occ)
both <- c(sasq_bc >= thr_sasq, fit$pred_bc >= thr_bear) |> as.data.frame(na.rm = TRUE)
n_sasq_suit <- sum(both[[1]])
n_both      <- sum(both[[1]] & both[[2]])

# ---- Environmental overlap with Sasquatch -----------------------------------

env_at <- function(df) na.omit(terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE))
env_sasq <- env_at(sasq_occ)
env_bear <- env_at(occ)
env_bg   <- env_at(tg)

pca_data <- rbind(env_sasq, env_bear, env_bg)
w <- c(rep(0, nrow(env_sasq) + nrow(env_bear)), rep(1, nrow(env_bg)))
pca <- dudi.pca(pca_data, row.w = w, center = TRUE, scale = TRUE,
                scannf = FALSE, nf = 2)
scores_sasq <- pca$li[seq_len(nrow(env_sasq)), ]
scores_bear <- pca$li[nrow(env_sasq) + seq_len(nrow(env_bear)), ]
scores_bg   <- pca$li[nrow(env_sasq) + nrow(env_bear) + seq_len(nrow(env_bg)), ]

z_sasq <- ecospat.grid.clim.dyn(scores_bg, scores_bg, scores_sasq, R = n_grid)
z_bear <- ecospat.grid.clim.dyn(scores_bg, scores_bg, scores_bear, R = n_grid)
e_obs  <- ecospat.niche.overlap(z_sasq, z_bear, cor = TRUE)

message("Running equivalency test (", n_rep, " reps)...")
eq <- ecospat.niche.equivalency.test(z_sasq, z_bear, rep = n_rep,
                                     overlap.alternative = "lower",
                                     ncores = n_cores)
message("Running similarity test (", n_rep, " reps)...")
sim <- ecospat.niche.similarity.test(z_sasq, z_bear, rep = n_rep,
                                     overlap.alternative = "higher",
                                     rand.type = 1, ncores = n_cores)

# ---- Summary ----------------------------------------------------------------

summary_tbl <- tibble(
  measure = c("Presences (BC)", "Settings", "Validation AUC", "CBI", "OR10",
              "BC median", "BC share >= 0.5", "Spearman rho vs main bear map (BC)",
              "Geographic D (study area)", "Geographic I (study area)",
              "Geographic D (BC)", "Geographic I (BC)",
              "Environmental D", "Environmental I",
              "Equivalency test p", "Similarity test p",
              "BC cells suitable for Sasquatch", "Of which also suitable for bear"),
  value = c(paste0(nrow(occ), " (", sum(occ$region == "BC"), ")"),
            as.character(fit$opt$tune.args),
            round(c(fit$opt$auc.val.avg, fit$opt$cbi.val.avg, fit$opt$or.10p.avg), 3),
            unlist(summarise_bc(fit$pred_bc)[c("median", "share_ge_05")]),
            round(c(rho_bc, g_pnw, g_bc, e_obs$D, e_obs$I, eq$p.D, sim$p.D), 3),
            n_sasq_suit, n_both)
)
write_csv(summary_tbl, "data-interim/bear_open_summary.csv")
print(as.data.frame(summary_tbl))

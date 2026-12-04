# =============================================================================
# 11_niche_overlap.R
# Niche overlap between Sasquatch and the American black bear
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Two complementary approaches.
#
# 1. Geographic space (as in Lozier et al. 2009, who used ENMTools;
#    Warren et al. 2008)
#    Schoener's D and Warren's I between the two predicted suitability
#    surfaces (main Sasquatch model sasq_tgb, bear model bear_tgb), each
#    rescaled to sum to 1. Reported for the whole study area and for BC.
#    D and I run from 0 (no overlap) to 1 (identical).
#
# 2. Environmental space (Broennimann et al. 2012; ecospat package)
#    - PCA of the six predictors, calibrated on the target-group background
#      cells (occurrences weighted 0, so they do not shape the axes)
#    - Kernel-smoothed occurrence densities for each species on a 100 x 100
#      grid of the first two PCA axes, corrected for how common each
#      environment is among the background cells
#    - Schoener's D in environmental space
#    - Niche equivalency (identity) test: species labels are reshuffled
#      1,000 times; tests whether the observed D is LOWER than expected if
#      the two sets of records came from one niche (niche divergence)
#    - Niche similarity (background) test: each species' density is shifted
#      at random within the background 1,000 times; tests whether the
#      observed D is HIGHER than expected from the shared environment alone
#    Background for both species is the target-group cells, so the niches
#    are compared within the environments where people record wildlife.
#
# Output (data-interim/)
#   overlap_summary.csv       D, I, and test p-values
#   overlap_espace.rds        density grids and test results (for figures)
# Run time: the two tests may take 10 to 30 minutes.
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)
library(ecospat)
library(ade4)

source("R/00_config.R")
source("R/00_functions.R")

set.seed(2009)
n_rep  <- 1000
n_grid <- 100
n_cores <- max(1, parallel::detectCores() - 1)

env <- rast(env_file)[[env_vars]]
bc  <- get_regions(regions_keep) |> filter(region == "BC") |> vect()

# ---- 1. Geographic-space overlap --------------------------------------------

# Schoener's D and Warren's I for two suitability vectors over the same cells
overlap_DI <- function(a, b) {
  ok <- !is.na(a) & !is.na(b)
  p1 <- a[ok] / sum(a[ok])
  p2 <- b[ok] / sum(b[ok])
  c(D = 1 - 0.5 * sum(abs(p1 - p2)),
    I = 1 - 0.5 * sum((sqrt(p1) - sqrt(p2))^2))
}

sasq_pnw <- rast("data-interim/sasq_tgb_pred_pnw.tif")
bear_pnw <- rast("data-interim/bear_tgb_pred_pnw.tif")
sasq_bc  <- rast("data-interim/sasq_tgb_pred_bc.tif")
bear_bc  <- rast("data-interim/bear_tgb_pred_bc.tif")

g_pnw <- overlap_DI(values(sasq_pnw)[, 1], values(bear_pnw)[, 1])
g_bc  <- overlap_DI(values(sasq_bc)[, 1],  values(bear_bc)[, 1])
message("Geographic overlap, study area: D = ", round(g_pnw["D"], 3), ", I = ", round(g_pnw["I"], 3))
message("Geographic overlap, BC:         D = ", round(g_bc["D"], 3),  ", I = ", round(g_bc["I"], 3))

# ---- 2. Environmental-space overlap -----------------------------------------

env_at <- function(df) terra::extract(env, df[, c("lon", "lat")], ID = FALSE)

sasq <- read_csv(occ_main_file, show_col_types = FALSE)
bear <- read_csv("data-interim/bears_thinned.csv", show_col_types = FALSE)
tg   <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE)

env_sasq <- na.omit(env_at(sasq))
env_bear <- na.omit(env_at(bear))
env_bg   <- na.omit(env_at(tg))
message("\nE-space records: Sasquatch ", nrow(env_sasq), ", bear ", nrow(env_bear),
        ", background ", nrow(env_bg))

# PCA calibrated on the background only (occurrence rows get weight 0)
pca_data <- rbind(env_sasq, env_bear, env_bg)
w <- c(rep(0, nrow(env_sasq) + nrow(env_bear)), rep(1, nrow(env_bg)))
pca <- dudi.pca(pca_data, row.w = w, center = TRUE, scale = TRUE,
                scannf = FALSE, nf = 2)

idx_sasq <- seq_len(nrow(env_sasq))
idx_bear <- nrow(env_sasq) + seq_len(nrow(env_bear))
idx_bg   <- nrow(env_sasq) + nrow(env_bear) + seq_len(nrow(env_bg))

scores_bg   <- pca$li[idx_bg, ]
scores_sasq <- pca$li[idx_sasq, ]
scores_bear <- pca$li[idx_bear, ]

var_explained <- round(100 * pca$eig[1:2] / sum(pca$eig), 1)
message("PCA axes 1 and 2 explain ", var_explained[1], "% and ", var_explained[2], "% of variation")
message("Loadings (correlations of predictors with axes):")
print(round(pca$co, 2))

z_sasq <- ecospat.grid.clim.dyn(scores_bg, scores_bg, scores_sasq, R = n_grid)
z_bear <- ecospat.grid.clim.dyn(scores_bg, scores_bg, scores_bear, R = n_grid)

e_obs <- ecospat.niche.overlap(z_sasq, z_bear, cor = TRUE)
message("\nEnvironmental overlap: D = ", round(e_obs$D, 3), ", I = ", round(e_obs$I, 3))

message("Running equivalency test (", n_rep, " reps, ", n_cores, " cores)...")
eq <- ecospat.niche.equivalency.test(z_sasq, z_bear, rep = n_rep,
                                     overlap.alternative = "lower",
                                     ncores = n_cores)

message("Running similarity test (", n_rep, " reps)...")
sim <- ecospat.niche.similarity.test(z_sasq, z_bear, rep = n_rep,
                                     overlap.alternative = "higher",
                                     rand.type = 1, ncores = n_cores)

saveRDS(list(pca = pca, z_sasq = z_sasq, z_bear = z_bear,
             scores_bg = scores_bg, scores_sasq = scores_sasq, scores_bear = scores_bear,
             eq = eq, sim = sim),
        "data-interim/overlap_espace.rds")

# ---- Summary ----------------------------------------------------------------

# Mean simulated D; returns NA rather than failing if the structure of the
# simulation output differs between ecospat versions
mean_sim_D <- function(test) {
  tryCatch(mean(as.numeric(test$sim$D), na.rm = TRUE), error = function(e) NA_real_)
}

summary_tbl <- tibble(
  measure = c("Geographic D (study area)", "Geographic I (study area)",
              "Geographic D (BC)", "Geographic I (BC)",
              "Environmental D", "Environmental I",
              "Equivalency test p (D lower than expected)",
              "Similarity test p (D higher than expected)",
              "Similarity test: mean simulated D",
              "Equivalency test: mean simulated D"),
  value = c(g_pnw["D"], g_pnw["I"], g_bc["D"], g_bc["I"],
            e_obs$D, e_obs$I,
            eq$p.D, sim$p.D,
            mean_sim_D(sim), mean_sim_D(eq))
) |> mutate(value = round(value, 3))

write_csv(summary_tbl, "data-interim/overlap_summary.csv")
message("\nNiche overlap summary:")
print(as.data.frame(summary_tbl))

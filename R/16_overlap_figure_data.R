# =============================================================================
# 16_overlap_figure_data.R
# Publishable summaries of the niche overlap results, for site figures
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Input:  data-interim/overlap_espace.rds (from 11_niche_overlap.R)
# Output: data/overlap/  (aggregates only; no occurrence coordinates)
#   espace_density.csv   occurrence density of each species on the 100 x 100
#                        grid of the first two PCA axes (corrected for how
#                        common each environment is among background cells),
#                        plus the background environment density
#   null_D.csv           simulated D values from the equivalency and
#                        similarity tests (1,000 each)
#   pca_loadings.csv     correlation of each predictor with PCA axes 1 and 2,
#                        computed on the background cells (fixes the scale of
#                        the loadings printed by 11_niche_overlap.R)
#   overlap_summary.csv  copy of data-interim/overlap_summary.csv
# =============================================================================

library(terra)
library(dplyr)
library(readr)
library(tidyr)

out_dir <- "data/overlap"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

ov <- readRDS("data-interim/overlap_espace.rds")

# ---- Density grids -----------------------------------------------------------------
# The grids saved by 11_niche_overlap.R are terra rasters, which cannot be read
# back from an .rds file (their data pointer is lost). They are rebuilt here from
# the saved PCA scores with the same settings (100 x 100 grid, background as the
# available environment); this takes seconds and gives identical densities.
library(ecospat)
z_sasq <- ecospat.grid.clim.dyn(ov$scores_bg, ov$scores_bg, ov$scores_sasq, R = 100)
z_bear <- ecospat.grid.clim.dyn(ov$scores_bg, ov$scores_bg, ov$scores_bear, R = 100)

# Check: D from the rebuilt grids should match the saved result
D_check <- ecospat.niche.overlap(z_sasq, z_bear, cor = TRUE)$D
message("D from rebuilt grids: ", round(D_check, 3))

# Cell centres are taken from cell numbers, which works in every terra version
grid_df <- function(r, name) {
  if (!inherits(r, "SpatRaster")) r <- terra::rast(r)
  xy <- terra::xyFromCell(r, seq_len(terra::ncell(r)))
  tibble(pc1 = xy[, 1], pc2 = xy[, 2], value = as.vector(terra::values(r))) |>
    rename(!!name := value)
}

dens <- grid_df(z_sasq$z.cor, "sasquatch") |>
  left_join(grid_df(z_bear$z.cor, "bear"), by = c("pc1", "pc2")) |>
  left_join(grid_df(z_sasq$Z, "background"), by = c("pc1", "pc2")) |>
  mutate(across(c(sasquatch, bear, background), \(x) round(x, 5)))
write_csv(dens, file.path(out_dir, "espace_density.csv"))

# ---- Null distributions of D --------------------------------------------------------

sim_D <- function(test) as.numeric(test$sim$D)
nulls <- bind_rows(
  tibble(test = "Equivalency (labels shuffled)", D = sim_D(ov$eq)),
  tibble(test = "Similarity (densities shifted)", D = sim_D(ov$sim))
) |> mutate(D = round(D, 4))
write_csv(nulls, file.path(out_dir, "null_D.csv"))

# ---- PCA loadings as correlations -----------------------------------------------------
# Background rows are the last nrow(scores_bg) rows of the PCA input.
n_bg  <- nrow(ov$scores_bg)
n_all <- nrow(ov$pca$tab)
bg_rows <- (n_all - n_bg + 1):n_all
X <- as.matrix(ov$pca$tab[bg_rows, ])
S <- as.matrix(ov$pca$li[bg_rows, 1:2])
loadings <- tibble(
  variable = colnames(X),
  axis1 = round(as.vector(cor(X, S[, 1])), 2),
  axis2 = round(as.vector(cor(X, S[, 2])), 2)
)
write_csv(loadings, file.path(out_dir, "pca_loadings.csv"))

var_expl <- round(100 * ov$pca$eig[1:2] / sum(ov$pca$eig), 1)
writeLines(paste0("axis", 1:2, ",", var_expl), file.path(out_dir, "pca_variance.csv"))

invisible(file.copy("data-interim/overlap_summary.csv", file.path(out_dir, "overlap_summary.csv"),
                    overwrite = TRUE))

# ---- Summary ----------------------------------------------------------------------------
message("Density grid: ", nrow(dens), " cells; non-zero Sasquatch ", sum(dens$sasquatch > 0, na.rm = TRUE),
        ", bear ", sum(dens$bear > 0, na.rm = TRUE))
message("Null D values: ", paste(table(nulls$test), collapse = " and "))
message("PCA variance explained: axis 1 ", var_expl[1], "%, axis 2 ", var_expl[2], "%")
print(as.data.frame(loadings))

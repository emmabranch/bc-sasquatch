# =============================================================================
# 17_mess_extrapolation.R
# Extrapolation check (MESS) for predictions across BC
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Sensitivity analysis C (09_sensitivity.R) was trained on WA and OR only and
# then projected across BC. Where BC conditions fall outside the range seen
# in WA and OR, the model is extrapolating and its predictions there are less
# reliable. This script measures that with the multivariate environmental
# similarity surface (MESS; Elith et al. 2010, Methods in Ecology and
# Evolution 1: 330-342).
#
# MESS for a cell is the lowest, across predictors, of a similarity score
# comparing the cell's value with the reference (calibration) values.
# Negative MESS means at least one predictor is outside the reference range
# (extrapolation). The "most dissimilar variable" (MoD) is the predictor that
# sets the MESS value.
#
# Reference data are the cells the model was calibrated on: presences plus
# target-group background cells. Two references are compared:
#   waor  WA and OR only (sensitivity analysis C)
#   main  BC, WA, and OR (main model, for context)
#
# Output
#   data-interim/mess_waor_bc.tif        MESS across BC, WA and OR reference
#   data-interim/mess_main_bc.tif        MESS across BC, all-region reference
#   data-interim/mess_summary.csv        share of BC cells extrapolated, etc.
#   data-interim/mess_mod_waor.csv       most dissimilar variable, BC cells
#                                        with negative MESS (WA and OR reference)
# Not published: these are derived from WorldClim values (see
# notes/data-sources.md). Summary statistics only go on the site.
# =============================================================================

library(terra)
library(dplyr)
library(readr)

source("R/00_config.R")

# ---- Data -------------------------------------------------------------------

env <- rast(env_file)[[env_vars]]

# BC predictions from 09_sensitivity.R (WA and OR model) and 08 (main model).
# MESS is calculated on exactly the same BC cells as these predictions.
pred_waor <- rast("data-interim/sasq_sens_waor_pred_bc.tif")
pred_main <- rast("data-interim/sasq_tgb_pred_bc.tif")
env_bc <- mask(crop(env, pred_waor), pred_waor)

# Environmental values at a set of points, dropping points with no data
env_at <- function(df) {
  v <- terra::extract(env, df[, c("longitude", "latitude")], ID = FALSE)
  v[complete.cases(v), ]
}

occ <- read_csv(occ_main_file, show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)
tg  <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE) |>
  transmute(longitude = lon, latitude = lat, region)

ref_waor <- env_at(bind_rows(filter(occ, region != "BC"), filter(tg, region != "BC")))
ref_main <- env_at(bind_rows(occ, tg))
message("Reference cells: WA and OR ", nrow(ref_waor), "; all regions ", nrow(ref_main))

# ---- MESS -------------------------------------------------------------------

# full = TRUE returns one similarity layer per predictor plus the MESS layer
mess_waor <- predicts::mess(env_bc, ref_waor, full = TRUE)
mess_main <- predicts::mess(env_bc, ref_main, full = TRUE)

writeRaster(mess_waor[["mess"]], "data-interim/mess_waor_bc.tif", overwrite = TRUE)
writeRaster(mess_main[["mess"]], "data-interim/mess_main_bc.tif", overwrite = TRUE)

# ---- Summaries --------------------------------------------------------------

summarise_mess <- function(m, pred, label) {
  d <- c(m[["mess"]], pred) |>
    as.data.frame(na.rm = TRUE) |>
    setNames(c("mess", "pred"))
  tibble(
    reference            = label,
    bc_cells             = nrow(d),
    share_mess_neg       = mean(d$mess < 0),
    share_mess_lt_neg10  = mean(d$mess < -10),
    # Of the cells this model calls suitable (>= 0.5), share extrapolated
    suitable_cells       = sum(d$pred >= 0.5),
    share_suitable_neg   = mean(d$mess[d$pred >= 0.5] < 0),
    # Mean suitability inside and outside the extrapolated area
    mean_pred_mess_neg   = mean(d$pred[d$mess < 0]),
    mean_pred_mess_pos   = mean(d$pred[d$mess >= 0])
  ) |> mutate(across(where(is.double), \(x) round(x, 3)))
}

summary_tbl <- bind_rows(
  summarise_mess(mess_waor, pred_waor, "WA and OR (analysis C)"),
  summarise_mess(mess_main, pred_main, "BC, WA, and OR (main model)")
)
write_csv(summary_tbl, "data-interim/mess_summary.csv")
print(summary_tbl, width = Inf)

# Most dissimilar variable in BC cells with negative MESS (WA and OR reference)
sim <- as.data.frame(mess_waor, na.rm = TRUE)
neg <- sim[sim$mess < 0, paste0(env_vars, "_mess")]
mod_tbl <- tibble(variable = env_vars[apply(neg, 1, which.min)]) |>
  count(variable, name = "cells") |>
  mutate(share = round(cells / sum(cells), 3)) |>
  arrange(desc(cells))
write_csv(mod_tbl, "data-interim/mess_mod_waor.csv")
print(mod_tbl)

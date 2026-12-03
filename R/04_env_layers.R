# =============================================================================
# 04_env_layers.R
# Download, crop, and screen the climate and elevation predictors
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Data
#   WorldClim 2.1, 1970-2000 averages, 5 arc-minute resolution
#     - wc2.1_5m_bio.zip   19 bioclimatic variables (about 180 MB)
#     - wc2.1_5m_elev.zip  elevation (about 4.8 MB)
#   Source: https://geodata.ucdavis.edu/climate/worldclim/2_1/base/
#   Citation: Fick, S.E. and Hijmans, R.J. (2017). WorldClim 2: new 1-km
#   spatial resolution climate surfaces for global land areas. International
#   Journal of Climatology 37(12): 4302-4315.
#   Licence: none stated on the website (verify before redistributing any
#   layer; this project publishes model outputs, not WorldClim layers).
#
# Steps
#   1. Download the two zip files once (skipped if already present).
#   2. Crop to the study area (BC, WA, and OR, from Natural Earth) and mask
#      cells outside it. The 5' grid matches the occurrence thinning grid
#      used in 03_clean_occurrences.R.
#   3. Screen for collinearity across all study-area cells:
#        - pairwise Pearson correlations (flag |r| > 0.7)
#        - stepwise variance inflation factor (VIF) removal, threshold 10
#      The final variable set is chosen by hand from these results, keeping
#      ecologically interpretable variables (see step 5 notes).
#
# Output
#   data-raw/worldclim/            downloaded zips and global GeoTIFFs
#   data-interim/env_pnw_5m.tif    cropped and masked stack (20 layers)
#   data-interim/env_correlation.csv
#   data-interim/env_vif_steps.csv
#
# Packages: terra, sf, dplyr, readr, httr2, rnaturalearth (+ hires)
# =============================================================================

library(terra)
library(sf)
library(dplyr)
library(readr)
library(httr2)

# ---- Settings ---------------------------------------------------------------

wc_base <- "https://geodata.ucdavis.edu/climate/worldclim/2_1/base/"
wc_zips <- c("wc2.1_5m_bio.zip", "wc2.1_5m_elev.zip")
wc_dir  <- "data-raw/worldclim"
out_dir <- "data-interim"

cor_threshold <- 0.7
vif_threshold <- 10
n_sample      <- 10000   # cells sampled for VIF (correlations use all cells)

# Short names for the 19 bioclim variables, for readable tables
bio_names <- c(
  bio1  = "Annual mean temperature",
  bio2  = "Mean diurnal range",
  bio3  = "Isothermality",
  bio4  = "Temperature seasonality",
  bio5  = "Max temperature of warmest month",
  bio6  = "Min temperature of coldest month",
  bio7  = "Temperature annual range",
  bio8  = "Mean temperature of wettest quarter",
  bio9  = "Mean temperature of driest quarter",
  bio10 = "Mean temperature of warmest quarter",
  bio11 = "Mean temperature of coldest quarter",
  bio12 = "Annual precipitation",
  bio13 = "Precipitation of wettest month",
  bio14 = "Precipitation of driest month",
  bio15 = "Precipitation seasonality",
  bio16 = "Precipitation of wettest quarter",
  bio17 = "Precipitation of driest quarter",
  bio18 = "Precipitation of warmest quarter",
  bio19 = "Precipitation of coldest quarter",
  elev  = "Elevation"
)

dir.create(wc_dir, recursive = TRUE, showWarnings = FALSE)
dir.create(out_dir, showWarnings = FALSE)

# ---- 1. Download (once) -----------------------------------------------------

for (z in wc_zips) {
  dest <- file.path(wc_dir, z)
  if (file.exists(dest)) {
    message("Already downloaded: ", z)
    next
  }
  message("Downloading ", z, " (this can take a few minutes)")
  request(paste0(wc_base, z)) |>
    req_timeout(1800) |>
    req_perform(path = dest)
}

# Unzip if the GeoTIFFs are not there yet (also recovers an interrupted run)
if (!file.exists(file.path(wc_dir, "wc2.1_5m_bio_19.tif"))) {
  unzip(file.path(wc_dir, "wc2.1_5m_bio.zip"), exdir = wc_dir)
}
if (!file.exists(file.path(wc_dir, "wc2.1_5m_elev.tif"))) {
  unzip(file.path(wc_dir, "wc2.1_5m_elev.zip"), exdir = wc_dir)
}
writeLines(as.character(Sys.Date()), file.path(wc_dir, "retrieved.txt"))

# ---- 2. Crop and mask to the study area -------------------------------------

if (!exists("regions")) {
  regions <- rnaturalearth::ne_states(
    country = c("Canada", "United States of America"), returnclass = "sf"
  ) |>
    filter(iso_3166_2 %in% c("CA-BC", "US-WA", "US-OR"))
}
study_area <- regions |> st_make_valid() |> st_union() |> vect()

bio_files <- file.path(wc_dir, sprintf("wc2.1_5m_bio_%d.tif", 1:19))
env <- rast(c(bio_files, file.path(wc_dir, "wc2.1_5m_elev.tif")))
names(env) <- c(paste0("bio", 1:19), "elev")

# Crop to the study area's extent, then mask cells outside it.
# touches = TRUE keeps coastal cells that the polygon only partly covers.
env_pnw <- env |>
  crop(study_area, snap = "out") |>
  mask(study_area, touches = TRUE)

writeRaster(env_pnw, file.path(out_dir, "env_pnw_5m.tif"), overwrite = TRUE)
message("Saved cropped stack: ", nlyr(env_pnw), " layers, ",
        global(!is.na(env_pnw[[1]]), "sum")[1, 1], " study-area cells")

# ---- 3a. Pairwise correlations ----------------------------------------------

vals <- as.data.frame(env_pnw, na.rm = TRUE)
cor_mat <- cor(vals, method = "pearson")

cor_long <- as.data.frame(as.table(cor_mat)) |>
  rename(var1 = Var1, var2 = Var2, r = Freq) |>
  filter(as.character(var1) < as.character(var2)) |>   # each pair once
  mutate(r = round(r, 3), high = abs(r) > cor_threshold) |>
  arrange(desc(abs(r)))
write_csv(cor_long, file.path(out_dir, "env_correlation.csv"))

# ---- 3b. Stepwise VIF -------------------------------------------------------
# Repeatedly drop the variable with the highest VIF until all are below the
# threshold. VIF for variable j = 1 / (1 - R^2) from regressing j on the rest.

set.seed(2009)   # Lozier et al. year, for reproducible sampling
vif_data <- vals[sample(nrow(vals), min(n_sample, nrow(vals))), ]

vif_one <- function(df) {
  sapply(names(df), function(v) {
    r2 <- summary(lm(reformulate(setdiff(names(df), v), v), data = df))$r.squared
    1 / (1 - r2)
  })
}

vif_log <- list()
repeat {
  v <- vif_one(vif_data)
  if (max(v) < vif_threshold || ncol(vif_data) <= 2) break
  drop <- names(which.max(v))
  vif_log[[length(vif_log) + 1]] <- tibble(dropped = drop, vif = round(max(v), 1))
  vif_data <- vif_data[, setdiff(names(vif_data), drop), drop = FALSE]
}
vif_steps <- bind_rows(vif_log)
vif_final <- tibble(variable = names(v), vif = round(v, 2)) |> arrange(desc(vif))
write_csv(bind_rows(vif_steps |> mutate(stage = "dropped"),
                    vif_final |> rename(dropped = variable) |> mutate(stage = "retained")),
          file.path(out_dir, "env_vif_steps.csv"))

# ---- Summary ----------------------------------------------------------------

message("\nHighly correlated pairs (|r| > ", cor_threshold, "): ",
        sum(cor_long$high), " of ", nrow(cor_long))
message("\nVIF screening (threshold ", vif_threshold, ") retained:")
print(vif_final |> mutate(name = bio_names[variable]), n = Inf)

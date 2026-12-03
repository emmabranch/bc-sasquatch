# =============================================================================
# 00_config.R
# Shared settings used by the modelling scripts
# Source at the top of each script: source("R/00_config.R")
# =============================================================================

# Study area and training regions (Natural Earth ISO 3166-2 codes)
regions_keep <- c("CA-BC" = "BC", "US-WA" = "WA", "US-OR" = "OR")

# Environmental predictors chosen in step 5 (see notes/decisions.md):
# all pairwise |r| <= 0.61 and all VIF < 10 across the study area
env_vars <- c("bio10", "bio6", "bio12", "bio18", "bio15", "elev")

# Shared file paths
env_file      <- "data-interim/env_pnw_5m.tif"
occ_main_file <- "data-interim/occurrences_main_thinned.csv"
occ_bc20_file <- "data-interim/occurrences_sens_bc20km_thinned.csv"

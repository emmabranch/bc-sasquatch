# =============================================================================
# 15_observer_bias.R
# Observer bias: reporting rates, report curves, and seasonality
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Treats BFRO reports as a passive surveillance system and asks how much of
# their geography and timing follows observer activity. Wildlife recording
# (GBIF human observations of wild mammals, mostly iNaturalist) is the
# measure of observer activity, as in the target-group background.
#
# 1. Reporting rate ratios by region, with 95% confidence intervals
#    Rate = Sasquatch reports per 100 cells with wildlife records (main),
#    and per 10,000 wildlife records (alternative denominator).
#    RR and 95% CI on the log scale, treating the denominators as fixed
#    (as for person-time): SE(log RR) = sqrt(1/a + 1/b), where a and b are
#    the report counts in the two regions.
#    Counted two ways: all Class A and B reports from 1970 onward with a
#    location in the region (main), and the thinned model presences
#    (sensitivity; one report per 5' cell).
# 2. Reports and wildlife records per year, 1970 to 2025
# 3. Reports and wildlife records by month (seasonality). Report months come
#    from the BFRO map file's date stamps; how BFRO dates reports given only a
#    season or a year is not documented (verify), so read month shares with care.
#
# Inputs
#   data-interim/reports_class_ab_1970on.csv  (03_clean_occurrences.R)
#   data-interim/occurrences_main_thinned.csv (03_clean_occurrences.R)
#   data-interim/tg_mammal_cells.csv          (07_target_group_gbif.R)
#   data-raw/gbif/<mammal download>.zip       (07_target_group_gbif.R)
#
# Output (aggregates only, publishable): data/observer_bias/
#   rate_ratios.csv, per_year.csv, per_month.csv
# =============================================================================

library(dplyr)
library(readr)
library(tidyr)

source("R/00_config.R")
source("R/00_functions.R")

out_dir <- "data/observer_bias"
dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)

first_year <- 1970
last_year  <- 2025          # 2026 is incomplete
max_unc_m  <- 10000

# ---- Reports ----------------------------------------------------------------

reports <- read_csv("data-interim/reports_class_ab_1970on.csv", show_col_types = FALSE) |>
  filter(between(year, first_year, last_year))
thinned <- read_csv(occ_main_file, show_col_types = FALSE)

# ---- Wildlife records (GBIF mammals) ------------------------------------------
# Each record is placed in its 5' cell and takes that cell's region from the
# target-group cell table (cells outside BC, WA, and OR are dropped). Same
# precision rule as elsewhere: uncertainty 10 km or less, or not given.

tg_cells <- read_csv("data-interim/tg_mammal_cells.csv", show_col_types = FALSE)
mammal_key <- readLines("data-raw/gbif/mammal_download_key.txt")[1]
zip_path   <- file.path("data-raw/gbif", paste0(mammal_key, ".zip"))

mammals <- read_tsv(unz(zip_path, paste0(mammal_key, ".csv")), quote = "",
                    col_select = c(decimalLatitude, decimalLongitude,
                                   coordinateUncertaintyInMeters, year, month),
                    show_col_types = FALSE, progress = FALSE) |>
  transmute(lat = decimalLatitude, lon = decimalLongitude,
            unc_m = coordinateUncertaintyInMeters, year, month) |>
  filter(!is.na(lat), !is.na(lon), is.na(unc_m) | unc_m <= max_unc_m) |>
  add_cell_id() |>
  inner_join(select(tg_cells, cell_id, region), by = "cell_id") |>
  filter(between(year, first_year, last_year))
message("Wildlife records placed in BC, WA, or OR (", first_year, " to ", last_year, "): ",
        format(nrow(mammals), big.mark = ","))

# ---- 1. Rate ratios ---------------------------------------------------------------

denoms <- tg_cells |>
  count(region, name = "recorded_cells") |>
  left_join(count(mammals, region, name = "wildlife_records"), by = "region")

rate_table <- function(counts, label) {
  counts |>
    left_join(denoms, by = "region") |>
    mutate(counting = label,
           per_100_cells    = 100 * reports / recorded_cells,
           per_10k_records  = 1e4 * reports / wildlife_records)
}

rates <- bind_rows(
  rate_table(count(reports, region, name = "reports"), "All Class A and B reports, 1970 to 2025"),
  rate_table(count(thinned, region, name = "reports"), "Model presences (one per 5' cell)")
)

# Rate ratio vs BC with a 95% CI (log scale; denominators treated as fixed)
rr_vs_bc <- function(d, rate_col) {
  bc <- filter(d, region == "BC")
  d |>
    filter(region != "BC") |>
    mutate(denominator = rate_col,
           rr    = .data[[rate_col]] / bc[[rate_col]],
           se    = sqrt(1 / reports + 1 / bc$reports),
           lower = exp(log(rr) - 1.96 * se),
           upper = exp(log(rr) + 1.96 * se)) |>
    select(counting, comparison = region, denominator, rr, lower, upper)
}

# One block per counting method, each compared with BC on both denominators
rate_ratios <- split(rates, rates$counting) |>
  lapply(function(d) bind_rows(rr_vs_bc(d, "per_100_cells"), rr_vs_bc(d, "per_10k_records"))) |>
  bind_rows() |>
  mutate(comparison = paste(comparison, "vs BC"),
         across(c(rr, lower, upper), \(x) round(x, 2)))

write_csv(rates |> mutate(across(where(is.double), \(x) round(x, 3))),
          file.path(out_dir, "rates_by_region.csv"))
write_csv(rate_ratios, file.path(out_dir, "rate_ratios.csv"))

# ---- 2. Per year -------------------------------------------------------------------

per_year <- tibble(year = first_year:last_year) |>
  left_join(count(reports, year, name = "reports"), by = "year") |>
  left_join(count(mammals, year, name = "wildlife_records"), by = "year") |>
  mutate(across(c(reports, wildlife_records), \(x) coalesce(x, 0L)))
write_csv(per_year, file.path(out_dir, "per_year.csv"))

# ---- 3. Per month ------------------------------------------------------------------

per_month <- tibble(month = 1:12) |>
  left_join(reports |> filter(!is.na(month)) |> count(month, name = "reports"), by = "month") |>
  left_join(mammals |> filter(!is.na(month)) |> count(month, name = "wildlife_records"), by = "month") |>
  mutate(across(c(reports, wildlife_records), \(x) coalesce(x, 0L)),
         report_share   = round(reports / sum(reports), 3),
         wildlife_share = round(wildlife_records / sum(wildlife_records), 3))
write_csv(per_month, file.path(out_dir, "per_month.csv"))

# ---- Summary -------------------------------------------------------------------------

message("\nRates by region:")
print(as.data.frame(rates |> select(counting, region, reports, recorded_cells, wildlife_records,
                                    per_100_cells, per_10k_records) |>
                      mutate(across(where(is.double), \(x) round(x, 2)))))
message("\nRate ratios vs BC (95% CI):")
print(as.data.frame(rate_ratios))
message("\nReports with a month: ", sum(per_month$reports), " of ", nrow(reports))
print(as.data.frame(per_month))

# =============================================================================
# 03_clean_occurrences.R
# Build the analysis-ready Sasquatch occurrence table for BC, WA, and OR
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Input
#   data-raw/bfro_kmz/doc.kml      BFRO geocoded reports (from 02_download)
#   data-raw/bfro_bc_reports.csv   BC report-page fields (from 01_collect)
#
# Steps
#   1. Read report points and "Location Boundaries" (uncertainty) boxes
#      from the KML. Class comes from the "Class A/B/C" folder each report
#      sits in.
#   2. Assign each point to BC, WA, or OR using Natural Earth state and
#      province boundaries. Points within 5 km of a boundary (e.g. on small
#      coastal islands the generalised coastline misses) go to the nearest
#      region.
#   3. Apply the inclusion criteria, recording how many reports each one
#      removes (for the Methods page):
#        - Class A or B
#        - Report year 1970 or later (matches the WorldClim 1970-2000 baseline)
#        - Positional uncertainty 10 km or less, or no box given
#   4. Assign each report to a 5 arc-minute cell on the WorldClim grid and
#      thin to one report per cell (main analysis set).
#
# Output (all in data-interim/, which is gitignored: point coordinates are
# never published)
#   occurrences_clean.csv          all included reports, unthinned
#   occurrences_main_thinned.csv   one report per 5' cell (main model input)
#   occurrences_flow.csv           exclusion counts by region
#   occurrences_sens_bc20km_thinned.csv   sensitivity set: BC boxes <= 20 km
#
# Packages: install once with
#   install.packages(c("sf", "xml2", "dplyr", "stringr", "readr", "tidyr",
#                      "rnaturalearth"), repos = "https://cloud.r-project.org")
#   install.packages("rnaturalearthhires",
#                    repos = "https://ropensci.r-universe.dev")
# =============================================================================

library(xml2)
library(sf)
library(dplyr)
library(stringr)
library(readr)
library(tidyr)

# ---- Settings ---------------------------------------------------------------

kml_file     <- "data-raw/bfro_kmz/doc.kml"
bc_page_file <- "data-raw/bfro_bc_reports.csv"
out_dir      <- "data-interim"

min_year       <- 1970   # WorldClim 2.1 baseline is 1970-2000
max_box_km     <- 10     # roughly one 5 arc-minute cell
border_buff_m  <- 5000   # snap distance for points just outside a region
cells_per_deg  <- 12     # 5 arc-minute grid = 12 cells per degree

regions_keep <- c("CA-BC" = "BC", "US-WA" = "WA", "US-OR" = "OR")

dir.create(out_dir, showWarnings = FALSE)

# ---- 1. Read the KML ---------------------------------------------------------

kml <- read_xml(kml_file)
kml <- xml_ns_strip(kml)   # drop the KML namespace so XPath stays simple

# 1a. Report points. Each sits inside a folder named "Class A", "Class B",
#     or "Class C"; the placemark description starts "Report <number>: ...".
point_nodes <- xml_find_all(kml, "//Placemark[Point]")

points <- tibble(
  # Structure is Reports > Class X > (one folder per report) > Placemark,
  # so look for the nearest ancestor folder whose name starts with "Class"
  folder      = xml_text(xml_find_first(
    point_nodes, "ancestor::Folder[starts-with(normalize-space(name), 'Class')][1]/name"
  )),
  description = xml_text(xml_find_first(point_nodes, "description")),
  when        = xml_text(xml_find_first(point_nodes, "TimeStamp/when")),
  coords      = xml_text(xml_find_first(point_nodes, "Point/coordinates"))
) |>
  mutate(
    report_id = as.integer(str_match(description, "Report (\\d+):")[, 2]),
    class     = str_match(folder, "Class ([ABC])")[, 2],
    lon       = as.numeric(str_match(coords, "^\\s*(-?[\\d.]+),")[, 2]),
    lat       = as.numeric(str_match(coords, "^\\s*-?[\\d.]+,(-?[\\d.]+)")[, 2]),
    year      = as.integer(str_sub(str_trim(when), 1, 4)),
    month     = as.integer(str_sub(str_trim(when), 6, 7))
  ) |>
  filter(!is.na(report_id), !is.na(lat), !is.na(lon)) |>
  select(report_id, class, year, month, lat, lon) |>
  distinct(report_id, .keep_all = TRUE)

# 1b. Uncertainty boxes: polygons named "Location Boundaries for Report N".
#     Size is the longest side in km. Malformed boxes (missing numbers in
#     the coordinate string) are treated as "no usable box".
box_nodes <- xml_find_all(kml, "//Placemark[Polygon]")

box_size_km <- function(coord_string) {
  pairs <- str_split(str_squish(coord_string), " ")[[1]]
  xy <- str_split_fixed(pairs, ",", 3)
  x <- suppressWarnings(as.numeric(xy[, 1]))
  y <- suppressWarnings(as.numeric(xy[, 2]))
  if (any(is.na(x)) || any(is.na(y)) || length(x) < 3) return(NA_real_)
  height_km <- (max(y) - min(y)) * 111.0
  width_km  <- (max(x) - min(x)) * 111.0 * cos(mean(y) * pi / 180)
  max(height_km, width_km)
}

boxes <- tibble(
  name   = xml_text(xml_find_first(box_nodes, "name")),
  coords = xml_text(xml_find_first(box_nodes, ".//coordinates"))
) |>
  mutate(report_id = as.integer(str_match(name, "Report (\\d+)")[, 2])) |>
  filter(!is.na(report_id)) |>
  mutate(box_km = vapply(coords, box_size_km, numeric(1))) |>
  group_by(report_id) |>
  summarise(box_km = max(box_km), .groups = "drop")  # one box per report

points <- points |>
  left_join(boxes, by = "report_id") |>
  mutate(box_status = case_when(
    !report_id %in% boxes$report_id ~ "none",
    is.na(box_km)                   ~ "malformed",
    TRUE                            ~ "ok"
  ))

message(nrow(points), " report points read; ", sum(points$box_status == "ok"),
        " with a usable uncertainty box")

# ---- 2. Assign regions ------------------------------------------------------

get_regions <- function() {
  rnaturalearth::ne_states(country = c("Canada", "United States of America"),
                           returnclass = "sf") |>
    filter(iso_3166_2 %in% names(regions_keep)) |>
    transmute(region = unname(regions_keep[iso_3166_2]))
}
if (!exists("regions")) regions <- get_regions()
# Natural Earth polygons contain a few duplicate vertices that sf's
# spherical geometry engine (s2) rejects; repair them first
regions <- st_make_valid(regions)

# Pre-filter to a generous box around the study area, for speed
pts_sf <- points |>
  filter(between(lon, -140, -110), between(lat, 41, 61)) |>
  st_as_sf(coords = c("lon", "lat"), crs = 4326, remove = FALSE)

# Points inside a region
inside <- st_join(pts_sf, regions, join = st_within, left = TRUE)

# Points outside all regions but within the snap distance: nearest region
outside <- filter(inside, is.na(region)) |> select(-region)
if (nrow(outside) > 0) {
  nearest <- st_nearest_feature(outside, regions)
  dist_m  <- as.numeric(st_distance(outside, regions[nearest, ], by_element = TRUE))
  outside$region <- ifelse(dist_m <= border_buff_m, regions$region[nearest], NA)
}

occ <- bind_rows(filter(inside, !is.na(region)), outside) |>
  st_drop_geometry() |>
  filter(!is.na(region)) |>
  distinct(report_id, .keep_all = TRUE)

# For BC, fill a missing KMZ year from the report page if available
if (file.exists(bc_page_file)) {
  bc_pages <- read_csv(bc_page_file, show_col_types = FALSE) |>
    transmute(report_id, page_year = as.integer(str_extract(year, "(19|20)\\d\\d")))
  occ <- occ |>
    left_join(bc_pages, by = "report_id") |>
    mutate(year = coalesce(year, page_year)) |>
    select(-page_year)
}

# ---- 3. Inclusion criteria, with a flow table -------------------------------

flow_step <- function(data, label) {
  data |> count(region, name = "n") |> mutate(step = label)
}

s0 <- occ
s1 <- filter(s0, class %in% c("A", "B"))
s2 <- filter(s1, !is.na(year), year >= min_year)
s3 <- filter(s2, box_status != "ok" | box_km <= max_box_km)

clean <- s3 |>
  mutate(
    # Cell index on the WorldClim 5' grid (origin at 180 W, 90 N)
    cell_col = floor((lon + 180) * cells_per_deg),
    cell_row = floor((90 - lat) * cells_per_deg),
    cell_id  = paste(cell_row, cell_col, sep = "_")
  ) |>
  arrange(region, report_id)

# ---- 4. Thin to one report per 5' cell --------------------------------------
# Within a cell keep, in order: Class A over B, smaller uncertainty box,
# then the lowest report number (so results are reproducible).
thin_cells <- function(data) {
  data |>
    arrange(cell_id, class, coalesce(box_km, Inf), report_id) |>
    distinct(cell_id, .keep_all = TRUE)
}
thinned <- thin_cells(clean)

# ---- 4b. Sensitivity set: looser BC precision -------------------------------
# BC locations are less precise than US ones, so the 10 km rule removes
# 30 of 86 eligible BC reports. This set allows BC boxes up to 20 km
# (WA and OR unchanged) to test whether that choice changes the BC map.
max_box_km_bc_sens <- 20

sens_bc20 <- s2 |>
  filter(box_status != "ok" |
           box_km <= ifelse(region == "BC", max_box_km_bc_sens, max_box_km)) |>
  mutate(
    cell_col = floor((lon + 180) * cells_per_deg),
    cell_row = floor((90 - lat) * cells_per_deg),
    cell_id  = paste(cell_row, cell_col, sep = "_")
  ) |>
  thin_cells()

flow <- bind_rows(
  flow_step(s0, "1. In BC, WA, or OR (KMZ point)"),
  flow_step(s1, "2. Class A or B"),
  flow_step(s2, paste0("3. Year ", min_year, " or later")),
  flow_step(s3, paste0("4. Uncertainty box <= ", max_box_km, " km or none")),
  flow_step(thinned, "5. Thinned to one per 5' cell")
) |>
  pivot_wider(names_from = region, values_from = n, values_fill = 0) |>
  select(step, any_of(c("BC", "WA", "OR"))) |>
  mutate(total = rowSums(across(any_of(c("BC", "WA", "OR")))))

# ---- Save and summarise -----------------------------------------------------

write_csv(clean,   file.path(out_dir, "occurrences_clean.csv"))
write_csv(thinned, file.path(out_dir, "occurrences_main_thinned.csv"))
write_csv(flow,    file.path(out_dir, "occurrences_flow.csv"))
write_csv(sens_bc20, file.path(out_dir, "occurrences_sens_bc20km_thinned.csv"))

# Report counts for site figures (hero stripes, report curves): every Class A
# or B report from 1970 onward in BC, WA, or OR, before the precision filter.
# No coordinates, so this summary is safe to publish.
s2 |>
  select(report_id, region, class, year, month) |>
  write_csv(file.path(out_dir, "reports_class_ab_1970on.csv"))

message("\nInclusion flow:")
print(flow, width = Inf)
message("\nMain analysis set by region and class:")
print(count(thinned, region, class) |> pivot_wider(names_from = class, values_from = n, values_fill = 0))
message("\nUncertainty box status in main set:")
print(count(thinned, box_status))
message("\nSensitivity set (BC boxes up to ", max_box_km_bc_sens, " km), thinned:")
print(count(sens_bc20, region))

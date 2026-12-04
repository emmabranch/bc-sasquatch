# =============================================================================
# 12_hero_stripes.R
# Hero background for the site: one stripe per year, brighter in years with
# more Class A and B BFRO reports in BC, Washington, and Oregon
#
# Project: Where would Sasquatch live? (bc-sasquatch)
# Author:  Emma Branch
#
# Input:  data-interim/reports_class_ab_1970on.csv (from 03_clean_occurrences.R)
# Output: figures/banner_stripes.png   (hero background, as in the brand kit)
#         data/reports_per_year.csv    (counts only; published for downloads)
#
# Colours run from deep orange (few reports) to pale apricot (most reports).
# In the Pop hero style the hero lays a blaze-orange wash over the stripes,
# nearly solid behind the text and fading to the right, so ink text stays
# readable and the stripes show on the right-hand side.
# 2026 is left out because the year is not complete.
# =============================================================================

library(dplyr)
library(readr)
library(ggplot2)

first_year <- 1970
last_year  <- 2025

reports <- read_csv("data-interim/reports_class_ab_1970on.csv", show_col_types = FALSE)

per_year <- reports |>
  filter(between(year, first_year, last_year)) |>
  count(year, name = "reports") |>
  tidyr::complete(year = first_year:last_year, fill = list(reports = 0))

dir.create("data", showWarnings = FALSE)
write_csv(per_year, "data/reports_per_year.csv")

p <- ggplot(per_year, aes(year, 1, fill = reports)) +
  geom_tile(width = 1) +
  scale_fill_gradientn(colours = c("#8A2E00", "#D9520B", "#FF8A3D", "#FFE3C2"),
                       limits = c(0, max(per_year$reports))) +
  scale_x_continuous(expand = c(0, 0)) +
  scale_y_continuous(expand = c(0, 0)) +
  theme_void() +
  theme(legend.position = "none", plot.margin = margin(0, 0, 0, 0))

dir.create("figures", showWarnings = FALSE)
ggsave("figures/banner_stripes.png", p, width = 16, height = 4, dpi = 120,
       device = ragg::agg_png)

cat("Stripes:", first_year, "to", last_year, "|",
    sum(per_year$reports), "reports | busiest year:",
    per_year$year[which.max(per_year$reports)], "(", max(per_year$reports), ")\n")

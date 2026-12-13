# Where would Sasquatch live? A species distribution model for British Columbia

[![Monthly build check](https://github.com/emmabranch/bc-sasquatch/actions/workflows/monthly-check.yml/badge.svg)](https://github.com/emmabranch/bc-sasquatch/actions/workflows/monthly-check.yml)

Sasquatch reports from British Columbia, Washington, and Oregon, modelled with the same species distribution modelling (SDM) methods used for real species. The aim is to show what observer bias and data quality do to a habitat suitability map. An update of Lozier, Aniello and Hickerson (2009) for BC.

**Live site:** https://emmabranch.github.io/bc-sasquatch/ · **More projects:** [github.com/emmabranch](https://github.com/emmabranch)

![Stripes, one per year from 1970 to 2025, brighter in years with more reports](figures/banner_stripes.png)

> This is a personal project. It is not affiliated with or endorsed by the Bigfoot Field Researchers Organization (BFRO). It does not test whether Sasquatch exists.

## What it does

- Collects Class A and B report metadata for BC from the BFRO website (rate-limited, keeping only report ID, date, class, and location) and report locations for BC, Washington, and Oregon from the BFRO map file.
- Cleans and thins reports to one per 5 arc-minute grid cell (617 reports used), with a 20 km location-uncertainty sensitivity set for BC.
- Fits MaxEnt models (`maxnet`, tuned with `ENMeval` and spatial block cross-validation) with six WorldClim 2.1 predictors screened for collinearity.
- Corrects for observer bias with a target-group background of GBIF wild mammal records, and compares the result with an uncorrected model.
- Runs sensitivity analyses: Class A only, a stricter BC location limit, and a model trained on Washington and Oregon only and evaluated on BC.
- Models the American black bear the same way and measures niche overlap (Schoener's D, Warren's I) in geographic and environmental space, with equivalency and similarity tests (`ecospat`).
- Treats reports as passive surveillance data: reporting rates per unit of sampling effort, rate ratios with 95% confidence intervals, and temporal patterns.
- Publishes a Quarto site with an interactive Leaflet map, a guided tour, and downloadable outputs.

## Main results

| Measure | Result |
|---|---|
| Corrected model (validation AUC, CBI) | 0.76, 0.78 |
| Uncorrected model (validation AUC, CBI) | 0.88, 0.71 |
| Correlation between the two maps (Spearman ρ) | 0.977 |
| Model trained on WA and OR, evaluated on BC (AUC) | 0.60 |
| Niche overlap with black bear, environmental space (Schoener's D) | 0.59 |
| Reporting rate ratio, Washington vs BC (95% CI) | 12.97 (10.33 to 16.28) |

Full methods and caveats are on the [Methods](https://emmabranch.github.io/bc-sasquatch/methods.html) page.

## Privacy

- No witness names or report text are collected or stored.
- Report coordinates are never published. The site and downloads give counts only, on a grid of about 55 km.
- Point-level files stay in `data-raw/` and `data-interim/`, which are not in Git.

## Data and licences

| Source | Use | Licence or terms |
|---|---|---|
| [BFRO](https://www.bfro.net/) | Sasquatch report dates, classes, and locations | No licence stated; used with credit, no report text reproduced |
| [GBIF.org](https://www.gbif.org/) (2026), [doi:10.15468/dl.8b6be6](https://doi.org/10.15468/dl.8b6be6) | American black bear records | CC BY-NC 4.0 |
| [GBIF.org](https://www.gbif.org/) (2026), [doi:10.15468/dl.248szf](https://doi.org/10.15468/dl.248szf) | Wild mammal records (target-group background) | CC BY-NC 4.0 |
| [WorldClim 2.1](https://www.worldclim.org/) (Fick and Hijmans 2017) | Climate and elevation predictors | Non-commercial use; no redistribution, so no WorldClim values are published here |
| [Natural Earth](https://www.naturalearthdata.com/) | Boundaries | Public domain |

- **Code:** MIT licence (see `LICENSE`).
- **Outputs** (maps, figures, tables, downloads): CC BY-NC 4.0, credit Emma Branch, because they are built on CC BY-NC GBIF records.
- Source and licence notes: `notes/data-sources.md`. Every analysis decision, with numbers: `notes/decisions.md`.

## Repository structure

| Folder | Contents | In Git? |
|---|---|---|
| `R/` | Numbered, commented analysis scripts | Yes |
| `data-raw/` | Downloads and extracts (point-level) | No |
| `data-interim/` | Cleaned intermediate files and model objects | No |
| `data/` | Generalised outputs used by the site and offered for download | Yes |
| `notes/` | Data source log and decisions log | Yes |
| `figures/`, `images/`, `js/` | Site figures, graphics, and map code | Yes |
| `docs/` | Rendered site (GitHub Pages) | Yes |

## How to reproduce

Requires R (4.3 or later) and Quarto. Packages: `httr2`, `rvest`, `xml2`, `sf`, `terra`, `rnaturalearth`, `rnaturalearthhires`, `rgbif`, `maxnet`, `ENMeval`, `ecospat`, `ade4`, `dplyr`, `tidyr`, `purrr`, `readr`, `stringr`, `jsonlite`, `ggplot2`.

GBIF downloads need a free GBIF account, with `GBIF_USER`, `GBIF_PWD`, and `GBIF_EMAIL` set in `~/.Renviron`.

```bash
Rscript R/01_collect_bfro_bc.R          # BC report metadata (slow: 5 to 10 s between requests)
Rscript R/02_download_bfro_kmz.R        # BFRO map file
Rscript R/03_clean_occurrences.R
Rscript R/04_env_layers.R               # WorldClim download and predictor screening
Rscript R/05_bears_gbif.R
Rscript R/06_model_sasquatch_baseline.R
Rscript R/07_target_group_gbif.R
Rscript R/08_model_sasquatch_tgb.R
Rscript R/09_sensitivity.R
Rscript R/10_model_bear.R
Rscript R/11_niche_overlap.R
Rscript R/12_hero_stripes.R
Rscript R/13_map_data.R
Rscript R/14_downloads.R
Rscript R/15_observer_bias.R
Rscript R/16_overlap_figure_data.R
quarto render
```

Scripts 01 and 02 contact bfro.net. Please keep the rate limit if you rerun them. Model fitting (06 to 11) takes a while; each script reuses saved results in `data-interim/` when present.

## Limitations

- Reports are not a random sample: they depend on who is outdoors, who reports, and to whom. The target-group correction addresses sampling effort only, not reporting propensity or misidentification.
- The climate baseline (1970 to 2000) does not match every report year.
- BC has few reports (56 in the main set), so BC-specific results are uncertain.

## Reference

Lozier, J. D., Aniello, P., and Hickerson, M. J. (2009). Predicting the distribution of Sasquatch in western North America: anything goes with ecological niche modelling. *Journal of Biogeography* 36(9): 1623-1627. https://doi.org/10.1111/j.1365-2699.2009.02152.x

## About me

I'm Emma Branch, an epidemiologist and data analyst in British Columbia, and a PhD candidate in Population and Public Health at the University of British Columbia. I've spent about 10 years working with health research data, including registry analytics, REDCap database design, data governance, and performance measurement. I mostly work in R, SAS, and SQL, and build reports and tools with Quarto, Shiny, leaflet, and Power BI. Lately I've been applying the same habits to environmental and ocean data, mostly because I like maps and fish.

[More projects](https://github.com/emmabranch) · [LinkedIn](https://www.linkedin.com/in/embranch/) · emma.branch@gmail.com

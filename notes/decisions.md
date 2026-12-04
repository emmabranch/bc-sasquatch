# Analysis decisions log

Decisions made during the analysis, with reasons, for the Methods page.

## Occurrence data (steps 2 to 4, 2026-12-03)

- Locations come from BFRO's KMZ file, not report pages (5 of 125 BC
  report pages carry coordinates; the KMZ has points for 89).
- Training region: BC, WA, and OR together; predictions made across BC.
- Inclusion: Class A or B; report year 1970 or later (WorldClim 2.1
  baseline is 1970-2000); uncertainty box 10 km or less, or none.
- Thinning: one report per 5 arc-minute cell (Class A preferred, then
  smaller uncertainty, then lowest report number).
- Main set: 617 reports (BC 56, WA 396, OR 165).
- Sensitivity analyses planned:
  - Class A only
  - BC uncertainty up to 20 km (BC 77, WA 396, OR 165)
  - Train on WA and OR only, then evaluate against BC locations
    (replaces the BC-only model, which is not feasible with 56 BC reports)

## Environmental predictors (step 5, 2026-12-03)

- Source: WorldClim 2.1 bioclim and elevation, 5 arc-minutes.
- Screening across 27,501 study-area cells: 47 of 190 pairs had
  |r| > 0.7. Stepwise VIF (threshold 10) retained 9 variables, but two
  retained pairs still had |r| > 0.7 (bio3-bio9 0.74, bio2-bio18 -0.74)
  and the set included bio8 and bio9, which are prone to spatial
  artefacts from abrupt switches in which quarter is wettest or driest.
- Chosen set (hand-picked for ecological interpretability, all pairwise
  |r| <= 0.61, all VIF < 10):

  | Variable | Meaning | VIF |
  |---|---|---|
  | bio10 | Mean temperature of warmest quarter | 4.54 |
  | bio6 | Min temperature of coldest month | 6.07 |
  | bio12 | Annual precipitation | 8.63 |
  | bio18 | Precipitation of warmest quarter | 4.60 |
  | bio15 | Precipitation seasonality | 1.77 |
  | elev | Elevation | 2.72 |

- Land cover to be added later, then rescreened.

## Black bear occurrences (step 6, 2026-12-03)

- GBIF download 10.15468/dl.8b6be6 (13,033 records in the study box;
  taxon key 7F2KC, Catalogue of Life Extended Release, rgbif 3.9.0).
- Filters at GBIF: has coordinates, no geospatial issues, present,
  1970 or later; human observation, preserved specimen, machine
  observation, or occurrence.
- Local cleaning: same regions and 5 km snap as Sasquatch; uncertainty
  10 km or less or not given; coordinates to 2+ decimal places.
- Thinned set: 2,614 cells (BC 1,688, WA 519, OR 407); 2,591 human
  observations and 23 preserved specimens.
- Licences in thinned set: CC BY-NC 2,156, CC BY 244, CC0 214.
  Only derived model outputs (maps, statistics) will be published, not
  the records. Whether a portfolio site linked to a business counts as
  non-commercial use under CC BY-NC is (verify); a CC0 and CC BY only
  sensitivity check is possible if needed (458 cells).
- Note for the bias analysis: in BC, bear cells outnumber Sasquatch
  cells about 30 to 1 (1,688 vs 56), but in WA the counts are similar
  (519 vs 396) and in OR closer still (407 vs 165). The two datasets
  have different observer processes (iNaturalist users vs BFRO
  witnesses), which matters for the niche overlap comparison.

## Baseline Sasquatch model (step 7, 2026-12-03)

- 615 presences used (2 dropped for missing environmental data at the
  coast); 10,000 uniform random background cells; maxnet via ENMeval
  2.0.6; spatial block cross-validation (4 blocks, lat_lon).
- Blocks by region: blocks 1 and 2 are OR and southern WA; all 56 BC
  presences fall in blocks 3 and 4 with northern WA. No block tests
  transfer into BC alone (covered by the WA+OR-only sensitivity model).
- Selected (lowest or.10p.avg, then highest auc.val.avg): LQ, rm 0.5.
  Training AUC 0.885; validation AUC 0.877 (SD 0.081); AUC difference
  0.077; 10th-percentile omission 0.139; MTP omission 0.002; 11
  coefficients. Lowest AICc: H, rm 0.5 (validation AUC 0.881, OR10 0.150).
- CBI not calculated (ecospat not installed); install before the
  bias-corrected model and refit both.
- BC predictions (cloglog): median 0.022; 5% of BC cells >= 0.5.
  Mean suitability falls with latitude: 0.39 at 48-50 N, 0.004 at
  58-60 N. Highest values: southern Vancouver Island, the Lower
  Mainland and Fraser Valley, the Sunshine Coast, and a few coastal
  valleys in the northwest.

## Bias-corrected model, target-group background (step 8, 2026-12-03)

- Target group: GBIF human observations of wild mammals (class Mammalia,
  COL XR key 6224G), study box, 1970 or later. 391,692 records; 323,231
  after cleaning; 8,750 occupied 5' cells (BC 4,245, OR 2,416, WA 2,089).
  Most-recorded: mule deer 15%, harbour seal 9%, eastern grey squirrel 7%;
  6% identified above species level; black bear 4%.
- Background: all 8,629 target-group cells with environmental data
  (BC 4,170, OR 2,397, WA 2,062). Fewer than 10,000, so all were used.
- Baseline refitted with ecospat installed (same background seed):
  results unchanged; CBI 0.709.
- Two candidates (H rm 3, H rm 4) failed on block 1 with a maxnet
  matrix error and have NA results; excluded from selection.
- Selected: LQ, rm 1. Validation AUC 0.762 (SD 0.131); CBI 0.779;
  10th-percentile omission 0.131. AUC is lower than the baseline's
  because it is measured against observed places, not the whole
  landscape; the two AUCs are not directly comparable. CBI is higher.
- Agreement with baseline: Spearman rho 0.977 (study area), 0.961 (BC).
  BC median suitability 0.022 to 0.089; share >= 0.5 from 5.0% to 6.6%.
  Values rise most in the north (58-60 N: 0.004 to 0.033) but the
  ranking of places hardly changes.
- Reporting imbalance not corrected by the target group:
  share of Sasquatch presences vs share of target-group cells:
  BC 9.1% vs 48.3% (ratio 0.19); WA 64.1% vs 23.9% (2.68);
  OR 26.8% vs 27.8% (0.97). Per mammal-observation cell, Sasquatch
  reports are about 14 times more common in WA than in BC. Likely
  differences in reporting to BFRO by jurisdiction (cause not
  established; (verify) before stating any reason).

## Sensitivity analyses (step 9, 2026-12-03)

All use target-group background; compared with the main model (sasq_tgb).

| Analysis | Presences (BC) | Settings | Val. AUC | CBI | OR10 | BC median | BC >= 0.5 | rho vs main (BC) |
|---|---|---|---|---|---|---|---|---|
| Main | 615 (56) | LQ rm 1 | 0.762 | 0.779 | 0.131 | 0.089 | 6.6% | 1 |
| A. Class A only | 285 (23) | LQ rm 2 | 0.734 | 0.522 | 0.113 | 0.100 | 6.4% | 0.965 |
| B. BC up to 20 km | 636 (77) | LQ rm 1 | 0.758 | 0.768 | 0.135 | 0.110 | 7.1% | 0.998 |
| C. Trained on WA and OR | 559 (0) | LQH rm 0.5 | 0.732 | 0.635 | 0.124 | 0.086 | 19.9% | 0.440 |

- A and B: the BC map is robust to report class and to the 10 km
  precision rule. Class A only has a lower CBI, consistent with fewer
  presences.
- C, independent evaluation on the 56 BC presences against BC
  target-group cells: AUC 0.595, CBI 0.49, omission at the training
  10th-percentile threshold 0.304 (0.10 expected).
- C predicts much of the BC coast (central and north coast fjords,
  Haida Gwaii) and the Columbia and Kootenay valleys as suitable
  (BC 90th percentile 0.764 vs 0.370). BC reports are concentrated in
  the south, so the WA and OR model transfers poorly to BC. Plain
  reading: on climate alone, western WA conditions extend up the BC
  coast, but BC reports do not follow them; the BC map depends on
  including BC reports. C is a complex model (56 coefficients) and may
  extrapolate; a MESS or similar extrapolation check is an option.

## Black bear model and niche overlap (step 10, 2026-12-03)

Bear model (same background, predictors, and procedure as main model):
- 2,609 presences; selected LQH rm 4; validation AUC 0.670 (SD 0.10);
  CBI 0.613; OR10 0.044; 26 coefficients.
- Blocks 3 and 4 are BC only (652 each); blocks 1 and 2 mix BC, WA, OR.
- BC median suitability 0.656; 96.1% of BC cells >= 0.5. Bears are
  recorded across most places people record mammals, so the model
  discriminates weakly against the target-group background (expected for
  a widespread generalist).

Niche overlap, Sasquatch (main model) vs black bear:
- Geographic (prediction maps): D 0.554, I 0.849 (study area);
  D 0.598, I 0.867 (BC).
- Environmental (ecospat, PCA on 6 predictors calibrated on 8,629
  target-group cells; axes 1 and 2 explain 44.8% and 33.3%):
  D 0.589, I 0.813.
- Equivalency test (1,000 reps, alternative "lower"): p = 0.001;
  mean simulated D 0.833. Observed overlap is lower than expected if
  both sets of records came from one niche: niches not equivalent.
- Similarity test (1,000 reps, rand.type 1, alternative "higher"):
  p = 0.039; mean simulated D 0.180. Overlap is higher than expected
  from the shared environment alone.
- Plain reading: more similar than chance, but not identical. Sasquatch
  reports occupy part of the bear's niche (bears are widespread).
- Caveats: unequal and large samples (615 vs 2,609) give the equivalency
  test high power to detect small differences. Lozier et al. (2009)
  described the two niches as statistically indistinguishable; check
  exactly which tests and wording they used before comparing (verify).
- PCA loadings printed by the script are on an unexpected scale
  (values up to about 84, not correlations between -1 and 1; likely
  from the unnormalised row weights) (verify). Signs and
  relative sizes are correct; axis 1 is mainly winter cold (bio6) and
  elevation, axis 2 mainly summer precipitation vs summer warmth
  (bio18 vs bio10). Recompute as correlations for any figure. D values
  are unaffected (uniform scaling of both axes).

## Downloads (2026-12-03)

- Offered: corrected and uncorrected Sasquatch suitability (GeoTIFF, 0 to
  100), reports per year and per coarse grid square (CSV), niche overlap
  table, README with citations. Licence for these outputs: CC BY 4.0.
- Not offered: black bear map (most records CC BY-NC; shown on site only),
  WorldClim layers (no licence stated on the WorldClim site).
- Map readout still shows WorldClim climate values per cell (verify that
  displaying derived values is acceptable).

## Licence check (2026-12-03)

- Both GBIF downloads carry CC BY-NC 4.0 (checked via the GBIF download API).
  Outputs (downloads, figures, tables) relicensed from CC BY 4.0 to
  CC BY-NC 4.0. Use is non-commercial in good faith (free personal
  portfolio); do not reuse in paid work without checking (verify if needed).
- WorldClim terms: no redistribution without permission. Removed the six
  climate and elevation fields from grid.json (and from 13_map_data.R) and the
  climate sentence from the map readout. Maps made from the data stay.

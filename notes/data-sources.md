# Data source and licence log

Checked items are marked with the date. Anything not yet confirmed is
marked (verify).

## 1. BFRO sighting reports (checked 2026-12-03)

**Terms and access**

- robots.txt: none (bfro.net/robots.txt returns 404), so no crawl rules or
  crawl delay are declared.
- Terms of use: no terms-of-use page found. Pages carry only
  "Copyright (c) 2025 BFRO.net".
- Report narratives are copyrighted text written by witnesses and
  investigators. We do not store or republish them.
- Decision: collect politely (one request every 5 to 10 seconds, identified
  user agent), keep only report ID, date fields, class, and coordinates, and
  credit BFRO on the site. Optional: email BFRO to tell them about the
  project (Emma to decide; Claude sends nothing).

**What exists (counts from the BFRO geographic index, 2026-12-03)**

| Region | Listed reports | Most recent report |
|---|---|---|
| British Columbia | 138 | 11-2026 |
| Washington | 736 | 10-2026 |
| Oregon | 262 | 11-2025 |

- The BC page (show_county_reports.asp?state=ca-bc) links 125 reports
  (Classes A, B, and C), not the 138 in the index. Reason for the gap
  unknown (verify; possibly reports withheld at witness request).
- BC is listed at province level, not by county.
- Each report page has structured fields: report number, class, year,
  season, month, date, province, nearest town, nearest road, and location
  details.
- Coordinates, where present, appear in an "Investigator note" inside the
  location details as "Longitude/Latitude coordinates: lat, lon" (despite
  the label, the order in the example checked was latitude, longitude).
  Coordinates also appear in degrees-minutes-seconds format.

**Collection results (R/01_collect_bfro_bc.R, run 2026-12-03)**

- 125 of 125 linked reports collected; no failures after fixing page
  encoding (pages are iso-8859-1 / windows-1252, not UTF-8).
- Class: A 52, B 69, C 4.
- Usable coordinates: 5 of 125 (4%); 1 more mentions coordinates in a
  format not parsed. 112 of 125 have a nearest town.
- Report years: 112 from 1970 onward, 86 from 1990 onward; peak in the
  2000s (54). Earliest items include 1920s to 1930s newspaper accounts.
- Season: summer 55, fall 30, spring 19, winter 19, unknown 2.
- Implication: BC reports cannot support point-level model training on
  their own. Options are set out for step 3.

**Privacy**

- Report pages show the witness name ("Submitted by witness ..."). Drop it.
- Location details and nearest road can include house numbers, and some
  coordinates point to driveways. Raw points stay in data-raw/ (gitignored).
  Published maps and files use generalised locations only (e.g. 10 km grid
  cells; resolution to be decided).

## 2. timothyrenner/bfro_sightings_data (checked 2026-12-03)

- MIT licence (code, Copyright 2017 Timothy Renner).
- Coordinates do NOT come from report pages. The pipeline downloads BFRO's
  own Google Earth file of all geocoded reports,
  http://www.bfro.net/app/AllReportsKMZ.aspx (AllBFROReports.kmz, about
  551 KB, regenerated 2026-12-03), and reads latitude and longitude from
  each placemark. It joins these to scraped reports by report number.
- Its scraper obeys robots.txt with a 0.25 s delay (ours is 5 to 10 s).
- KMZ contents (R/02_download_bfro_kmz.R, downloaded 2026-12-03):
  - 4,499 report points (Classes A, B, C) with report number, class,
    date, and short title. No witness names.
  - 2,821 "Location Boundaries" boxes, one per report where given, which
    describe positional uncertainty. Longest side: median 1.9 km,
    75th percentile 7.3 km, 90th percentile 18 km.
  - BC: 89 of 125 reports have a point (A 33, B 56); 88 inside BC;
    81 are Class A or B and from 1970 onward. 82 have a box (median
    7.3 km, maximum 120 km).
  - Agreement with report-page coordinates: 4 of 5 identical (within
    0.04 km); 1 differs by 16 km (report 35539) (verify which is right).
  - Approximate counts by bounding box: WA 619, OR 159 (index lists
    736 and 262; state boundaries to be applied properly in step 4).
  - Only 5 locations are shared by 3 or more reports, so there is little
    sign of county-centroid placement.

## 2b. BC Geographical Names (fallback for BC towns)

- Official BC place-name database with a public REST API (no key needed).
- Licence: Open Government Licence - British Columbia; API use under the
  BC API Terms of Use. Attribution: "Contains information licensed under
  the Open Government Licence - British Columbia." (verify that the BCGNWS
  catalogue record specifies OGL-BC)

## 3. Black bear occurrences (to check in a later step)

- GBIF (licence per dataset; CC0, CC BY, or CC BY-NC). Checked 2026-12-03:
  both downloads (10.15468/dl.8b6be6 and 10.15468/dl.248szf) carry
  CC BY-NC 4.0 overall, so derived outputs are shared under CC BY-NC 4.0.
- iNaturalist research-grade via GBIF (verify)

## 4. Environmental layers (to check in a later step)

- WorldClim 2.1 bioclim: 1970-2000 averages; resolutions 30 s, 2.5 min,
  5 min, 10 min. Checked 2026-12-03: worldclim.org/about.html now states the data are
  free for academic and non-commercial use; redistribution or commercial
  use needs prior permission; maps for publication are allowed. So no
  WorldClim values are published (removed from grid.json and the map
  readout). (Earlier note: no licence stated; using it in analysis
  with citation is standard). Cite Fick and Hijmans (2017), International
  Journal of Climatology 37(12): 4302-4315.
- Elevation: CDED or MRDEM (verify; Open Government Licence - Canada)
- Land cover: ESA WorldCover 10 m 2021 v200 (checked 2026-12-06).
  - Licence: CC BY 4.0 (worldcover2021.esa.int/download; AWS Open Data
    registry). Attribution for published maps: "(c) ESA WorldCover project
    2021 / Contains modified Copernicus Sentinel data (2021) processed by
    ESA WorldCover consortium" (checked 2026-12-06 on
    esa-worldcover.org/en/data-access).
  - Citation: Zanaga, D. et al. (2022). ESA WorldCover 10 m 2021 v200.
    Zenodo. doi:10.5281/zenodo.7254221 (checked 2026-12-06 against the
    Zenodo record: Zanaga first of 16 authors, published 2022-10-28,
    CC BY 4.0).
  - Access (R/19_landcover_worldcover.R, 2026-12-06): 45 tiles read from
    the public S3 bucket at the built-in 2,250 x 2,250 overview (about
    150 m), 21 MB saved in data-raw/worldcover/ (not in Git).
  - Alternative considered: CEC NALCMS 2020 (30 m); no licence found on
    the CEC page (verify); not used.
- BC Digital Road Atlas (verify licence; Open Government Licence - BC)

## Precedent

Lozier, J. D., Aniello, P., and Hickerson, M. J. (2009). Journal of
Biogeography 36(9): 1623-1627. doi:10.1111/j.1365-2699.2009.02152.x

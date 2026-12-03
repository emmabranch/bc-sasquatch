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

## 2. timothyrenner/bfro_sightings_data

- MIT licence (code). Scraper, weather enrichment, and dbt pipeline.
- Geocoded output said to be US-only (verify against the repo code).
- Its README does not discuss BFRO permissions.
- Use: reference for WA and OR, or reuse of its parsing logic with credit.

## 3. Black bear occurrences (to check in a later step)

- GBIF (licence per dataset; CC0, CC BY, or CC BY-NC) (verify)
- iNaturalist research-grade via GBIF (verify)

## 4. Environmental layers (to check in a later step)

- WorldClim 2.1 bioclim (verify licence)
- Elevation: CDED or MRDEM (verify; Open Government Licence - Canada)
- Land cover (verify source)
- BC Digital Road Atlas (verify licence; Open Government Licence - BC)

## Precedent

Lozier, J. D., Aniello, P., and Hickerson, M. J. (2009). Journal of
Biogeography 36(9): 1623-1627. doi:10.1111/j.1365-2699.2009.02152.x

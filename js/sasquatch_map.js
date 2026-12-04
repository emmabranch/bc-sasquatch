// =============================================================================
// sasquatch_map.js
// Interactive habitat suitability map for "Where would Sasquatch live?"
//
// Data: data/map/grid.json (one entry per 5 arc-minute cell, written by
// R/13_map_data.R) and data/map/meta.json. Cells are drawn on a canvas tile
// layer, which stays fast with about 27,500 cells. Clicking a cell shows its
// values under every model in the readout panel.
//
// Colours follow the project theme (brand kit, bc-sasquatch):
//   suitability ramp: paper to moss (single hue, readable in greyscale)
//   agreement classes: moss (both), lime (bear only), blaze (Sasquatch only)
// =============================================================================

(function () {
  "use strict";

  // ---- Colours and layer definitions ---------------------------------------

  const RAMP   = ["#F3EEE3", "#E3EFC4", "#C6E07F", "#8DBF3A", "#4F8F12", "#2E6B00", "#173D00"];
  const BREAKS = [10, 20, 35, 50, 65, 80];          // upper limits of the first six classes
  const AGREE  = {
    3: { colour: "#2E6B00", label: "Suitable for both" },
    2: { colour: "#FF6A13", label: "Sasquatch only" },
    1: { colour: "#A8E04A", label: "Black bear only" },
    0: { colour: "#F3EEE3", label: "Neither" }
  };

  const LAYERS = {
    main:  { label: "Corrected for observer effort", short: "Corrected" },
    base:  { label: "Uncorrected",                   short: "Uncorrected" },
    bear:  { label: "American black bear",           short: "Black bear" },
    waor:  { label: "Trained without BC reports",    short: "Without BC" },
    agree: { label: "Sasquatch vs bear",             short: "Sasquatch vs bear" }
  };

  const REGION_NAME = { 1: "British Columbia", 2: "Washington", 3: "Oregon" };

  function rampColour(v) {
    for (let i = 0; i < BREAKS.length; i++) if (v < BREAKS[i]) return RAMP[i];
    return RAMP[RAMP.length - 1];
  }

  // ---- State -----------------------------------------------------------------

  let grid = null;        // the data from grid.json
  let meta = null;        // the data from meta.json
  let index = null;       // (row, col) -> position in the grid arrays
  let nCol = 0, nRow = 0;
  let active = "main";    // the layer currently drawn
  let selected = -1;      // the clicked cell, outlined on the map
  let cellLayer = null;
  let marker = null;
  let studyBounds = null;
  let pin = null;        // marker for a searched address

  // ---- Map -------------------------------------------------------------------

  const map = L.map("sasq-map", {
    center: [53.5, -125.5],
    zoom: 5,
    minZoom: 4,
    maxZoom: 10,
    zoomSnap: 0.5,
    scrollWheelZoom: false     // avoids trapping the page scroll; zoom with +/- or pinch
  });
  map.on("focus", () => map.scrollWheelZoom.enable());
  map.on("blur",  () => map.scrollWheelZoom.disable());

  // Basemap from the brand kit (Esri light grey), with place names on top
  const esriAttr = "Tiles &copy; Esri &mdash; Esri, DeLorme, NAVTEQ";
  L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}",
              { attribution: esriAttr, maxZoom: 16 }).addTo(map);
  map.createPane("labels");
  map.getPane("labels").style.zIndex = 450;
  map.getPane("labels").style.pointerEvents = "none";
  L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Reference/MapServer/tile/{z}/{y}/{x}",
              { pane: "labels", maxZoom: 16 }).addTo(map);

  // ---- Canvas layer that draws the cells -----------------------------------

  const CellLayer = L.GridLayer.extend({
    createTile: function (coords) {
      const tile = document.createElement("canvas");
      const size = this.getTileSize();
      tile.width = size.x;
      tile.height = size.y;
      if (!grid) return tile;

      const ctx = tile.getContext("2d");
      const z = coords.z;
      const nw = coords.scaleBy(size);                       // tile's top-left in pixels
      const se = nw.add(size);
      const llNW = this._map.unproject(nw, z);
      const llSE = this._map.unproject(se, z);
      const r = grid.res, half = r / 2;

      // Columns and rows that can touch this tile
      const c0 = Math.max(0, Math.floor((llNW.lng - grid.x0 - half) / r));
      const c1 = Math.min(nCol - 1, Math.ceil((llSE.lng - grid.x0 + half) / r));
      const r0 = Math.max(0, Math.floor((grid.y0 - llNW.lat - half) / r));
      const r1 = Math.min(nRow - 1, Math.ceil((grid.y0 - llSE.lat + half) / r));

      for (let row = r0; row <= r1; row++) {
        const latN = grid.y0 - row * r + half, latS = latN - r;
        const yN = this._map.project([latN, 0], z).y - nw.y;
        const yS = this._map.project([latS, 0], z).y - nw.y;
        for (let col = c0; col <= c1; col++) {
          const i = index[row * nCol + col];
          if (i < 0) continue;
          const lonW = grid.x0 + col * r - half;
          const xW = this._map.project([0, lonW], z).x - nw.x;
          const xE = this._map.project([0, lonW + r], z).x - nw.x;
          ctx.fillStyle = (active === "agree") ? AGREE[grid.agree[i]].colour
                                               : rampColour(grid[active][i]);
          // Half-pixel overlap hides hairline gaps between cells
          ctx.fillRect(Math.floor(xW), Math.floor(yN),
                       Math.ceil(xE - xW) + 1, Math.ceil(yS - yN) + 1);
        }
      }
      return tile;
    }
  });

  // ---- Legend ----------------------------------------------------------------

  const legend = L.control({ position: "bottomleft" });
  legend.onAdd = function () {
    this._div = L.DomUtil.create("div", "info legend");
    return this._div;
  };
  legend.update = function () {
    if (!this._div) return;
    if (active === "agree") {
      this._div.innerHTML = "<strong>SASQUATCH VS BEAR</strong><br>" +
        [3, 2, 1, 0].map(k => `<span class="sq-swatch" style="background:${AGREE[k].colour}"></span>${AGREE[k].label}`).join("<br>") +
        `<br><span class="sq-legend-note">Suitable = above each model's 10th-percentile training presence threshold</span>`;
    } else {
      const edges = [0].concat(BREAKS);
      const rows = RAMP.map((c, i) => {
        const lo = edges[i], hi = (i < BREAKS.length) ? BREAKS[i] : 100;
        return `<span class="sq-swatch" style="background:${c}"></span>${lo} to ${hi}`;
      }).reverse();
      this._div.innerHTML = `<strong>SUITABILITY (0 TO 100)</strong><br>${rows.join("<br>")}`;
    }
  };
  legend.addTo(map);

  // ---- Readout panel -----------------------------------------------------------

  const panel = document.getElementById("sasq-readout");

  function bar(v) {
    return `<span class="sq-bar"><span style="width:${v}%"></span></span>`;
  }

  function fmtTemp(t) {
    return (t < 0 ? "−" : "") + Math.abs(t).toFixed(1) + " °C";
  }

  function showCell(i, latlng) {
    if (i < 0) {
      panel.innerHTML = `<p class="sq-readout-empty">Outside the study area (BC, Washington, and Oregon).</p>`;
      return;
    }
    const rows = ["main", "base", "bear", "waor"].map(k =>
      `<tr${k === active ? ' class="sq-active"' : ""}><td>${LAYERS[k].label}</td>` +
      `<td class="sq-num">${grid[k][i]}</td><td>${bar(grid[k][i])}</td></tr>`).join("");

    const effort = grid.effort[i];
    panel.innerHTML = `
      <p class="sq-place">${latlng.lat.toFixed(2)}° N, ${Math.abs(latlng.lng).toFixed(2)}° W
        <span class="sq-region">${REGION_NAME[grid.region[i]]}</span></p>
      <table class="sq-table"><thead><tr><th>Model</th><th class="sq-num">Score</th><th></th></tr></thead>
        <tbody>${rows}</tbody></table>
      <p class="sq-agree"><span class="sq-swatch" style="background:${AGREE[grid.agree[i]].colour}"></span>
        ${AGREE[grid.agree[i]].label}</p>
      <p class="sq-climate">Warmest quarter averages ${fmtTemp(grid.t_warm[i])}; the coldest month's
        minimum is ${fmtTemp(grid.t_cold[i])}. Precipitation is ${grid.p_year[i].toLocaleString()} mm a year,
        ${grid.p_summ[i].toLocaleString()} mm of it in the warmest quarter. Elevation ${grid.elev[i].toLocaleString()} m.</p>
      <p class="sq-effort">${effort === 0 ? "No" : effort.toLocaleString()} wildlife observation${effort === 1 ? "" : "s"}
        recorded in this cell (GBIF mammal records).</p>`;
  }

  function selectAt(latlng) {
    if (!grid) return;
    const e = { latlng: latlng };
    const col = Math.round((e.latlng.lng - grid.x0) / grid.res);
    const row = Math.round((grid.y0 - e.latlng.lat) / grid.res);
    const ok = col >= 0 && col < nCol && row >= 0 && row < nRow;
    selected = ok ? index[row * nCol + col] : -1;
    showCell(selected, e.latlng);

    // Outline the clicked cell
    if (marker) map.removeLayer(marker);
    if (selected >= 0) {
      const lon = grid.x0 + col * grid.res, lat = grid.y0 - row * grid.res, h = grid.res / 2;
      marker = L.rectangle([[lat - h, lon - h], [lat + h, lon + h]],
                           { color: "#111111", weight: 3, fill: false, interactive: false }).addTo(map);
    }
  }
  map.on("click", e => selectAt(e.latlng));

  // ---- Layer buttons ------------------------------------------------------------

  const buttons = document.querySelectorAll("#sasq-layers button");
  buttons.forEach(btn => btn.addEventListener("click", () => {
    active = btn.dataset.layer;
    buttons.forEach(b => b.setAttribute("aria-pressed", b === btn ? "true" : "false"));
    document.getElementById("sasq-layer-note").textContent = btn.dataset.note;
    if (cellLayer) cellLayer.redraw();
    legend.update();
    if (selected >= 0 && marker) showCell(selected, marker.getBounds().getCenter());
  }));

  // Opacity slider for the cell layer
  const opacity = document.getElementById("sasq-opacity");
  opacity.addEventListener("input", () => cellLayer && cellLayer.setOpacity(opacity.value / 100));

  // ---- Address or postal code search -----------------------------------------
  // Uses OpenStreetMap's Nominatim service under its usage policy
  // (https://operations.osmfoundation.org/policies/nominatim/): one search per
  // button press, no autocomplete, at most one request per second, and
  // answers cached so repeat searches do not reach the server again.

  const searchForm  = document.getElementById("sasq-search");
  const searchInput = document.getElementById("sasq-search-input");
  const searchMsg   = document.getElementById("sasq-search-msg");
  const cache = new Map();
  let lastRequest = 0;

  async function geocode(q) {
    const key = q.trim().toLowerCase();
    if (cache.has(key)) return cache.get(key);
    const wait = 1100 - (Date.now() - lastRequest);       // keep under 1 request per second
    if (wait > 0) await new Promise(r => setTimeout(r, wait));
    lastRequest = Date.now();
    const url = "https://nominatim.openstreetmap.org/search?format=jsonv2&limit=1" +
      "&countrycodes=ca,us&viewbox=-139.2,60.1,-116.3,41.9&bounded=1&q=" + encodeURIComponent(q);
    const res = await fetch(url, { headers: { "Accept-Language": "en" } });
    if (!res.ok) throw new Error("Search service returned " + res.status);
    const out = await res.json();
    cache.set(key, out);
    return out;
  }

  searchForm.addEventListener("submit", async (ev) => {
    ev.preventDefault();
    const q = searchInput.value;
    if (!q.trim()) { searchMsg.textContent = "Enter a place, address, or postal code."; return; }
    const btn = searchForm.querySelector("button");
    btn.disabled = true;
    searchMsg.textContent = "Searching…";
    try {
      const out = await geocode(q);
      if (!out.length) {
        searchMsg.textContent = "No match in BC, Washington, or Oregon. Try a town name or a fuller address.";
        return;
      }
      const ll = L.latLng(+out[0].lat, +out[0].lon);
      searchMsg.textContent = "Showing: " + out[0].display_name;
      if (pin) map.removeLayer(pin);
      pin = L.circleMarker(ll, { radius: 7, color: "#111111", weight: 3,
                                 fillColor: "#FF6A13", fillOpacity: 1 }).addTo(map);
      map.setView(ll, Math.max(map.getZoom(), 7));   // close enough to see the surroundings
      selectAt(ll);
    } catch (err) {
      searchMsg.textContent = "The search service is not responding. Try again in a moment.";
      console.error(err);
    } finally {
      btn.disabled = false;
    }
  });

  // ---- Load the data ------------------------------------------------------------

  Promise.all([
    fetch("data/map/grid.json").then(r => r.json()),
    fetch("data/map/meta.json").then(r => r.json())
  ]).then(([g, m]) => {
    grid = g;
    meta = m;
    nCol = Math.max(...grid.col) + 1;
    nRow = Math.max(...grid.row) + 1;
    index = new Int32Array(nCol * nRow).fill(-1);
    for (let i = 0; i < grid.col.length; i++) index[grid.row[i] * nCol + grid.col[i]] = i;

    cellLayer = new CellLayer({ opacity: opacity.value / 100, updateWhenZooming: false });
    cellLayer.addTo(map);

    // Open with the whole study area in view
    const h = grid.res / 2;
    studyBounds = L.latLngBounds(
      [grid.y0 - (nRow - 1) * grid.res - h, grid.x0 - h],
      [grid.y0 + h, grid.x0 + (nCol - 1) * grid.res + h]);
    map.fitBounds(studyBounds, { padding: [8, 8] });
    legend.update();
    document.getElementById("sasq-loading").remove();
  }).catch(err => {
    document.getElementById("sasq-loading").textContent =
      "The map data could not be loaded. Try reloading the page.";
    console.error(err);
  });
})();

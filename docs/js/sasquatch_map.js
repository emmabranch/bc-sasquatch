// =============================================================================
// sasquatch_map.js
// Interactive habitat suitability map for "Where would Sasquatch live?"
//
// Data (written by R/13_map_data.R, no report coordinates):
//   data/map/grid.json     one entry per 5 arc-minute cell, columnar arrays
//   data/map/reports.json  report counts on a coarse grid (about 55 km)
//   data/map/meta.json     thresholds, model settings, and sources
//
// Features: layer buttons, legend, click readout, opacity, place search
// (OpenStreetMap Nominatim, within its usage policy), report-count overlay,
// a swipe comparison of the uncorrected and corrected models, and a short
// guided tour.
//
// Cells are drawn on canvas tile layers, which stays fast with about 27,500
// cells. Colours follow the project theme (brand kit, bc-sasquatch).
// =============================================================================

(function () {
  "use strict";

  // ---- Colours and layer definitions ---------------------------------------

  // Suitability: paper to moss, a single hue that reads in greyscale
  const RAMP   = ["#F3EEE3", "#E3EFC4", "#C6E07F", "#8DBF3A", "#4F8F12", "#2E6B00", "#173D00"];
  const BREAKS = [10, 20, 35, 50, 65, 80];

  // Wildlife recording effort: the kit's sequential scale (paper, light, main, ink)
  const EFFORT_COLS   = ["#F3EEE3", "#E3EFC4", "#A8E04A", "#4F8F12", "#2E6B00", "#111111"];
  const EFFORT_BREAKS = [1, 2, 10, 50, 200];          // 0 | 1 | 2-9 | 10-49 | 50-199 | 200+
  const EFFORT_LABELS = ["None", "1", "2 to 9", "10 to 49", "50 to 199", "200 or more"];

  const AGREE = {
    3: { colour: "#2E6B00", label: "Suitable for both" },
    2: { colour: "#FF6A13", label: "Sasquatch only" },
    1: { colour: "#A8E04A", label: "Black bear only" },
    0: { colour: "#F3EEE3", label: "Neither" }
  };

  const LAYERS = {
    main:   "Corrected for observer effort",
    base:   "Uncorrected",
    bear:   "American black bear",
    waor:   "Trained without BC reports",
    agree:  "Sasquatch vs bear",
    effort: "Wildlife recording effort"
  };

  const REGION_NAME = { 1: "British Columbia", 2: "Washington", 3: "Oregon" };

  function binColour(v, breaks, cols) {
    for (let i = 0; i < breaks.length; i++) if (v < breaks[i]) return cols[i];
    return cols[cols.length - 1];
  }

  function cellColour(key, i) {
    if (key === "agree")  return AGREE[grid.agree[i]].colour;
    if (key === "effort") return binColour(grid.effort[i], EFFORT_BREAKS, EFFORT_COLS);
    return binColour(grid[key][i], BREAKS, RAMP);
  }

  // ---- State -----------------------------------------------------------------

  let grid = null, meta = null, reportsData = null;
  let index = null, nCol = 0, nRow = 0;   // (row, col) -> position in grid arrays
  let active = "main";                    // layer drawn in normal mode
  let selected = -1;                      // clicked cell
  let marker = null, pin = null;          // clicked-cell outline, searched place
  let cellLayer = null;                   // normal mode layer
  let cmpLeft = null, cmpRight = null;    // swipe comparison layers
  let comparing = false;
  let reportsLayer = null;
  let studyBounds = null;

  // ---- Map -------------------------------------------------------------------

  const map = L.map("sasq-map", {
    center: [52, -124], zoom: 5, minZoom: 4, maxZoom: 10, zoomSnap: 0.5,
    scrollWheelZoom: false     // avoids trapping page scroll; zoom with +/- or pinch
  });
  map.on("focus", () => map.scrollWheelZoom.enable());
  map.on("blur",  () => map.scrollWheelZoom.disable());

  // Basemap from the brand kit (Esri light grey), with place names on top
  L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Base/MapServer/tile/{z}/{y}/{x}",
              { attribution: "Tiles &copy; Esri &mdash; Esri, DeLorme, NAVTEQ", maxZoom: 16 }).addTo(map);
  map.createPane("labels");
  map.getPane("labels").style.zIndex = 450;
  map.getPane("labels").style.pointerEvents = "none";
  L.tileLayer("https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/World_Light_Gray_Reference/MapServer/tile/{z}/{y}/{x}",
              { pane: "labels", maxZoom: 16 }).addTo(map);

  // Panes for the swipe comparison (each clipped to one side of the divider)
  map.createPane("cmpLeft");
  map.createPane("cmpRight");
  map.getPane("cmpLeft").style.zIndex = 300;
  map.getPane("cmpRight").style.zIndex = 300;

  // ---- Canvas layer that draws the cells -------------------------------------
  // Option `key` fixes the layer drawn (used by the comparison); without it
  // the layer follows the current button selection.

  const CellLayer = L.GridLayer.extend({
    createTile: function (coords) {
      const tile = document.createElement("canvas");
      const size = this.getTileSize();
      tile.width = size.x;
      tile.height = size.y;
      if (!grid) return tile;

      const key = this.options.key || active;
      const ctx = tile.getContext("2d");
      const z = coords.z;
      const nw = coords.scaleBy(size);
      const llNW = this._map.unproject(nw, z);
      const llSE = this._map.unproject(nw.add(size), z);
      const r = grid.res, half = r / 2;

      // Columns and rows that can touch this tile
      const c0 = Math.max(0, Math.floor((llNW.lng - grid.x0 - half) / r));
      const c1 = Math.min(nCol - 1, Math.ceil((llSE.lng - grid.x0 + half) / r));
      const r0 = Math.max(0, Math.floor((grid.y0 - llNW.lat - half) / r));
      const r1 = Math.min(nRow - 1, Math.ceil((grid.y0 - llSE.lat + half) / r));

      for (let row = r0; row <= r1; row++) {
        const latN = grid.y0 - row * r + half;
        const yN = this._map.project([latN, 0], z).y - nw.y;
        const yS = this._map.project([latN - r, 0], z).y - nw.y;
        for (let col = c0; col <= c1; col++) {
          const i = index[row * nCol + col];
          if (i < 0) continue;
          const lonW = grid.x0 + col * r - half;
          const xW = this._map.project([0, lonW], z).x - nw.x;
          const xE = this._map.project([0, lonW + r], z).x - nw.x;
          ctx.fillStyle = cellColour(key, i);
          // One-pixel overlap hides hairline gaps between cells
          ctx.fillRect(Math.floor(xW), Math.floor(yN), Math.ceil(xE - xW) + 1, Math.ceil(yS - yN) + 1);
        }
      }
      return tile;
    }
  });

  // ---- Legend ----------------------------------------------------------------

  const legend = L.control({ position: "bottomleft" });
  legend.onAdd = function () { this._div = L.DomUtil.create("div", "info legend"); return this._div; };
  legend.update = function () {
    if (!this._div) return;
    const sw = c => `<span class="sq-swatch" style="background:${c}"></span>`;
    let html;
    if (comparing) {
      html = "<strong>SWIPE COMPARISON</strong><br>Left: uncorrected<br>Right: corrected<br>" +
             suitabilityRows(sw).join("<br>");
    } else if (active === "agree") {
      html = "<strong>SASQUATCH VS BEAR</strong><br>" +
        [3, 2, 1, 0].map(k => sw(AGREE[k].colour) + AGREE[k].label).join("<br>") +
        `<span class="sq-legend-note">Suitable = above each model's 10th-percentile training presence threshold</span>`;
    } else if (active === "effort") {
      html = "<strong>MAMMAL RECORDS PER CELL</strong><br>" +
        EFFORT_COLS.map((c, i) => sw(c) + EFFORT_LABELS[i]).reverse().join("<br>") +
        `<span class="sq-legend-note">GBIF human observations of wild mammals, 1970 onward</span>`;
    } else {
      html = "<strong>SUITABILITY (0 TO 100)</strong><br>" + suitabilityRows(sw).join("<br>");
    }
    if (reportsLayer && map.hasLayer(reportsLayer)) {
      html += `<br><span class="sq-swatch sq-swatch-report"></span>Reports per grid square`;
    }
    this._div.innerHTML = html;
  };
  function suitabilityRows(sw) {
    const edges = [0].concat(BREAKS);
    return RAMP.map((c, i) => sw(c) + `${edges[i]} to ${i < BREAKS.length ? BREAKS[i] : 100}`).reverse();
  }
  legend.addTo(map);

  // ---- Readout panel -----------------------------------------------------------

  const panel = document.getElementById("sasq-readout");
  const bar = v => `<span class="sq-bar"><span style="width:${v}%"></span></span>`;
  const fmtTemp = t => (t < 0 ? "−" : "") + Math.abs(t).toFixed(1) + " °C";

  function showCell(i, latlng) {
    if (i < 0) {
      panel.innerHTML = `<p class="sq-readout-empty">Outside the study area (BC, Washington, and Oregon).</p>`;
      return;
    }
    const rows = ["main", "base", "bear", "waor"].map(k =>
      `<tr${k === active && !comparing ? ' class="sq-active"' : ""}><td>${LAYERS[k]}</td>` +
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
    const col = Math.round((latlng.lng - grid.x0) / grid.res);
    const row = Math.round((grid.y0 - latlng.lat) / grid.res);
    const ok = col >= 0 && col < nCol && row >= 0 && row < nRow;
    selected = ok ? index[row * nCol + col] : -1;
    showCell(selected, latlng);
    if (marker) map.removeLayer(marker);
    marker = null;
    if (selected >= 0) {
      const lon = grid.x0 + col * grid.res, lat = grid.y0 - row * grid.res, h = grid.res / 2;
      marker = L.rectangle([[lat - h, lon - h], [lat + h, lon + h]],
                           { color: "#111111", weight: 3, fill: false, interactive: false }).addTo(map);
    }
  }
  map.on("click", e => { stopTour(); selectAt(e.latlng); });

  // ---- Layer buttons and opacity ----------------------------------------------

  const buttons = document.querySelectorAll("#sasq-layers button");
  const note = document.getElementById("sasq-layer-note");
  const opacity = document.getElementById("sasq-opacity");

  function setLayer(key) {
    if (comparing) setCompare(false, true);
    active = key;
    buttons.forEach(b => b.setAttribute("aria-pressed", b.dataset.layer === key ? "true" : "false"));
    const btn = [...buttons].find(b => b.dataset.layer === key);
    note.textContent = btn ? btn.dataset.note : "";
    if (cellLayer) cellLayer.redraw();
    legend.update();
    if (selected >= 0 && marker) showCell(selected, marker.getBounds().getCenter());
  }
  buttons.forEach(btn => btn.addEventListener("click", () => {
    stopTour();
    if (btn.dataset.layer === "compare") setCompare(true); else setLayer(btn.dataset.layer);
  }));

  opacity.addEventListener("input", () => {
    const o = opacity.value / 100;
    [cellLayer, cmpLeft, cmpRight].forEach(l => l && l.setOpacity(o));
  });

  // ---- Report counts overlay ------------------------------------------------------
  // Squares of 0.5 by 0.75 degrees, shaded by count, with the count written in.

  const reportsToggle = document.getElementById("sasq-reports");

  function buildReports() {
    const g = L.layerGroup();
    const maxN = Math.max(...reportsData.n);
    for (let k = 0; k < reportsData.n.length; k++) {
      const s = reportsData.lat0[k], w = reportsData.lon0[k];
      const b = [[s, w], [s + reportsData.d_lat, w + reportsData.d_lon]];
      L.rectangle(b, {
        color: "#111111", weight: 1, fillColor: "#FF6A13",
        fillOpacity: 0.08 + 0.47 * Math.sqrt(reportsData.n[k] / maxN), interactive: false
      }).addTo(g);
      L.marker([s + reportsData.d_lat / 2, w + reportsData.d_lon / 2], {
        interactive: false,
        icon: L.divIcon({ className: "sq-count", html: String(reportsData.n[k]), iconSize: [28, 16] })
      }).addTo(g);
    }
    return g;
  }

  function setReports(on) {
    reportsToggle.checked = on;
    if (!reportsLayer) return;
    if (on) reportsLayer.addTo(map); else map.removeLayer(reportsLayer);
    legend.update();
  }
  reportsToggle.addEventListener("change", () => setReports(reportsToggle.checked));

  // ---- Swipe comparison (uncorrected left, corrected right) ----------------------
  // A round handle on the divider is dragged across the map (mouse, touch, or
  // arrow keys). Each side's layer sits in its own pane, clipped at the divider.

  const frame   = document.querySelector(".sq-map-frame");
  const divider = document.getElementById("sasq-divider");
  const handle  = document.getElementById("sasq-handle");
  let ratio = 0.5;                       // divider position, 0 (left) to 1 (right)

  function clipPanes() {
    if (!comparing) return;
    const size = map.getSize();
    const nw = map.containerPointToLayerPoint([0, 0]);
    const se = map.containerPointToLayerPoint(size);
    const x = nw.x + size.x * ratio;
    map.getPane("cmpLeft").style.clip  = `rect(${nw.y}px, ${x}px, ${se.y}px, ${nw.x}px)`;
    map.getPane("cmpRight").style.clip = `rect(${nw.y}px, ${se.x}px, ${se.y}px, ${x}px)`;
    divider.style.left = (ratio * 100) + "%";
    handle.setAttribute("aria-valuenow", Math.round(ratio * 100));
  }

  function setCompare(on, quiet) {
    comparing = on;
    frame.classList.toggle("sq-comparing", on);
    const o = opacity.value / 100;
    if (on) {
      buttons.forEach(b => b.setAttribute("aria-pressed", b.dataset.layer === "compare" ? "true" : "false"));
      note.textContent = [...buttons].find(b => b.dataset.layer === "compare").dataset.note;
      if (cellLayer) map.removeLayer(cellLayer);
      cmpLeft  = new CellLayer({ key: "base", pane: "cmpLeft",  opacity: o }).addTo(map);
      cmpRight = new CellLayer({ key: "main", pane: "cmpRight", opacity: o }).addTo(map);
      clipPanes();
    } else {
      [cmpLeft, cmpRight].forEach(l => l && map.removeLayer(l));
      cmpLeft = cmpRight = null;
      map.getPane("cmpLeft").style.clip = map.getPane("cmpRight").style.clip = "";
      if (cellLayer && !map.hasLayer(cellLayer)) cellLayer.addTo(map);
      if (!quiet) {   // (setLayer updates the buttons itself)
        buttons.forEach(b => b.setAttribute("aria-pressed", b.dataset.layer === active ? "true" : "false"));
        const btn = [...buttons].find(b => b.dataset.layer === active);
        note.textContent = btn ? btn.dataset.note : "";
      }
    }
    legend.update();
  }

  // Dragging the handle: stop the map from panning while it moves
  L.DomEvent.disableClickPropagation(divider);
  let dragging = false;
  function moveTo(clientX) {
    const r = map.getContainer().getBoundingClientRect();
    ratio = Math.min(0.98, Math.max(0.02, (clientX - r.left) / r.width));
    clipPanes();
  }
  handle.addEventListener("pointerdown", e => {
    dragging = true;
    handle.setPointerCapture(e.pointerId);
    map.dragging.disable();
    e.preventDefault();
  });
  handle.addEventListener("pointermove", e => { if (dragging) moveTo(e.clientX); });
  const endDrag = () => { dragging = false; map.dragging.enable(); };
  handle.addEventListener("pointerup", endDrag);
  handle.addEventListener("pointercancel", endDrag);
  handle.addEventListener("keydown", e => {
    const step = e.shiftKey ? 0.1 : 0.02;
    if (e.key === "ArrowLeft")  { ratio = Math.max(0.02, ratio - step); clipPanes(); e.preventDefault(); }
    if (e.key === "ArrowRight") { ratio = Math.min(0.98, ratio + step); clipPanes(); e.preventDefault(); }
  });
  map.on("move zoom resize", clipPanes);

  // ---- Guided tour -------------------------------------------------------------------
  // Numbers come from notes/decisions.md (steps 8 to 10) and data/map/.

  const TOUR = [
    { title: "1. The Lower Mainland and Fraser Valley",
      centre: [49.25, -122.6], zoom: 7.5, layer: "main", reports: false,
      // Checked against grid.json: between 49 and 49.5 N, 123.3 and 121.5 W (127 BC cells),
      // the median cell is above BC's 95th percentile in both Sasquatch models, and the
      // correction lowers the score in 65% of cells (mean change -6.6 points). 9 of BC's 20
      // most-recorded cells (GBIF mammals) fall in this box; the top cells are around Victoria.
      text: "Among BC's highest scores in both Sasquatch models: the typical cell here is in BC's top 5%. " +
            "It is also one of BC's most recorded areas for wildlife, along with greater Victoria. The correction lowers the score in about " +
            "two-thirds of cells here, by 6.6 points on average. Try the swipe comparison to see where." },
    { title: "2. The border",
      centre: [49.0, -121.0], zoom: 6.5, layer: "main", reports: true,
      text: "Habitat scores change gradually across the 49th parallel; report counts do not. " +
            "Per cell with wildlife records, Sasquatch reports are about 14 times more common in Washington than in BC. " +
            "The target-group correction cannot remove a difference in who reports to BFRO." },
    { title: "3. The north coast",
      centre: [54.3, -129.0], zoom: 6, layer: "waor", reports: false,
      text: "A model trained only on Washington and Oregon reports rates much of the BC coast as suitable. " +
            "Tested on the 56 BC reports it never saw, it scored an AUC of 0.60 (0.5 is chance), " +
            "and 30% of them fell below its 10th-percentile threshold. BC reports are concentrated in the south." },
    { title: "4. Sasquatch or bear?",
      centre: [52.5, -123.5], zoom: 5, layer: "agree", reports: false,
      text: "In BC, 2,455 of the 2,475 cells rated suitable for Sasquatch are also suitable for black bears, " +
            "and the bear model rates most of the rest of BC suitable too. Sasquatch reports sit inside part of the bear's niche." }
  ];
  let tourStop = -1;
  const tourBtn = document.getElementById("sasq-tour");

  function showStop(k) {
    tourStop = k;
    const s = TOUR[k];
    setLayer(s.layer);
    setReports(s.reports);
    if (marker) { map.removeLayer(marker); marker = null; }
    selected = -1;
    map.flyTo(s.centre, s.zoom, { duration: 1.2 });
    panel.innerHTML = `
      <p class="sq-tour-step">Tour stop ${k + 1} of ${TOUR.length}</p>
      <h3 class="sq-tour-title">${s.title.replace(/^\d+\.\s*/, "")}</h3>
      <p>${s.text}</p>
      <div class="sq-tour-nav">
        <button type="button" data-go="${k - 1}" ${k === 0 ? "disabled" : ""}>Back</button>
        <button type="button" data-go="${k + 1 < TOUR.length ? k + 1 : "end"}">${k + 1 < TOUR.length ? "Next" : "Finish"}</button>
      </div>`;
    panel.querySelectorAll("[data-go]").forEach(b => b.addEventListener("click", () => {
      if (b.dataset.go === "end") endTour(); else showStop(+b.dataset.go);
    }));
  }
  function stopTour() { tourStop = -1; }
  function endTour() {
    stopTour();
    setReports(false);
    setLayer("main");
    if (studyBounds) map.flyToBounds(studyBounds, { padding: [8, 8], duration: 1 });
    panel.innerHTML = `<p class="sq-readout-empty">Click anywhere on the map, or search for a place, to see that cell's scores.</p>`;
  }
  tourBtn.addEventListener("click", () => showStop(0));   // setLayer() ends any comparison

  // ---- Place search (OpenStreetMap Nominatim) ---------------------------------------
  // Within the usage policy (https://operations.osmfoundation.org/policies/nominatim/):
  // one search per button press, no autocomplete, at most one request per second,
  // and answers cached so repeat searches do not reach the server again.

  const searchForm  = document.getElementById("sasq-search");
  const searchInput = document.getElementById("sasq-search-input");
  const searchMsg   = document.getElementById("sasq-search-msg");
  const cache = new Map();
  let lastRequest = 0;

  async function geocode(q) {
    const key = q.trim().toLowerCase();
    if (cache.has(key)) return cache.get(key);
    const wait = 1100 - (Date.now() - lastRequest);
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
      stopTour();
      map.setView(ll, Math.max(map.getZoom(), 7));   // close enough to see the surroundings
      selectAt(ll);
    } catch (err) {
      searchMsg.textContent = "The search service is not responding. Try again in a moment.";
      console.error(err);
    } finally {
      btn.disabled = false;
    }
  });

  // ---- Load the data -------------------------------------------------------------------

  Promise.all([
    fetch("data/map/grid.json").then(r => r.json()),
    fetch("data/map/meta.json").then(r => r.json()),
    fetch("data/map/reports.json").then(r => r.json())
  ]).then(([g, m, rp]) => {
    grid = g; meta = m; reportsData = rp;
    nCol = Math.max(...grid.col) + 1;
    nRow = Math.max(...grid.row) + 1;
    index = new Int32Array(nCol * nRow).fill(-1);
    for (let i = 0; i < grid.col.length; i++) index[grid.row[i] * nCol + grid.col[i]] = i;

    cellLayer = new CellLayer({ opacity: opacity.value / 100, updateWhenZooming: false }).addTo(map);
    reportsLayer = buildReports();
    legend.update();

    // Open with the whole study area in view
    const h = grid.res / 2;
    studyBounds = L.latLngBounds([grid.y0 - (nRow - 1) * grid.res - h, grid.x0 - h],
                                 [grid.y0 + h, grid.x0 + (nCol - 1) * grid.res + h]);
    map.fitBounds(studyBounds, { padding: [8, 8] });
    document.getElementById("sasq-loading").remove();
  }).catch(err => {
    document.getElementById("sasq-loading").textContent = "The map data could not be loaded. Try reloading the page.";
    console.error(err);
  });
})();

#!/usr/bin/env node
/**
 * Adds the pushback toggles to the corpus's own report pages, after `generate-audit-report.mjs` has
 * written them: `<lane>/conformance-audit.html` and `<lane>/test-inspector.html`.
 *
 * Those pages are upstream's and regenerated every run, so this edits nothing in them but appends a
 * block before `</body>`: the toggle bar, the lane's classification from `pushback/scores.json`
 * (which `render-site-index.mjs --pushback` writes), and a script that, when a toggle is on,
 *
 * - rescores the headline and the tab badges whose printed rate it can reproduce from the results
 *   (a badge it cannot reproduce is left alone rather than guessed at);
 * - marks every failing gold an entry explains with a link to that entry, and dims and strikes
 *   through the ones set aside, in the test cards and the "failing" link lists;
 * - in the inspector, adds a chip naming the entries for the selected test.
 *
 * With every toggle off the pages read as upstream wrote them, apart from the bar and the marks.
 *
 * Usage: node annotate-audit-pages.mjs --site <dir> [--pushback <json>] <lane> [<lane> …]
 */
import fs from "node:fs";
import path from "node:path";
import { TOGGLE_CSS, TOGGLE_SCRIPT, loadPushback, scriptJson, toggleBar } from "./pushback.mjs";

const MARKER = "<!-- rc-players pushback annotations -->";
const EARLY_SCRIPT =
  '<script>window.rcExemptFromUrl = new URLSearchParams(location.search).get("exempt");</script>';

function usage(message) {
  if (message) console.error(`error: ${message}`);
  console.error(
    "usage: node annotate-audit-pages.mjs --site <dir> --pushback <json> <lane> [<lane> …]",
  );
  process.exit(2);
}

/** The audit page groups `lean_oracles` under its Layout tab. */
export const BADGE_CATEGORIES = { layout: ["layout", "lean_oracles"] };

export function annotation(pushback, lane, page) {
  const entries = Object.fromEntries(
    pushback.entries.map((e) => [e.id, { kind: e.kind, title: e.title.replace(/`/g, "") }]),
  );
  const data = {
    player: lane.player,
    page,
    scores: lane.scores,
    golds: Object.fromEntries(
      Object.entries(lane.golds).map(([name, g]) => [name, { modes: g.modes, reasons: g.reasons }]),
    ),
    entries,
    badgeCategories: BADGE_CATEGORIES,
  };
  return `${MARKER}
<style>
${TOGGLE_CSS}
/* The corpus's pages are dark and define none of the index's colours. */
.rc-exempt-bar { position: sticky; top: 0; z-index: 1000; margin: 0; border-width: 0 0 1px;
  background: #131b2e; color: #f1f5f9; border-color: #334155; }
.rc-exempt-bar input { accent-color: #38bdf8; }
.rc-exempt-bar a { color: #38bdf8; }
.rc-pb-mark { display: inline-block; margin-left: 8px; padding: 1px 7px; border-radius: 9px;
  font: 600 11px/1.6 ui-monospace, Menlo, monospace; text-decoration: none; vertical-align: middle;
  background: rgba(56, 189, 248, .16); color: #7dd3fc; }
.rc-pb-mark.accepted { background: rgba(74, 222, 128, .14); color: #86efac; }
.rc-excused { opacity: .5; }
.rc-excused .test-name, a.failing-link.rc-excused { text-decoration: line-through; }
</style>
<script>${TOGGLE_SCRIPT}</script>
<script>
(function () {
  var D = ${scriptJson(data)};
  var bar = document.createElement("div");
  bar.innerHTML = ${scriptJson(toggleBar(pushback, "../pushback/"))};
  document.body.insertBefore(bar.firstChild, document.body.firstChild);
  document.querySelectorAll("a[href='../'], a[href='../index.html']").forEach(function (a) {
    a.setAttribute("data-rc-keep-exempt", "");
  });

  function mark(name) {
    var g = D.golds[name];
    if (!g || !g.reasons.length) return null;
    var span = document.createElement("span");
    g.reasons.forEach(function (id, i) {
      var e = D.entries[id];
      var a = document.createElement("a");
      a.className = "rc-pb-mark " + e.kind;
      a.href = "../pushback/#" + id;
      a.setAttribute("data-rc-keep-exempt", "");
      a.title = e.title;
      a.textContent = e.kind === "accepted" ? "accepted" : e.kind === "pushback" ? "pushback " + id.replace(/^pb-/, "§") : e.kind;
      a.addEventListener("click", function (event) { event.stopPropagation(); });
      span.appendChild(a);
    });
    return span;
  }
  function byCats(cats, mode) {
    var s = D.scores[mode], p = 0, t = 0;
    cats.forEach(function (c) { var x = s.byCategory[c]; if (x) { p += x.passed; t += x.total; } });
    return [p, t];
  }
  function rate(p, t) { return t ? (p / t * 100).toFixed(1) : "0.0"; }
  function tier(r) { r = Number(r); return r >= 100 ? "perfect" : r >= 90 ? "high" : r >= 60 ? "mid" : "low"; }
  function setBadge(el, value) {
    el.textContent = value + "%";
    el.className = el.className.replace(/\\brate-(perfect|high|mid|low)\\b/, "rate-" + tier(value));
  }

  if (D.page === "audit") {
    var cards = {};
    document.querySelectorAll(".test-detail-card[id^='test-']").forEach(function (card) {
      var name = card.id.slice(5);
      (cards[name] = cards[name] || []).push(card);
      var m = mark(name), title = card.querySelector(".test-name");
      if (m && title) title.appendChild(m);
    });
    var links = [];
    document.querySelectorAll("a.failing-link").forEach(function (a) {
      var match = /\\('([^']+)'(?:, *'([^']+)')?/.exec(a.getAttribute("onclick") || "");
      var name = match && (match[2] || match[1]);
      if (name && D.golds[name]) links.push([a, name]);
    });
    // Remember what upstream printed, and only rescore what we can reproduce.
    var kpiVal = document.querySelector(".recap-kpi-val"), kpiSub = document.querySelector(".recap-kpi-sub");
    var raw = D.scores.raw;
    var kpiOk = kpiVal && kpiVal.textContent.trim() === rate(raw.allPassed, raw.allTotal) + "%";
    var kpiSubText = kpiSub && kpiSub.textContent;
    // The recap tiles: a rate and "N of M …" under it, one per subsystem tab.
    var tiles = [];
    document.querySelectorAll(".clickable-card[onclick*='switchMainTab']").forEach(function (card) {
      var m = /tab-([a-z_]+)/.exec(card.getAttribute("onclick")), val = card.querySelector(".card-value"),
        sub = card.querySelector(".card-sub");
      if (!m || !val || !sub) return;
      var cats = D.badgeCategories[m[1]] || [m[1]], r = byCats(cats, "raw");
      if (r[1] && val.textContent.trim() === rate(r[0], r[1]) + "%" && sub.textContent.indexOf(r[0] + " of " + r[1]) === 0) {
        tiles.push({ cats: cats, val: val, sub: sub, text: sub.textContent });
      }
    });
    var badges = [];
    document.querySelectorAll(".tab-badge[id^='badge-']").forEach(function (el) {
      var id = el.id.slice(6), cats = id === "overview" ? null : (D.badgeCategories[id] || [id]);
      function count(mode) {
        var s = D.scores[mode];
        if (!cats) return [s.allPassed, s.allTotal];
        var p = 0, t = 0;
        cats.forEach(function (c) { var x = s.byCategory[c]; if (x) { p += x.passed; t += x.total; } });
        return [p, t];
      }
      var r = count("raw");
      if (r[1] && el.textContent.trim() === rate(r[0], r[1]) + "%") badges.push([el, count]);
    });
    rcExempt.onChange(function (mode) {
      var s = D.scores[mode];
      if (kpiOk) {
        kpiVal.textContent = rate(s.allPassed, s.allTotal) + "%";
        if (kpiSub) kpiSub.textContent = mode === "raw" ? kpiSubText :
          s.allPassed + " of " + s.allTotal + " tests passed or set aside (" + s.excused + " set aside)";
      }
      badges.forEach(function (b) { var c = b[1](mode); setBadge(b[0], rate(c[0], c[1])); });
      tiles.forEach(function (tile) {
        var c = byCats(tile.cats, mode);
        setBadge(tile.val, rate(c[0], c[1]));
        tile.sub.textContent = mode === "raw" ? tile.text : c[0] + " of " + c[1] + " passed or set aside ↗";
      });
      function excused(name) { var g = D.golds[name]; return mode !== "raw" && g && g.modes[mode]; }
      Object.keys(cards).forEach(function (name) {
        cards[name].forEach(function (card) { card.classList.toggle("rc-excused", !!excused(name)); });
      });
      links.forEach(function (l) { l[0].classList.toggle("rc-excused", !!excused(l[1])); });
    });
  } else {
    var select = document.getElementById("test-select"), chips = document.getElementById("meta-chips");
    if (!select || !chips) return;
    var selectedMode = rcExempt.mode();
    function decorate() {
      if (chips.querySelector(".rc-pb-chip")) return;
      var name = select.value, m = mark(name);
      if (!m) return;
      var holder = document.createElement("span");
      holder.className = "param-chip rc-pb-chip";
      var g = D.golds[name];
      holder.appendChild(document.createTextNode(
        selectedMode !== "raw" && g.modes[selectedMode] ? "set aside" : "explained in part"));
      holder.appendChild(m);
      chips.appendChild(holder);
    }
    new MutationObserver(decorate).observe(chips, { childList: true });
    decorate();
    rcExempt.onChange(function (mode) {
      selectedMode = mode;
      var old = chips.querySelector(".rc-pb-chip");
      if (old) old.remove(); else decorate();
    });
  }
})();
</script>
`;
}

function main() {
  const options = { lanes: [] };
  for (let i = 2; i < process.argv.length; i++) {
    const arg = process.argv[i];
    if (arg === "--site") options.site = process.argv[++i];
    else if (arg === "--pushback") options.pushback = process.argv[++i];
    else if (arg.startsWith("--")) usage(`unknown flag ${arg}`);
    else options.lanes.push(arg);
  }
  if (!options.site || !options.pushback) usage("--site and --pushback are required");
  const pushback = loadPushback(options.pushback);
  const scores = JSON.parse(
    fs.readFileSync(path.join(options.site, "pushback", "scores.json"), "utf8"),
  );
  for (const player of options.lanes) {
    const lane = scores.find((s) => s.player === player);
    if (!lane) usage(`pushback/scores.json has no lane ${player}`);
    for (const [file, page] of [
      ["conformance-audit.html", "audit"],
      ["test-inspector.html", "inspector"],
    ]) {
      const target = path.join(options.site, player, file);
      if (!fs.existsSync(target)) {
        console.warn(`skip ${target}: not generated`);
        continue;
      }
      let html = fs.readFileSync(target, "utf8");
      if (html.includes(MARKER)) {
        console.warn(`skip ${target}: already annotated`);
        continue;
      }
      const at = html.lastIndexOf("</body>");
      const block = annotation(pushback, lane, page);
      html = at < 0 ? html + block : html.slice(0, at) + block + html.slice(at);
      // Before the page's own scripts can rewrite the URL, keep the toggles it was opened with.
      const head = html.search(/<head[\s>]/i);
      if (head >= 0) {
        const end = html.indexOf(">", head) + 1;
        html = `${html.slice(0, end)}\n${EARLY_SCRIPT}${html.slice(end)}`;
      }
      fs.writeFileSync(target, html);
      console.log(`annotated ${target}`);
    }
  }
}

if (import.meta.url === `file://${process.argv[1]}`) main();

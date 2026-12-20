// Sorts a player's failing golds by docs/design/conformance-pushback.json: which failures the
// site's toggles may set aside, and why. A gold counts as exempt under a set of kinds only when
// every binding check it fails is explained by an entry of those kinds for that player, so one
// failure of our own keeps the whole gold failing.

import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";

/** The kinds a toggle can set aside, in the order the toggles appear. */
export const EXEMPT_KINDS = ["pushback", "accepted"];

/** Every combination of toggles, keyed as the page stores it. */
export const MODES = [
  { key: "raw", kinds: [] },
  { key: "pushback", kinds: ["pushback"] },
  { key: "accepted", kinds: ["accepted"] },
  { key: "pushback,accepted", kinds: ["pushback", "accepted"] },
];

export function loadPushback(path) {
  return JSON.parse(readFileSync(path, "utf8"));
}

/** Reads every gold under `<specDir>/gold`, keyed by name, to learn which checks are advisory. */
export function loadGoldChecks(specDir) {
  const golds = new Map();
  const walk = (dir) => {
    for (const entry of readdirSync(dir)) {
      const path = join(dir, entry);
      if (statSync(path).isDirectory()) walk(path);
      else if (entry.endsWith(".gold.json")) {
        const gold = JSON.parse(readFileSync(path, "utf8"));
        const advisory = new Set(
          (gold.checks ?? []).filter((c) => c.advisory).map((c) => checkKey(c.at, c.probe)),
        );
        golds.set(gold.name ?? entry.replace(/\.gold\.json$/, ""), { advisory });
      }
    }
  };
  walk(join(specDir, "gold"));
  return golds;
}

const checkKey = (at, probe) => `${at}\u0000${probe}`;

function globMatch(patterns, value) {
  if (!patterns) return true;
  if (value == null) return false;
  return patterns.some((p) =>
    p === "*" ? true : p.endsWith("*") ? value.startsWith(p.slice(0, -1)) : p === value,
  );
}

const isGoldWide = (m) => !m.probes && !m.at && !m.targets;

function matchersFor(pushback, player, kinds) {
  const out = [];
  for (const entry of pushback.entries) {
    if (!kinds.includes(entry.kind) || !entry.exempt) continue;
    for (const m of entry.exempt) {
      if (m.players.includes("*") || m.players.includes(player)) out.push({ entry, m });
    }
  }
  return out;
}

function covering(matchers, gold, diff) {
  return matchers.find(
    ({ m }) =>
      globMatch(m.golds, gold) &&
      globMatch(m.probes, diff.probe) &&
      globMatch(m.at, diff.at) &&
      globMatch(m.targets, diff.target),
  );
}

/**
 * Classifies one failing result under `kinds`. Returns `{exempt, reasons, open}`: `reasons` are the
 * ids of entries that explain some of its failures, `open` the binding checks nothing explains.
 */
export function classifyResult(result, { pushback, golds, player, kinds }) {
  const matchers = matchersFor(pushback, player, kinds);
  const reasons = new Set();
  const open = new Set();
  const goldWide = matchers.find(({ m }) => isGoldWide(m) && globMatch(m.golds, result.name));
  if (goldWide) reasons.add(goldWide.entry.id);
  const advisory = golds?.get(result.name)?.advisory ?? new Set();
  const binding = (result.diffs ?? []).filter((d) => !advisory.has(checkKey(d.at, d.probe)));
  for (const diff of binding) {
    const hit = covering(matchers, result.name, diff);
    if (hit) reasons.add(hit.entry.id);
    else open.add(`${diff.at} ${diff.probe}`);
  }
  // A gold that errored, or failed with nothing to show, is explained only as a whole.
  const unexplained = result.status === "ERROR" || binding.length === 0;
  const exempt = goldWide ? true : !unexplained && open.size === 0;
  return { exempt, reasons: [...reasons], open: [...open] };
}

/**
 * Scores a lane's results in every mode. `results` is the lane's conformance-results.json. Scores
 * count the core profile, as the site's headline does; `all` counts every gold, as the audit page's
 * own headline does.
 */
export function scoreLane(results, { pushback, golds, player }) {
  const tests = results.results ?? [];
  const failing = tests.filter((r) => r.status !== "PASS");
  const perGold = {};
  for (const r of failing) {
    const modes = {};
    for (const mode of MODES.slice(1)) {
      modes[mode.key] = classifyResult(r, { pushback, golds, player, kinds: mode.kinds }).exempt;
    }
    const all = classifyResult(r, { pushback, golds, player, kinds: EXEMPT_KINDS });
    perGold[r.name] = {
      status: r.status,
      category: r.category,
      profile: r.profile,
      modes,
      reasons: all.reasons,
      open: all.open,
    };
  }
  const scores = {};
  for (const mode of MODES) {
    const excused = (r) => mode.kinds.length > 0 && perGold[r.name]?.modes[mode.key];
    const count = (list) => list.filter((r) => r.status === "PASS" || excused(r)).length;
    // The site's headline leaves suspicious golds out of the core profile; so does this.
    const core = tests.filter((r) => !r.suspicious && (r.profile ?? "core") === "core");
    const byCategory = {};
    for (const r of tests) {
      const c = (byCategory[r.category] ??= { passed: 0, total: 0 });
      c.total += 1;
      if (r.status === "PASS" || excused(r)) c.passed += 1;
    }
    scores[mode.key] = {
      corePassed: count(core),
      coreTotal: core.length,
      allPassed: count(tests),
      allTotal: tests.length,
      excused: tests.filter(excused).length,
      byCategory,
    };
  }
  return { player, scores, golds: perGold };
}

/** The percentage the audit pages print: one decimal place. */
export const percent = (passed, total) =>
  total === 0 ? "0.0%" : `${((passed / total) * 100).toFixed(1)}%`;

/** Which kinds the reader has chosen to set aside: the URL wins, then what they chose last time. */
export const TOGGLE_SCRIPT = String.raw`
(function () {
  var KEY = "rc-conformance-exempt";
  var KINDS = ["pushback", "accepted"];
  function parse(v) { return (v || "").split(",").filter(function (k) { return KINDS.indexOf(k) >= 0; }); }
  // A page may rewrite its own URL before this runs (the inspector does), so it can hand over the
  // parameter it was opened with.
  var fromUrl = "rcExemptFromUrl" in window ? window.rcExemptFromUrl
    : new URLSearchParams(location.search).get("exempt");
  var chosen = fromUrl !== null ? parse(fromUrl) : parse(localStorage.getItem(KEY));
  // A link's choice becomes the reader's, so the pages it leads to (which drop the parameter for
  // the raw view) keep it rather than restoring an older one.
  if (fromUrl !== null) localStorage.setItem(KEY, chosen.join(","));
  function modeKey() { return KINDS.filter(function (k) { return chosen.indexOf(k) >= 0; }).join(",") || "raw"; }
  var listeners = [];
  function apply() {
    var key = modeKey();
    document.documentElement.dataset.rcExempt = key;
    document.querySelectorAll("input[data-rc-exempt]").forEach(function (box) {
      box.checked = chosen.indexOf(box.dataset.rcExempt) >= 0;
    });
    document.querySelectorAll("a[data-rc-keep-exempt]").forEach(function (a) {
      var url = new URL(a.getAttribute("href"), location.href);
      if (key === "raw") url.searchParams.delete("exempt"); else url.searchParams.set("exempt", key);
      a.href = url.href;
    });
    listeners.forEach(function (f) { f(key, chosen.slice()); });
  }
  window.rcExempt = {
    onChange: function (f) { listeners.push(f); f(modeKey(), chosen.slice()); },
    mode: modeKey,
  };
  document.addEventListener("change", function (event) {
    var box = event.target;
    if (!box.dataset || !box.dataset.rcExempt) return;
    chosen = chosen.filter(function (k) { return k !== box.dataset.rcExempt; });
    if (box.checked) chosen.push(box.dataset.rcExempt);
    localStorage.setItem(KEY, chosen.join(","));
    var url = new URL(location.href);
    if (modeKey() === "raw") url.searchParams.delete("exempt"); else url.searchParams.set("exempt", modeKey());
    history.replaceState(null, "", url);
    apply();
  });
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", apply);
  else apply();
})();
`;

/** The two checkboxes. `pushbackHref` is where "what is this?" leads. */
export function toggleBar(pushback, pushbackHref) {
  const boxes = EXEMPT_KINDS.map(
    (kind) =>
      `<label><input type="checkbox" data-rc-exempt="${kind}"> ${escapeHtml(pushback.kinds[kind].toggle)}</label>`,
  ).join("");
  return `<div class="rc-exempt-bar" role="group" aria-label="Failures to set aside">${boxes}<a href="${escapeHtml(pushbackHref)}" data-rc-keep-exempt>What these are</a></div>`;
}

export const TOGGLE_CSS = `
.rc-exempt-bar { display: flex; flex-wrap: wrap; align-items: center; gap: 8px 22px; padding: 12px 16px;
  margin: 0 0 28px; border: 1px solid var(--rule, #d9dfe8); background: var(--surface, #fff);
  font: 13.5px/1.4 "Helvetica Neue", Helvetica, Arial, sans-serif; color: var(--ink, #16202e); }
.rc-exempt-bar label { display: inline-flex; gap: 7px; align-items: center; cursor: pointer; }
.rc-exempt-bar input { width: 16px; height: 16px; margin: 0; accent-color: var(--accent, #2b5fc9); }
.rc-exempt-bar a { margin-left: auto; color: var(--accent, #2b5fc9); }
`;

export const escapeHtml = (value) =>
  String(value).replace(
    /[&<>"']/g,
    (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c],
  );

/** Inline Markdown in the data file: `code` and nothing else. */
export const inline = (text) =>
  escapeHtml(text ?? "").replace(/`([^`]+)`/g, (_, code) => `<code>${code}</code>`);

/** JSON for a <script> element: nothing in it can close the element. */
export const scriptJson = (value) => JSON.stringify(value).replace(/</g, "\\u003c");

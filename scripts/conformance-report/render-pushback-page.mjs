// The site's pushback page: the content of docs/design/conformance-pushback.json, and for each entry
// the failing golds it explains in each player. Rendered by render-site-index.mjs.

import {
  EXEMPT_KINDS,
  MODES,
  TOGGLE_CSS,
  TOGGLE_SCRIPT,
  escapeHtml as escape,
  inline,
  percent,
  toggleBar,
} from "./pushback.mjs";

const EVIDENCE =
  "https://github.com/yschimke/rc-players/blob/main/docs/design/RC_CONFORMANCE_PUSHBACK.md";
const DATA =
  "https://github.com/yschimke/rc-players/blob/main/docs/design/conformance-pushback.json";

const MODE_LABEL = {
  raw: "Raw",
  pushback: "Without pushback",
  accepted: "Without accepted",
  "pushback,accepted": "Without both",
};

const testLink = (player, name) =>
  `<a href="../${escape(player)}/test-inspector.html?test=${encodeURIComponent(name)}" data-rc-keep-exempt><code>${escape(name)}</code></a>`;

function summaryTable(lanes) {
  const head = MODES.map((m) => `<th data-mode="${m.key}">${MODE_LABEL[m.key]}</th>`).join("");
  const rows = lanes
    .map((lane) => {
      const cells = MODES.map((m) => {
        const s = lane.scores[m.key];
        return `<td data-mode="${m.key}"><b>${percent(s.corePassed, s.coreTotal)}</b><span>${s.corePassed} / ${s.coreTotal}</span></td>`;
      }).join("");
      return `<tr><th scope="row"><code>${escape(lane.player)}</code></th>${cells}</tr>`;
    })
    .join("\n");
  return `<table class="summary"><thead><tr><th>Core profile</th>${head}</tr></thead><tbody>
${rows}
</tbody></table>`;
}

/** The golds an entry explains, per player: exempt when nothing else fails in them. */
function explains(entry, lanes) {
  const parts = [];
  for (const lane of lanes) {
    const golds = Object.entries(lane.golds).filter(([, g]) => g.reasons.includes(entry.id));
    if (golds.length === 0) continue;
    const items = golds
      .map(([name, g]) => {
        const fully = g.modes[entry.kind];
        const rest = fully
          ? ""
          : ` <span class="rest">still failing: ${escape(g.open.slice(0, 3).join(", "))}${g.open.length > 3 ? " …" : ""}${g.open.length === 0 ? "explained by more than one kind" : ""}</span>`;
        return `<li class="${fully ? "set-aside" : "partial"}">${testLink(lane.player, name)}${rest}</li>`;
      })
      .join("");
    parts.push(
      `<div class="explains"><h4><code>${escape(lane.player)}</code> · ${golds.length} failing</h4><ul>${items}</ul></div>`,
    );
  }
  return parts.length ? `<div class="explained">${parts.join("")}</div>` : "";
}

function entryCard(entry, lanes) {
  const rows = [
    ["Golds", entry.golds],
    ["The gold asserts", entry.asserts],
    ["AndroidX", entry.androidx],
    ["Why", entry.why],
    ["We propose", entry.proposal],
    ["Status", entry.status],
  ]
    .filter(([, v]) => v)
    .map(([k, v]) => `<dt>${k}</dt><dd>${inline(v)}</dd>`)
    .join("");
  const who = entry.player ?? (entry.players ? entry.players.join(", ") : null);
  const tag = [
    entry.section && entry.section !== "—" ? `§${escape(entry.section)}` : null,
    who ? escape(who) : null,
  ]
    .filter(Boolean)
    .join(" · ");
  return `<article class="entry kind-${escape(entry.kind)}" id="${escape(entry.id)}">
  <h3>${tag ? `<span class="tag">${tag}</span>` : ""}${inline(entry.title)}</h3>
  <dl>${rows}</dl>
  ${explains(entry, lanes)}
</article>`;
}

function openGolds(lanes) {
  return lanes
    .map((lane) => {
      const open = Object.entries(lane.golds).filter(([, g]) => !g.modes[EXEMPT_KINDS.join(",")]);
      const items = open
        .map(
          ([name, g]) =>
            `<li>${testLink(lane.player, name)} <span class="rest">${escape(g.open.slice(0, 3).join(", "))}${g.open.length > 3 ? " …" : ""}</span></li>`,
        )
        .join("");
      return `<div class="explains"><h4><code>${escape(lane.player)}</code> · ${open.length} failing with both toggles on</h4>${
        items ? `<ul>${items}</ul>` : "<p>None.</p>"
      }</div>`;
    })
    .join("");
}

export function renderPushbackPage(pushback, lanes, { runId, commit } = {}) {
  const sections = Object.entries(pushback.kinds)
    .map(([kind, meta]) => {
      const entries = pushback.entries.filter((e) => e.kind === kind);
      const extra =
        kind === "gap"
          ? `<h3 class="sub">Every gold still failing with both toggles on</h3><div class="explained">${openGolds(lanes)}</div>`
          : "";
      return `<section id="kind-${escape(kind)}">
  <h2>${escape(meta.label)}</h2>
  <p class="intro">${inline(meta.intro)}</p>
  ${entries.map((e) => entryCard(e, lanes)).join("\n")}
  ${extra}
</section>`;
    })
    .join("\n");
  const stamp = [
    runId ? `Run ${escape(runId)}` : null,
    commit ? `<code>${escape(commit.slice(0, 7))}</code>` : null,
  ]
    .filter(Boolean)
    .join(" · ");

  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Pushback and accepted differences · RemoteCompose conformance</title>
<style>
  :root {
    --ground: #f4f6f8; --surface: #fff; --ink: #16202e; --muted: #5e6c80;
    --faint: #8494a6; --rule: #d9dfe8; --accent: #2b5fc9; --pass: #1d7a46; --warn: #a15c00;
    --sans: "Helvetica Neue", Helvetica, Arial, sans-serif;
    --mono: ui-monospace, "SF Mono", Menlo, monospace;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --ground: #111721; --surface: #182029; --ink: #e6ebf2; --muted: #97a5b8;
      --faint: #6d7d91; --rule: #29333f; --accent: #7fa9f0; --pass: #5fc28a; --warn: #e0a050;
    }
  }
  * { box-sizing: border-box; }
  body { margin: 0; padding: 0 20px 80px; background: var(--ground); color: var(--ink);
    font-family: var(--sans); line-height: 1.55; -webkit-font-smoothing: antialiased; }
  .wrap { max-width: 980px; margin: 0 auto; }
  header { padding: 48px 0 22px; border-bottom: 2px solid var(--ink); margin-bottom: 28px; }
  .eyebrow { font-family: var(--mono); font-size: 11px; font-weight: 600; letter-spacing: .14em;
    text-transform: uppercase; color: var(--accent); margin: 0 0 12px; }
  .eyebrow a { color: inherit; text-decoration: none; }
  h1 { font-size: clamp(28px, 4.5vw, 40px); line-height: 1.08; letter-spacing: -.02em; margin: 0 0 12px; }
  .standfirst { color: var(--muted); font-size: 17px; margin: 0; max-width: 66ch; }
  .stamp { font-family: var(--mono); font-size: 12px; color: var(--faint); margin: 16px 0 0; }
  h2 { font-size: 22px; margin: 48px 0 6px; letter-spacing: -.01em; }
  h3 { font-size: 16.5px; margin: 0 0 10px; }
  h3.sub { margin: 26px 0 10px; }
  h4 { font-size: 12.5px; margin: 0 0 6px; color: var(--muted); font-weight: 600; }
  .intro { color: var(--muted); margin: 0 0 18px; max-width: 72ch; }
  .tag { font-family: var(--mono); font-size: 11.5px; color: var(--accent); margin-right: 10px;
    font-weight: 600; letter-spacing: .04em; }
  .entry { background: var(--surface); border: 1px solid var(--rule); padding: 18px 20px; margin: 0 0 14px; }
  .entry:target { outline: 2px solid var(--accent); }
  .entry dl { display: grid; grid-template-columns: 9.5em 1fr; gap: 5px 16px; margin: 0; font-size: 14.5px; }
  .entry dt { color: var(--muted); }
  .entry dd { margin: 0; }
  .explained { display: grid; grid-template-columns: repeat(auto-fit, minmax(260px, 1fr)); gap: 12px 20px;
    margin-top: 14px; padding-top: 12px; border-top: 1px dashed var(--rule); }
  .explains ul { list-style: none; margin: 0; padding: 0; font-size: 13px; }
  .explains li { padding: 2px 0; }
  .explains li.set-aside::before { content: "✓ "; color: var(--pass); }
  .explains li.partial::before { content: "~ "; color: var(--warn); }
  .explains p { margin: 0; font-size: 13px; color: var(--muted); }
  .rest { display: block; color: var(--faint); font-family: var(--mono); font-size: 11.5px; padding-left: 1.3em; }
  table.summary { width: 100%; border-collapse: collapse; background: var(--surface);
    border: 1px solid var(--rule); font-size: 14px; margin: 0 0 8px; }
  table.summary th, table.summary td { padding: 9px 12px; border-bottom: 1px solid var(--rule); text-align: left; }
  table.summary td b { font-size: 17px; font-variant-numeric: tabular-nums; }
  table.summary td span { display: block; color: var(--faint); font-family: var(--mono); font-size: 11.5px; }
  table.summary thead th { font-size: 12px; color: var(--muted); font-weight: 600; }
  html[data-rc-exempt="raw"] [data-mode="raw"],
  html[data-rc-exempt="pushback"] [data-mode="pushback"],
  html[data-rc-exempt="accepted"] [data-mode="accepted"],
  html[data-rc-exempt="pushback,accepted"] [data-mode="pushback,accepted"] {
    background: color-mix(in srgb, var(--accent) 12%, transparent); }
  .note { color: var(--muted); font-size: 13.5px; }
  a { color: var(--accent); }
  code { font-family: var(--mono); font-size: .88em; }
  ${TOGGLE_CSS}
</style>
<script>${TOGGLE_SCRIPT}</script>
</head>
<body>
  <div class="wrap">
    <header>
      <p class="eyebrow"><a href="../" data-rc-keep-exempt>Conformance</a> / Pushback</p>
      <h1>Pushback and accepted differences</h1>
      <p class="standfirst">
        Where we think a gold or the format is wrong, where our players deliberately behave like their
        own platform, and which failures each one explains. The toggles on every page of this site set
        those failures aside; the gaps that are ours to fix stay failing either way.
      </p>
      <p class="stamp">${stamp ? `${stamp} · ` : ""}<a href="${EVIDENCE}">Evidence</a> · <a href="${DATA}">Data</a></p>
    </header>

    ${toggleBar(pushback, "#kind-pushback")}

    <h2 style="margin-top:0">Scores</h2>
    <p class="intro">The core profile, as the index scores it. A failing gold is set aside only when an entry
      of a chosen kind explains every binding check it fails; a gold that also fails for a reason of
      our own stays failing (marked ~ below).</p>
    ${summaryTable(lanes)}
    <p class="note">The TypeScript lane is upstream's, and most of the pushback is about it, so it is never adjusted.</p>

${sections}
  </div>
</body>
</html>
`;
}

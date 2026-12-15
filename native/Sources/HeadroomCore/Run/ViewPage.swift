extension View {
  public static let PAGE = ##"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Headroom</title>
<style>
:root {
  --bg: #f4f4f2; --surface: #ffffff; --ink: #1d1d1f; --ink-2: #55555b; --muted: #8a8a90; --line: #e4e4e1;
  --track: #ebebe8; --fill: #a3a3aa; --tip-bg: #ffffff; --ok-ink: #1a7f37; --warn: #e09a1a; --warn-ink: #9a5800; --bad: #e5484d; --bad-ink: #b42318; --run: #ffcc00; --run-dim: #e8d98a; --on-run: #1d1a00; --q: #2f6fdb; --run-fill: #fde9a0; --quiet-fill: #f6efd2; --bad-fill: #fdeceb;
  --build: oklch(0.58 0.17 60); --test: oklch(0.55 0.14 120); --install: oklch(0.55 0.13 165); --browser: oklch(0.55 0.13 240); --bench: oklch(0.55 0.15 300); --other: #333336; --red: var(--bad-ink);
  --font: -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #151517; --surface: #1e1e21; --ink: #ededf0; --ink-2: #b6b6bc; --muted: #85858d; --line: #2d2d31;
    --track: #2a2a2e; --fill: #6f6f77; --tip-bg: #000000; --ok-ink: #4ac26b; --warn: #f3b44a; --warn-ink: #f3b44a; --bad: #ff6b61; --bad-ink: #ff8a80; --run: #ffd60a; --run-dim: #8a7a2a; --on-run: #1d1a00; --q: #6aa8ff; --run-fill: color-mix(in srgb, #ffd60a 24%, #2a2a2e); --quiet-fill: color-mix(in srgb, #ffd60a 9%, #2a2a2e); --bad-fill: color-mix(in srgb, #ff6b61 13%, #1e1e21);
    --build: oklch(0.76 0.17 60); --test: oklch(0.80 0.15 120); --install: oklch(0.78 0.14 165); --browser: oklch(0.76 0.13 220); --bench: oklch(0.74 0.14 300); --other: #f5f5f2; --red: oklch(0.68 0.19 25);
  }
}
* { box-sizing: border-box; }
html { scrollbar-width: none; }
html::-webkit-scrollbar { display: none; width: 0; height: 0; }
#sbar { position: fixed; right: 2px; top: 0; width: 4px; border-radius: 2px; background: var(--fill); opacity: 0; z-index: 7; pointer-events: none; transition: opacity 250ms ease-out; }
#sbar.on { opacity: 0.9; transition: none; }
html { background: var(--bg); color: var(--ink); font: 400 0.875rem/1.35 var(--font); }
body { margin: 0; padding: 0.25rem; container-type: inline-size; }
main { max-width: 40rem; margin: 0 auto; display: grid; gap: 0.25rem; }
section { background: var(--surface); border: 1px solid var(--line); border-radius: 0.5rem; padding: 0.25rem 0.375rem; min-width: 0; }
section[hidden] { display: none; }
.num { font-variant-numeric: tabular-nums; white-space: nowrap; }
.m { color: var(--muted); }
.cut { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; flex: 1; }
.row { display: flex; align-items: center; gap: 0.375rem; padding: 0.125rem 0; min-width: 0; }
#work .row, #top .row, .hist .row { background: linear-gradient(var(--line), var(--line)) bottom / 100% 1px no-repeat; }
#work .row:last-child, #top .row:last-child, .hist .row:last-child { background: none; }
.res, .age { align-self: stretch; display: flex; align-items: center; justify-content: flex-end; border-left: 1px solid var(--line); padding-left: 0.25rem; box-sizing: content-box; }
.tr { display: flex; align-self: stretch; flex: none; margin: -0.125rem 0; }
.tr span { width: 0.75rem; position: relative; }
.tr .v::before, .tr .t::before, .tr .l::before { content: ''; position: absolute; left: 0.3rem; top: 0; bottom: 0; border-left: 1px solid var(--fill); }
.tr .l::before { bottom: 50%; }
.tr .t::after, .tr .l::after { content: ''; position: absolute; left: 0.3rem; right: 0.05rem; top: 50%; border-top: 1px solid var(--fill); }
.dot { width: 0.5rem; height: 0.5rem; border-radius: 50%; flex: none; align-self: center; }
.w { background: var(--warn); } .b { background: var(--bad); }
.wi { color: var(--warn-ink); } .bi { color: var(--bad-ink); }
.big { display: grid; grid-template-columns: repeat(auto-fit, minmax(3.25rem, 1fr)); gap: 0.5rem; }
.big .v { font-size: 1.125rem; font-weight: 650; }
.big .k { font-size: 0.75rem; color: var(--muted); }
.bar { position: relative; height: 0.375rem; background: var(--track); border-radius: 0.1875rem; overflow: hidden; margin-top: 0.25rem; }
.bar i { position: absolute; left: 0; top: 0; bottom: 0; background: var(--fill); }
.bar i.w { background: var(--warn); } .bar i.b { background: var(--bad); }
.bar s { position: absolute; top: 0; bottom: 0; width: 2px; background: var(--muted); }
.agent + .agent { border-top: 1px solid var(--line); margin-top: 0.25rem; padding-top: 0.25rem; }
.agent .name { font-weight: 600; }
.l1 { padding-left: 0.75rem; } .l2 { padding-left: 1.5rem; }
.res, .age { flex: none; text-align: right; white-space: nowrap; overflow: hidden; }
.res { width: 4.4ch; }
.age { width: 3.4ch; }
.age.wide { width: 5.2ch; }
.colhead { color: var(--muted); padding-bottom: 0; }
.colhead .res, .colhead .age { display: flex; justify-content: flex-end; align-items: center; }
@keyframes pulse { 50% { opacity: 0.3; } }
.run .ic { animation: pulse 1.4s ease-in-out infinite; }
@keyframes flip { 0%, 40% { transform: rotate(0); } 50%, 90% { transform: rotate(180deg); } 100% { transform: rotate(360deg); } }
.queued .ic { animation: flip 2.4s ease-in-out infinite; color: var(--warn-ink); }
.queued .cmd { color: var(--warn-ink); }
#queue { padding: 0; overflow: hidden; }
.qg + .qg { border-top: 1px solid var(--line); }
.qh { display: flex; align-items: center; gap: 0.3125rem; padding: 0.3125rem 0.5rem 0.1875rem; font-size: 0.625rem; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted); }
.qh .qc { margin-left: auto; font-variant-numeric: tabular-nums; }
.qh .si { width: 0.6875rem; height: 0.6875rem; }
.qg.run .qh, .qg.left .qh { color: var(--build); } .qg.q .qh { color: var(--ink-2); } .qg.wait .qh, .qg.you .qh { color: var(--red); }
.si { width: 0.75rem; height: 0.75rem; flex: none; display: block; overflow: visible; }
.qj { position: relative; display: grid; grid-template-columns: 0.875rem minmax(0, 1fr) 3.5rem; column-gap: 0.375rem; align-items: center; height: 1.625rem; padding: 0 0.5rem; }
.qj > * { position: relative; }
.qj > .qf { position: absolute; inset: 0.125rem auto 0.125rem 0; background: color-mix(in oklch, var(--k) 20%, transparent); border-right: 2px solid var(--k); }
.qj > .qf.over { background: repeating-linear-gradient(-45deg, color-mix(in oklch, var(--k) 30%, transparent) 0 5px, transparent 5px 10px); border-right: 0; }
.qj > .qf:not(.over) { animation: alive 2s ease-in-out infinite; }
@keyframes alive { 50% { border-right-color: transparent; } }
.qj .si { color: var(--k); }
.qn { color: var(--k); font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.qv { font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; white-space: nowrap; }
.qj.qd .qn { font-weight: 500; }
.qg.wait .qv, .qg.you .qv { color: var(--red); }
.qj[data-copy]:hover { background: var(--track); }
.qnote { display: flex; align-items: center; gap: 0.3125rem; padding: 0 0.5rem 0.25rem 1.75rem; margin-top: -0.125rem; font-size: 0.6875rem; color: var(--muted); white-space: nowrap; overflow: hidden; }
.qnote .si { width: 0.6875rem; height: 0.6875rem; color: var(--k); }
.qnote span { overflow: hidden; text-overflow: ellipsis; }
.qnote b { color: var(--ink); font-weight: 600; }
.qdots { display: inline-flex; gap: 2px; margin-right: 0.1875rem; vertical-align: 0.15em; }
.qdots i { width: 3px; height: 3px; border-radius: 50%; background: currentColor; animation: qwait 1.2s ease-in-out infinite; }
.qdots i:nth-child(2) { animation-delay: 0.2s; } .qdots i:nth-child(3) { animation-delay: 0.4s; }
@keyframes qwait { 0%, 60%, 100% { opacity: 0.25; } 30% { opacity: 1; } }
#mac { position: relative; }
#mac .big { margin-right: 1.125rem; }
#help { position: absolute; top: 0.25rem; right: 0.25rem; width: 1rem; height: 1rem; padding: 0; border-radius: 50%; border: 1px solid var(--line); background: var(--track); color: var(--muted); font: 600 0.625rem/1 var(--font); cursor: pointer; }
#help:hover { color: var(--ink); }
#leg { position: fixed; inset: 0; z-index: 11; display: none; place-items: center; background: color-mix(in srgb, var(--bg) 72%, transparent); }
#leg.on { display: grid; }
.legc { width: min(24rem, calc(100% - 1rem)); padding: 0.5rem 0.625rem; border-radius: 0.75rem; background: var(--surface); border: 1px solid var(--line); box-shadow: 0 4px 18px rgba(0,0,0,0.25); overflow: hidden; }
.lg { display: grid; grid-template-columns: 1fr 1fr; gap: 0.25rem 0.625rem; font-size: 0.75rem; }
.lg div { display: flex; align-items: center; gap: 0.375rem; color: var(--k); }
.lg span { color: var(--ink-2); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.legcap { margin-top: 0.5rem; text-align: center; font-size: 0.6875rem; color: var(--muted); }
.fly .lg div { opacity: 0; transform: translate(var(--fx), var(--fy)) scale(0.2) rotate(var(--fr)); filter: blur(6px); animation: fly 0.7s cubic-bezier(.2, 1.4, .4, 1) forwards; animation-delay: calc(var(--i) * 70ms); }
.fly .legcap { opacity: 0; animation: fade 0.5s 1s forwards; }
@keyframes fly { to { opacity: 1; transform: none; filter: none; } }
@keyframes fade { to { opacity: 1; } }
.still *, .still *::before, .still *::after { animation: none !important; transition: none !important; }
.still .fly .lg div, .still .fly .legcap { opacity: 1; transform: none; filter: none; }
.row.run .cmd { font-weight: 600; }
.live2 { background: none !important; padding-top: 0; gap: 0.375rem; }
.spark { display: inline-flex; align-items: flex-end; gap: 1px; height: 0.875rem; width: 4.5rem; flex: none; }
.spark i { flex: 1; background: var(--fill); border-radius: 1px 1px 0 0; }
.prog { display: inline-flex; align-items: center; gap: 0.25rem; flex: none; }
.pbar { width: 3rem; height: 0.3125rem; background: var(--track); border-radius: 0.15rem; overflow: hidden; }
.pbar i { display: block; height: 100%; background: var(--ink-2); }
.pbar i.over { background: var(--warn); }
@media (prefers-reduced-motion: reduce) { .run .ic, .queued .ic, .qj > .qf, .qdots i { animation: none !important; } .fly .lg div, .fly .legcap { animation: none; opacity: 1; transform: none; filter: none; } }
.res { color: var(--muted); }
.mini, .hist .bar2 { margin-left: 0.25rem; }
.hist .bar2 { flex: none; width: 3.5rem; height: 0.3125rem; background: var(--track); border-radius: 0.15rem; overflow: hidden; align-self: center; }
.hist .bar2 i { display: block; height: 100%; background: var(--fill); }
.hist .bar2 i.b { background: var(--bad); }
.tree { font-family: ui-monospace, Menlo, monospace; white-space: pre; color: var(--fill); flex: none; }
.sub { font-weight: 550; }
.cmd { color: var(--ink); }
.headroom { color: var(--muted); flex: none; }
.glyph { width: 1rem; text-align: center; color: var(--muted); flex: none; }
.done-mark { font-size: 0.75rem; }
.done-peak { color: var(--muted); opacity: 0.6; }
.ic { display: inline-block; flex: none; width: 1em; height: 1em; background: currentColor; -webkit-mask-size: contain; mask-size: contain; -webkit-mask-repeat: no-repeat; mask-repeat: no-repeat; -webkit-mask-position: center; mask-position: center; vertical-align: -0.125em; }
.row .ic { align-self: center; }
.vg { display: inline-flex; align-items: flex-end; gap: 1px; height: 0.75em; margin-right: 0.3em; vertical-align: -0.05em; }
.vg i { display: block; width: 0.19em; height: 100%; border-radius: 0.05em; background: currentColor; opacity: 0.3; }
.vg i.on { opacity: 1; }
.k { display: flex; align-items: center; }
.mini { width: 3.5rem; flex: none; height: 0.3125rem; background: var(--track); border-radius: 0.15rem; overflow: hidden; align-self: center; }
.mini i { display: block; height: 100%; background: var(--fill); }
.sm { font-size: 0.75rem; }
.off main { opacity: 0.5; }
.sub-row { cursor: pointer; }
.sub-row.open .sub { text-decoration: underline; text-decoration-color: var(--fill); }
.note-row, .detail-row { background: none !important; align-items: stretch; }
.note-row .cut { font-size: 0.75rem; font-style: italic; }
.detail { flex: 1; min-width: 0; font-size: 0.75rem; padding: 0.125rem 0 0.25rem 0.25rem; display: grid; gap: 0.25rem; }
.detail .brief { color: var(--ink-2); white-space: pre-wrap; cursor: pointer; display: -webkit-box; -webkit-line-clamp: 3; -webkit-box-orient: vertical; overflow: hidden; border-left: 2px solid var(--line); padding-left: 0.375rem; }
.detail .brief.full { display: block; }
.detail .note { color: var(--muted); font-style: italic; }
.detail .report { color: var(--ink); white-space: pre-wrap; border-left: 2px solid var(--fill); padding-left: 0.375rem; max-height: 16rem; overflow: auto; }
.tip { position: fixed; display: none; z-index: 9; pointer-events: none; max-width: 17rem; padding: 0.25rem 0.5rem; border-radius: 0.375rem; background: var(--tip-bg); color: var(--ink); border: 1px solid var(--line); box-shadow: 0 2px 8px rgba(0,0,0,0.18); font-size: 0.75rem; line-height: 1.35; }
.tip .tg { display: grid; grid-template-columns: auto auto; column-gap: 0.75rem; row-gap: 0.0625rem; }
.tip .tk { color: var(--muted); }
.tip .tv { font-weight: 600; text-align: right; font-variant-numeric: tabular-nums; }
.tip .tv.w { color: var(--warn-ink); } .tip .tv.b { color: var(--bad-ink); } .tip .tv.g { color: var(--ok-ink); }
.tip .tt { font-weight: 600; margin-bottom: 0.125rem; }
.tip .tsep { grid-column: 1 / -1; height: 1px; background: var(--line); margin: 0.1875rem 0; }
.tip .tk.tn { color: var(--ink); max-width: 11rem; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
.tip .tv.top { font-weight: 500; color: var(--ink-2); }
#mini { position: fixed; top: 0; left: 0; right: 0; z-index: 8; display: flex; gap: 0.625rem; justify-content: space-between; padding: 0.25rem 0.5rem; background: var(--surface); border-bottom: 1px solid var(--line); font-size: 0.75rem; transform: translateY(-100%); opacity: 0; transition: transform 140ms ease-out, opacity 140ms ease-out; }
#mini.on { transform: none; opacity: 1; }
[data-copy] { cursor: pointer; }
.toast { position: fixed; z-index: 10; pointer-events: none; padding: 0.125rem 0.5rem; border-radius: 1rem; background: var(--tip-bg); color: var(--ink); border: 1px solid var(--line); box-shadow: 0 2px 8px rgba(0,0,0,0.18); font-size: 0.75rem; font-weight: 600; opacity: 0; transform: translateY(4px); transition: opacity 120ms ease-out, transform 120ms ease-out; }
.toast.on { opacity: 1; transform: none; }
@media (prefers-reduced-motion: reduce) { .toast { transition: none; } }
#mini .mv { display: inline-flex; align-items: center; gap: 0.25rem; font-weight: 600; }
@media (prefers-reduced-motion: reduce) { #mini { transition: none; } }
#work .row:hover, #top .row:hover, .hist .row:hover { background-color: var(--track); }
@container (min-width: 44rem) { main { max-width: 64rem; grid-template-columns: 1fr 1fr; align-items: start; } #mac, #queue { grid-column: 1 / -1; } }
</style>
</head>
<body>
<div id="mini"></div>
<div id="sbar"></div>
<div id="leg"></div>
<main>
<section id="mac"></section>
<section id="notes" hidden></section>
<section id="queue" hidden></section>
<section id="work"></section>
<section id="top"></section>
<section id="today" hidden></section>
</main>
<script>
const $ = id => document.getElementById(id)
function el(tag, cls, text, title, copy) {
  const n = document.createElement(tag)
  if (copy) n.dataset.copy = copy
  if (cls) n.className = cls
  if (text != null) n.textContent = text
  if (title) n.dataset.tip = title
  return n
}
function put(p, ...kids) { for (const k of kids) if (k) p.append(k); return p }
function clear(n) { while (n.firstChild) n.firstChild.remove(); return n }
function short(s) {
  if (s == null || !isFinite(s)) return ''
  s = Math.max(0, Math.round(s))
  return s < 60 ? s + 's' : s < 3600 ? Math.round(s / 60) + 'm' : s < 86400 ? Math.round(s / 3600) + 'h' : Math.round(s / 86400) + 'd'
}
function dur(s) {
  if (s == null || !isFinite(s)) return '—'
  s = Math.max(0, Math.round(s))
  if (s < 60) return s + 's'
  if (s < 3600) return Math.round(s / 60) + 'm'
  if (s < 86400) { const h = Math.floor(s / 3600), m = Math.round((s % 3600) / 60); return h + 'h' + (m ? m + 'm' : '') }
  return Math.round(s / 86400) + 'd'
}
function mb(m) { return m == null ? '—' : m >= 9.95 * 1024 ? Math.round(m / 1024) + 'G' : m >= 1000 ? (m / 1024).toFixed(1) + 'G' : Math.round(m) + 'M' }
function who(a) { return a.title || String(a.pid) }
const TYPE_ICON = { 'test-file': 'testtube.2', 'test-suite': 'testtube.2', 'rust-build': 'hammer', xcode: 'hammer', 'browser-sweep': 'safari', bench: 'gauge.with.needle', seed: 'tray.and.arrow.down', install: 'shippingbox', other: 'terminal' }
function icon(name, cls) {
  const png = (window.headroomIcons || {})[name]
  if (!png) return null
  const s = el('span', 'ic' + (cls ? ' ' + cls : ''))
  s.style.webkitMaskImage = s.style.maskImage = 'url("' + png + '")'
  return s
}
function vitalGlyph(idx) {
  const g = el('span', 'vg')
  for (let i = 0; i < 3; i++) g.append(el('i', i === idx ? 'on' : ''))
  return g
}
function bar(frac, lv, mark) {
  const b = el('div', 'bar'), i = el('i', lv)
  i.style.width = Math.max(0, Math.min(1, frac)) * 100 + '%'
  b.append(i)
  if (mark != null) { const s = el('s'); s.style.left = mark * 100 + '%'; b.append(s) }
  return b
}
function mini(frac) { const m = el('span', 'mini'), i = el('i'); i.style.width = Math.max(2, Math.min(100, frac * 100)) + '%'; m.append(i); return m }

const helpBtn = el('button', null, '?', 'Legend')
helpBtn.id = 'help'
helpBtn.addEventListener('click', e => { e.stopPropagation(); showLegend(false) })
function renderMac(s) {
  const box = clear($('mac')), r = s.readings || {}, L = (s.limits || {}).light || {}, S = (s.limits || {}).stop || {}
  const g = el('div', 'big'), cells = []
  const m = r.memory
  if (m && m.freePercent != null) {
    const lv = m.freePercent < (S.memoryFreePercent ?? 10) || m.pressureLevel >= 4 ? 'b' : m.freePercent < (L.memoryFreePercent ?? 25) || m.pressureLevel >= 2 ? 'w' : ''
    cells.push(['mem', (100 - m.freePercent) + '%', 1 - m.freePercent / 100, lv, 1 - (L.memoryFreePercent ?? 25) / 100,
      rows('Memory', [['used', (100 - m.freePercent) + '%'], ['of', Math.round((m.totalBytes || 0) / 2 ** 30) + ' GB'], ['pressure', m.pressureLevel >= 4 ? 'critical' : m.pressureLevel >= 2 ? 'warning' : 'normal', m.pressureLevel >= 4 ? 'b' : m.pressureLevel >= 2 ? 'w' : 'g'], ['swap', m.swapUsedMB != null ? mb(m.swapUsedMB) : null]])])
  }
  const c = r.cpu
  if (c && c.perCore != null) {
    const lv = c.perCore > (L.overbookedPerCore ?? 3) ? 'b' : c.perCore > (L.loadPerCore ?? 1) ? 'w' : ''
    cells.push(['cpu', Math.round(c.perCore * 100) + '%', c.perCore / 2, lv, 0.5, rows('CPU', [['busy', Math.round(c.perCore * 100) + '%', c.perCore > 1 ? 'w' : ''], ['cores', String(c.cores)], ['load 1 · 5 · 15m', (c.load || []).map(x => x.toFixed(1)).join(' · ')]])])
  }
  const d = r.disk
  if (d && d.freeGB != null && d.totalBytes) {
    const total = d.totalBytes / 1e9, lv = d.freeGB < (S.diskFreeGB ?? 5) ? 'b' : d.freeGB < (L.diskFreeGB ?? 15) ? 'w' : ''
    const fall = diskFall(s)
    cells.push(['disk' + (fall ? ' −' + fall.gb.toFixed(1) + 'G/' + fall.min + 'm' : ''), d.freeGB.toFixed(0) + 'G', 1 - d.freeGB / total, lv || (fall ? 'w' : ''), 1 - (L.diskFreeGB ?? 15) / total,
      rows('Disk', [['free', d.freeGB.toFixed(1) + ' GB', lv], ['of', Math.round(total) + ' GB'], ['last 10 min', fall ? '−' + fall.gb.toFixed(1) + ' GB' : null, 'w']])])
  }
  const p = s.processes || {}
  const topOf = (list, val) => (list || []).slice(0, 5).map(x => [x.name + (x.count > 1 ? ' ×' + x.count : ''), val(x)])
  if (cells[0]) cells[0][5] = withTop(cells[0][5], topOf(p.byMemory, x => mb(x.mb)))
  if (cells[1]) cells[1][5] = withTop(cells[1][5], topOf(p.byCpu, x => Math.round(x.cpu) + '%'))
  const gp = r.gpu
  if (gp && gp.utilPercent != null) {
    const u = gp.utilPercent
    cells.push(['gpu', Math.round(u) + '%', u / 100, u >= 90 ? 'w' : '', null, rows('GPU', [['busy', Math.round(u) + '%', u >= 90 ? 'w' : ''], ['per process', 'not available']]), 'gpu'])
  }
  const n = r.network
  if (n && (n.inBps != null || n.outBps != null)) {
    const tot = (n.inBps || 0) + (n.outBps || 0)
    cells.push(['net', rate(n.inBps), Math.min(1, Math.log10(1 + tot / 1e4) / 4), '', null,
      withTop(rows('Network', [['down', rate(n.inBps) + '/s'], ['up', rate(n.outBps) + '/s'], ['via', n.interface]]), (p.byNet || []).slice(0, 5).map(x => [x.name + (x.count > 1 ? ' ×' + x.count : ''), '↓' + rate(x.inBps) + ' ↑' + rate(x.outBps)])), 'net'])
  }
  const mini = clear($('mini'))
  cells.forEach(([k, v, frac, lv, mark, title, kind], idx) => {
    const glyph = () => kind === 'gpu' ? icon('square.stack.3d.up') || el('span', null, '▦') : kind === 'net' ? icon('arrow.up.arrow.down') || el('span', null, '⇅') : vitalGlyph(idx)
    const cell = el('div', null, null, title)
    put(cell, el('div', 'v num' + (lv === 'b' ? ' bi' : lv === 'w' ? ' wi' : ''), v), put(el('div', 'k' + (k.includes('−') ? ' wi' : '')), glyph(), el('span', null, k.split(' ')[0])), bar(frac, lv, mark))
    g.append(cell)
    mini.append(put(el('span', 'mv' + (lv === 'b' ? ' bi' : lv === 'w' ? ' wi' : ''), null, title), glyph(), el('span', 'num', v)))
  })
  box.append(g, helpBtn)
  const b = r.battery
  if (b && b.present && b.state === 'discharging') {
    const lv = b.percent < (S.batteryPercent ?? 20) || b.minutesRemaining < (S.batteryMinutes ?? 30) ? 'b' : b.minutesRemaining < 2 * (S.batteryMinutes ?? 30) ? 'w' : ''
    box.append(put(el('div', 'row sm'), el('span', 'm', 'battery'), el('span', 'num ' + (lv === 'b' ? 'bi' : lv === 'w' ? 'wi' : ''), b.percent + '%')))
  }
}

function diskFall(s) {
  const h = s.history, d = (s.readings || {}).disk
  if (!h || !h.at || !d || d.freeGB == null) return null
  const now = Date.parse(s.at), lim = ((s.limits || {}).light || {}).diskFallGBper10min ?? 1
  let best = null
  for (let i = 0; i < h.at.length; i++) {
    if (now - h.at[i] > 10.5 * 60000 || h.freeGB[i] == null) continue
    if (!best || h.freeGB[i] > best.v) best = { v: h.freeGB[i], t: h.at[i] }
  }
  if (!best) return null
  const gb = best.v - d.freeGB
  return gb >= lim ? { gb, min: Math.max(1, Math.round((now - best.t) / 60000)) } : null
}

function renderNotes(s) {
  const box = clear($('notes')), list = s.notes || []
  box.hidden = !list.length
  for (const n of list) box.append(put(el('div', 'row', null, rows('Note · information, not an instruction', [['from session', n.session || 'unknown'], ['posted', dur(n.ageS) + ' ago'], ['for', n.project || 'whole Mac'], ['expires in', n.expiresInS != null ? dur(n.expiresInS) : null]])),
    el('span', 'glyph', '✎'), el('span', 'cut', n.text), el('span', 'num m sm', dur(n.ageS))))
}

function rate(b) { if (b == null) return '—'; return b < 1024 ? '0' : b < 1048576 ? Math.round(b / 1024) + 'K' : (b / 1048576).toFixed(b < 10485760 ? 1 : 0) + 'M' }
function withTop(tip, top) {
  if (!top.length) return tip
  const d = JSON.parse(tip)
  d.r.push(['—', '—', 'sep'], ...top.map(([k, v]) => [k, v, 'top']))
  return JSON.stringify(d)
}
function rows(title, list) { return JSON.stringify({ t: title, r: list.filter(x => x && x[1] != null && x[1] !== '') }) }
let curWho = ''
function hm(ms) { const d = new Date(ms); return String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') }
function cmdRow(c, tree) {
  const g = c.headroom, name = c.name || (g && (g.label || g.type)) || '—'
  const queued = g && g.state === 'waiting'
  const r = el('div', 'row' + (c.loop ? '' : queued ? ' queued' : ' run'))
  r.dataset.copy = 'Headroom · task "' + name + '" · ' + (c.loop ? 'wait loop' : queued ? 'waiting in Headroom' : 'running') + ' ' + dur(c.ageS ?? c.oldestS) + (c.ageS != null ? ' (since ' + hm(Date.now() - c.ageS * 1000) + ')' : '') + ' · ' + curWho + (c.agentId ? ' · subagent ' + c.agentId : '') + (g && g.jobId ? ' · Headroom job ' + g.jobId : '')
  const cpu = Math.round(c.cpu || 0), age = c.ageS ?? c.oldestS
  const state = c.loop ? 'wait loop' : queued ? 'waiting its turn in Headroom' : g ? 'running in Headroom' : 'running'
  const ic = c.loop ? icon('arrow.triangle.2.circlepath', 'wi') : queued ? icon('hourglass', 'm') : icon(g ? TYPE_ICON[g.type] || 'terminal' : 'terminal')
  const wj = queued && last && last.headroom ? (last.headroom.waiting || []).find(w => w.id === g.jobId) : null
  if (ic) ic.dataset.tip = wj ? rows('Waiting in Headroom', [['in line', wj.position + ' of ' + last.headroom.waiting.length], ['waited', dur(wj.waitedS)], ['starts', wj.startsInS == null ? 'when it fits' : wj.startsInS === 0 ? 'now' : 'in ~' + dur(wj.startsInS)], ['held by', wj.why || null, 'w']]) : state
  put(r, treeEl(tree), ic, el('span', 'cut cmd' + (c.loop ? ' wi' : ''), name, name),
    el('span', 'num sm res', cpu >= 1 ? cpu + '%' : '', 'CPU now'), el('span', 'num sm res', c.mb >= 10 ? mb(c.mb) : '', 'memory now'),
    el('span', 'num sm age ' + (c.loop ? 'wi' : 'm'), short(age), age != null ? rows(null, [['started', hm(Date.now() - age * 1000)], ['running', dur(age)]]) : null))
  if (c.loop || queued) return r
  const key = curWho + '|' + name + '|' + Math.round(((last ? Date.parse(last.at) : Date.now()) / 1000 - (age || 0)) / 20)
  const h = cpuHist.get(key) || []
  if (freshTick) { h.push(cpu); if (h.length > 24) h.shift(); cpuHist.set(key, h) }
  const sp = el('span', 'spark', null, rows('CPU, last ' + h.length * 4 + 's', [['now', cpu + '%'], ['peak', Math.max(0, ...h) + '%'], ['average', Math.round(h.reduce((a, b) => a + b, 0) / Math.max(1, h.length)) + '%']]))
  const top = Math.max(100, ...h)
  for (let i = 0; i < 24; i++) { const v = h[h.length - 24 + i]; const b = el('i'); b.style.height = v == null ? '0' : Math.max(6, v / top * 100) + '%'; sp.append(b) }
  const job = g && last && last.headroom ? (last.headroom.running || []).find(j => j.id === g.jobId) : null
  const prog = el('span', 'prog')
  if (job && job.usualS) {
    const f = job.elapsedS / job.usualS, pb = el('span', 'pbar', null, rows('Progress', [['running', dur(job.elapsedS)], [job.usualIsGuess ? 'guess' : 'usually', dur(job.usualS)], ['peak memory', job.peakMB != null ? mb(job.peakMB) : null]])), pi = el('i', f > 1 ? 'over' : '')
    pi.style.width = Math.min(100, f * 100) + '%'
    pb.append(pi)
    prog.append(pb, el('span', 'num sm ' + (f > 1 ? 'wi' : 'm'), short(job.elapsedS) + '/' + short(job.usualS)))
  }
  const procs = (c.procs || []).map(p => p.name + (p.count > 1 ? ' ×' + p.count : '')).join(' · ')
  const cont = tree.replace(/├ $/, '│ ').replace(/└ $/, '  ')
  const d2 = put(el('div', 'row live2'), treeEl(cont), sp, el('span', 'cut m sm', procs, procs ? rows('Processes', (c.procs || []).map(p => [p.name, '×' + p.count])) : null), prog)
  const f = document.createDocumentFragment()
  f.append(r, d2)
  return f
}
const cpuHist = new Map()
let freshTick = false, prevAt = null
function treeEl(t) {
  const w = el('span', 'tr')
  for (let i = 0; i < t.length; i += 2) {
    const c = t[i]
    w.append(el('span', c === '├' ? 't' : c === '└' ? 'l' : c === '│' ? 'v' : ''))
  }
  return w
}
const openSubs = new Set(), openBriefs = new Set(), details = {}
function loadDetail(id) {
  fetch('/api/subagent?id=' + encodeURIComponent(id), { cache: 'no-store' }).then(r => r.ok ? r.json() : null).then(d => { if (d) { details[id] = d; if (last) render(last) } }).catch(() => {})
}
function detailEl(id) {
  const d = details[id], box = el('div', 'detail')
  if (!d) { box.append(el('div', 'm', '…')); return box }
  if (d.brief) {
    const b = el('div', 'brief' + (openBriefs.has(id) ? ' full' : ''), d.brief, openBriefs.has(id) ? null : 'brief · click to expand')
    b.addEventListener('click', e => { e.stopPropagation(); openBriefs.has(id) ? openBriefs.delete(id) : openBriefs.add(id); render(last) })
    box.append(b)
  }
  const notes = d.notes || []
  for (const n of notes.slice(-6)) box.append(el('div', 'note', n))
  if (d.report) box.append(el('div', 'report', d.report, 'report'))
  return box
}
function cols(cpu, mem, age, ageCls, lead, ageTip) {
  const a = el('span', 'num sm age ' + (ageCls || 'm') + (lead ? ' wide' : ''), null, ageTip)
  if (lead) a.append(lead, ' ')
  a.append(age)
  return [el('span', 'num sm res' + (ageCls === 'wi' && mem ? ' wi' : ''), cpu, cpu ? 'CPU now' : null), el('span', 'num sm res' + (ageCls === 'wi' && mem === 'idle' ? ' wi' : ''), mem, mem === 'idle' ? 'nothing running' : mem ? 'memory now' : null), a]
}

function recentRow(x, tree) {
  const name = x.name || (x.gate ? x.gate.type : 'command')
  const r = el('div', 'row done')
  r.dataset.copy = 'Headroom · task "' + name + '" · ' + (x.failed ? 'failed' : 'finished') + (x.endedAt ? ' ' + hm(x.endedAt) : '') + ' · took ' + dur(x.tookS) + (x.peakMB != null ? ' · peak ' + Math.round(x.peakCpu || 0) + '% CPU ' + mb(x.peakMB) : '') + ' · ' + curWho + ' · id ' + x.id
  const ic = el('span', 'glyph done-mark' + (x.failed ? ' bi' : ''), x.failed ? '✕' : '✓', (x.failed ? 'failed' : 'finished') + (x.gate ? ' · Headroom' : ''))
  const peak = rows('Peak', [['CPU', x.peakCpu != null ? Math.round(x.peakCpu) + '%' : null], ['memory', x.peakMB != null ? mb(x.peakMB) : null]])
  return put(r, treeEl(tree), ic, el('span', 'cut' + (x.failed ? ' bi' : ' m'), name, name),
    el('span', 'num sm res'),
    el('span', 'num sm res done-peak', x.peakMB >= 10 ? mb(x.peakMB) : '', x.peakMB != null || x.peakCpu != null ? peak : 'not measured'),
    el('span', 'num sm age m', short(x.tookS), rows(null, [[x.failed ? 'failed' : 'finished', x.endedAt ? hm(x.endedAt) : null, x.failed ? 'b' : ''], ['took', dur(x.tookS)]])))
}
const RECENT_SESSION = 5, RECENT_SUB = 3

const RED = 'oklch(0.68 0.19 25)'
const SVG = {
  heavy: '<rect x="1" y="3" width="10" height="6" rx="1" fill="currentColor"/><path d="M3 3l-2 3M6 3l-3 6M9 3l-3 6M11 4l-2 5" stroke="#141414" stroke-width="1.3"/>',
  test: '<path d="M4.5 1h3M5 1v4L2 10.5h8L7 5V1" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linejoin="round"/><path d="M3.2 8.5h5.6" stroke="currentColor" stroke-width="1.2"/>',
  build: '<path d="M2 10l5-5M6 2l4 4-1.5 1.5-4-4z" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/>',
  browser: '<circle cx="6" cy="6" r="5" fill="none" stroke="currentColor" stroke-width="1.1"/><path d="M8 4L5 5 4 8l3-1z" fill="currentColor"/>',
  install: '<path d="M6 1.5v6M3.5 5L6 7.5 8.5 5M2 9v1.5h8V9" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" stroke-linejoin="round"/>',
  bench: '<path d="M1.5 9a4.5 4.5 0 019 0" fill="none" stroke="currentColor" stroke-width="1.2"/><path d="M6 9l2.5-3" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"/>',
  other: '<path d="M2 3l3 3-3 3M6.5 9.5H10" fill="none" stroke="currentColor" stroke-width="1.3" stroke-linecap="round" stroke-linejoin="round"/>',
  queue: '<path d="M3 1h6M3 11h6M3.5 1c0 3 5 3 5 5s-5 2-5 5M8.5 1c0 3-5 3-5 5s5 2 5 5" fill="none" stroke="currentColor" stroke-width="1.1"/>',
  more: '<rect x="1" y="4" width="7" height="6" rx="1" fill="none" stroke="currentColor" stroke-width="1.1"/><path d="M3 2.5h7v5.5" fill="none" stroke="currentColor" stroke-width="1.1"/>',
  quiet: '<path d="M7.5 1.2a4.8 4.8 0 100 9.6a6.5 6.5 0 010-9.6z" fill="currentColor"/>',
  over: '<circle cx="6" cy="6.5" r="4.5" fill="none" stroke="currentColor" stroke-width="1.2"/><path d="M6 4v2.5l1.6 1M4.5 1h3" stroke="currentColor" stroke-width="1.2" stroke-linecap="round" fill="none"/>',
  stuck: '<circle cx="6" cy="6" r="5.5" fill="' + RED + '"/><rect x="5.3" y="2.5" width="1.4" height="4.5" rx=".7" fill="#fff"/><circle cx="6" cy="9" r=".8" fill="#fff"/>',
  battery: '<rect x=".8" y="3.5" width="9" height="5" rx="1" fill="none" stroke="currentColor" stroke-width="1"/><rect x="10.2" y="5" width="1" height="2" fill="currentColor"/><rect x="2" y="4.7" width="2" height="2.6" fill="' + RED + '"/>',
  disk: '<rect x="1" y="3" width="10" height="6" rx="1.5" fill="none" stroke="currentColor" stroke-width="1.1"/><circle cx="8.5" cy="6" r=".9" fill="' + RED + '"/>',
  hand: '<circle cx="6" cy="6" r="5.5" fill="' + RED + '"/><path d="M4 7V4.5m1.3 2V3.6m1.3 3V3.9m1.3 3.1V5" stroke="#fff" stroke-width="1" stroke-linecap="round"/>',
  leftover: '<circle cx="6" cy="6" r="5" fill="none" stroke="currentColor" stroke-width="1.3"/><path d="M6 3v3l2 1.5" stroke="currentColor" stroke-width="1.3" fill="none" stroke-linecap="round"/>',
  running: '<path d="M3 2l7 4-7 4z" fill="currentColor"/>',
}
function svg(name) {
  const w = document.createElement('span')
  w.innerHTML = '<svg class="si" viewBox="0 0 12 12" aria-hidden="true">' + SVG[name] + '</svg>'
  return w.firstChild
}
const KIND = { 'rust-build': 'build', xcode: 'build', 'test-file': 'test', 'test-suite': 'test', 'browser-sweep': 'browser', bench: 'bench', install: 'install' }
function kindOf(type) { return KIND[type] || 'other' }
function gb(m) { return m == null ? '—' : (m / 1024).toFixed(1) + ' GB' }
function clock(s) {
  if (s == null || !isFinite(s)) return ''
  s = Math.max(0, Math.round(s))
  const two = n => String(n).padStart(2, '0')
  return (s >= 3600 ? Math.floor(s / 3600) + ':' + two(Math.floor(s / 60) % 60) : two(Math.floor(s / 60))) + ':' + two(s % 60)
}
function qRow(o) {
  const wrap = document.createElement('div')
  wrap.style.setProperty('--k', 'var(--' + o.kind + ')')
  const r = el('div', 'qj' + (o.dim ? ' qd' : ''), null, null, o.copy)
  if (o.fill != null) { const f = el('span', 'qf' + (o.fill > 1 ? ' over' : '')); f.style.width = Math.min(100, o.fill * 100) + '%'; r.append(f) }
  const v = el('span', 'qv', null, o.vtip)
  if (o.dots) { const d = el('span', 'qdots'); d.append(el('i'), el('i'), el('i')); v.append(d) }
  v.append(document.createTextNode(o.value || ''))
  put(r, svg(o.icon), el('span', 'qn', o.name, o.tip), v)
  wrap.append(r)
  if (o.note) {
    const n = el('div', 'qnote', null, o.ntip)
    const t = el('span')
    if (o.note[0]) t.append(el('b', null, o.note[0]))
    const rest = o.note.slice(1).filter(Boolean).join(' · ')
    if (rest) t.append(document.createTextNode((o.note[0] ? ' · ' : '') + rest))
    put(n, o.nicon ? svg(o.nicon) : null, t)
    wrap.append(n)
  }
  return wrap
}
function qGroup(cls, icon, title, list) {
  if (!list.length) return null
  const g = el('div', 'qg ' + cls)
  g.append(put(el('div', 'qh'), svg(icon), el('span', null, title), el('span', 'qc', String(list.length))))
  for (const r of list) g.append(r)
  return g
}
function renderQueue(s) {
  const box = clear($('queue')), H = s.headroom || {}, items = [], seen = new Set()
  for (const a of s.agents || []) {
    const w = who(a)
    for (const c of a.commands || []) if (!c.loop && !(c.headroom && c.headroom.state === 'waiting') && !c.agentId) items.push({ c, w, p: a.project })
    for (const g of a.groups || []) if (g.headroom && g.headroom.state !== 'waiting') items.push({ c: { ...g, name: null, ageS: g.oldestS, procs: [{ name: g.name, count: g.count }] }, w, p: a.project })
    for (const sub of a.subagents || []) for (const c of sub.commands || []) if (!c.loop && !(c.headroom && c.headroom.state === 'waiting')) items.push({ c, w, p: a.project, sub: sub.description })
  }
  for (const it of items) if (it.c.headroom && it.c.headroom.jobId != null) seen.add(it.c.headroom.jobId)
  for (const j of H.running || []) if (!seen.has(j.id)) items.push({ c: { name: null, ageS: j.elapsedS, headroom: { jobId: j.id, type: j.type, label: j.label, state: 'running' } }, w: null, p: j.project })
  items.sort((x, y) => (y.c.ageS ?? 0) - (x.c.ageS ?? 0))
  const waiting = (H.waiting || []).slice().sort((x, y) => x.position - y.position)
  const queued = waiting.filter(j => j.blocked !== 'stuck' && j.blocked !== 'mac'), held = waiting.filter(j => j.blocked === 'stuck' || j.blocked === 'mac')
  const heavyWaits = waiting.some(j => j.heavy)
  const you = (s.agents || []).filter(a => a.waiting && (a.waiting.kind === 'permission' || a.waiting.kind === 'input'))
  const left = []
  for (const a of s.agents || []) for (const x of a.idleLeft || []) left.push(qLeft(a, x))
  for (const j of H.leftBehind || []) left.push(qLeftBehind(j))
  const lo = (s.processes || {}).leftovers || {}
  if (lo.spinningCount) left.push(qRow({ kind: 'other', icon: 'leftover', name: lo.spinningCount + ' spinning', value: '', note: ['Spinning', 'a full core for over 10m'], nicon: 'leftover', tip: rows('Spinning processes', [['count', String(lo.spinningCount)], ['CPU', 'a full core'], ['for', 'over 10m', 'w']]) }))
  const groups = [
    qGroup('run', 'running', 'Running', items.map(it => qRun(it, heavyWaits))),
    qGroup('q', 'queue', 'Queued', queued.map(j => qWait(j, s))),
    qGroup('wait', 'stuck', 'Waiting for resources', held.map(j => qHeld(j, s))),
    qGroup('you', 'hand', 'Needs you', you.map(qYou)),
    qGroup('left', 'leftover', 'Leftovers', left),
  ].filter(Boolean)
  box.hidden = !groups.length
  for (const g of groups) box.append(g)
}
function agentOf(session) {
  const ag = ((last && last.agents) || []).find(a => a.session && session && a.session.startsWith(session))
  return ag ? who(ag) : null
}
function qRun({ c, w, p, sub }, heavyWaits) {
  const g = c.headroom, name = c.name || (g && (g.label || g.type)) || '—', cpu = Math.round(c.cpu || 0), age = c.ageS
  const job = g && last && last.headroom ? (last.headroom.running || []).find(j => j.id === g.jobId) : null
  const kind = kindOf(job ? job.type : g && g.type)
  const quiet = job && job.quietSeconds != null
  const f = job && job.usualS ? job.elapsedS / job.usualS : null
  const over = job && job.overdue && !job.usualIsGuess
  const memNow = job && job.peakMB != null ? job.peakMB : c.mb
  const usual = job && job.usualS ? (job.usualIsGuess ? 'guess ' : 'usually ') + short(job.usualS) : null
  const procs = (c.procs || []).map(x => x.name + (x.count > 1 ? ' ×' + x.count : '')).join(' · ')
  let note, nicon
  if (quiet) { note = ['Quiet', 'no output for ' + short(job.quietSeconds), p]; nicon = 'quiet' }
  else if (over || (f != null && f > 1 && !job.usualIsGuess)) { note = ['Past its usual time', usual, p]; nicon = 'over' }
  else if (job && job.heavy) { note = ['Heavy', memNow >= 10 ? gb(memNow) : null, heavyWaits ? 'other heavy jobs wait' : null, p]; nicon = 'heavy' }
  else { note = [null, w ? w + (sub ? ' › ' + sub : '') : null, usual, memNow >= 10 ? mb(memNow) : null, p]; nicon = 'running' }
  return qRow({
    kind, icon: kind, name, fill: f, value: clock(age), nicon, note,
    copy: 'Headroom · task "' + name + '" · running ' + dur(age) + (age != null ? ' (since ' + hm(Date.now() - age * 1000) + ')' : '') + (w ? ' · ' + w : '') + (sub ? ' · subagent "' + sub + '"' : '') + (g && g.jobId != null ? ' · Headroom job ' + g.jobId : ''),
    tip: rows(name, [['agent', w ? w + (sub ? ' › ' + sub : '') : null], ['kind', job ? job.type : null], ['CPU now', cpu + '%'], ['memory', memNow >= 10 ? mb(memNow) : null], ['processes', procs]]),
    vtip: rows('Running', [['started', age != null ? hm(Date.now() - age * 1000) : null], ['running', dur(age)], [job && job.usualIsGuess ? 'guess' : 'usually', job && job.usualS ? dur(job.usualS) : null]]),
  })
}
function qWhy(j) {
  const n = j.need, why = j.why || ''
  if (n) return 'needs ' + mb(n.needMB) + ', room ' + mb(n.roomMB)
  if (/heavy job/.test(why)) { const all = (last && last.headroom && last.headroom.running) || [], r = all.find(x => x.heavy) || all[0]; if (r) return 'after ' + jobName(r) }
  return why
}
function jobName(r) {
  for (const a of (last && last.agents) || []) for (const c of [...(a.commands || []), ...(a.subagents || []).flatMap(x => x.commands || [])]) if (c.headroom && c.headroom.jobId === r.id && c.name) return c.name
  return r.label || r.type
}
function qWait(j, s) {
  const name = j.label || j.type, w = agentOf(j.session)
  return qRow({
    kind: kindOf(j.type), icon: kindOf(j.type), name, dim: true, dots: true, value: j.startsInS == null ? '' : j.startsInS === 0 ? 'now' : short(j.startsInS),
    nicon: 'queue', note: [null, '#' + j.position, qWhy(j), j.project],
    copy: 'Headroom · queued "' + name + '" · #' + j.position + ' · waited ' + dur(j.waitedS) + (w ? ' · ' + w : '') + (j.why ? ' · held: ' + j.why : ''),
    tip: rows(name, [['agent', w], ['kind', j.type], ['place', '#' + j.position + ' of ' + ((s.headroom || {}).waiting || []).length], ['waited', dur(j.waitedS)]]),
    vtip: rows('Starts', [['starts', j.startsInS == null ? 'when it fits' : j.startsInS === 0 ? 'now' : 'in ~' + dur(j.startsInS)]]),
    ntip: j.why ? rows('Why', [['Headroom says', j.why]]) : null,
  })
}
function qHeld(j, s) {
  const name = j.label || j.type, w = agentOf(j.session), n = j.need, why = j.why || '', stuck = j.blocked === 'stuck'
  const holders = ((s.headroom || {}).holders || [])
  let icon = 'stuck', value = '—', note
  if (n && n.resource === 'memory') {
    const free = stuck ? n.afterMB : n.roomMB
    value = '−' + mb(Math.max(0, n.needMB - free))
    note = ['Memory', 'needs ' + gb(n.needMB) + ', ' + gb(Math.max(0, free)) + ' free', ...holders.slice(0, 2).map(h => h.name + ' ' + gb(h.mb))]
  } else if (n && n.resource === 'disk') {
    const free = stuck ? n.afterMB : n.roomMB
    icon = 'disk'
    value = '−' + mb(Math.max(0, n.needMB - free))
    note = ['Disk', 'needs ' + gb(n.needMB) + ', ' + gb(Math.max(0, free)) + ' free']
  } else {
    let m
    if ((m = why.match(/battery (\d+) min left, needs (\d+) \+ (\d+)/))) { icon = 'battery'; value = m[1] + 'm'; note = ['Battery', m[1] + 'm left, needs ' + (+m[2] + +m[3]) + 'm'] }
    else if ((m = why.match(/battery (\d+)%, heavy work held below (\d+)%/))) { icon = 'battery'; value = m[1] + '%'; note = ['Battery', m[1] + '%, heavy jobs wait below ' + m[2] + '%'] }
    else if (/the Mac says stop/.test(why)) note = ['The Mac', ...(s.reasons || []).slice(0, 2)]
    else note = ['Held', why]
  }
  return qRow({
    kind: kindOf(j.type), icon, name, dim: true, value, nicon: icon, note,
    copy: 'Headroom · ' + (stuck ? 'stuck' : 'held') + ' "' + name + '" · #' + j.position + ' · waited ' + dur(j.waitedS) + (w ? ' · ' + w : '') + (why ? ' · held: ' + why : ''),
    tip: rows(name, [['agent', w], ['kind', j.type], ['waited', dur(j.waitedS)], ['folder', j.project]]),
    vtip: n ? rows(n.resource === 'disk' ? 'Disk' : 'Memory', [['needs', mb(n.needMB)], ['room now', mb(n.roomMB)], ['after Headroom jobs', mb(n.afterMB)]].concat(n.resource === 'memory' ? holders.map(h => [h.name, mb(h.mb), 'top']) : [])) : null,
    ntip: why ? rows('Why', [['Headroom says', why]]) : null,
  })
}
function qYou(a) {
  const app = a.kind === 'codex' ? 'Codex' : 'Claude', ask = a.waiting.kind === 'input' ? 'question' : 'prompt'
  return qRow({
    kind: 'other', icon: 'hand', name: who(a), dim: true, value: short(a.waiting.ageS), nicon: 'hand', note: [null, 'Answer the ' + ask + ' in ' + app],
    copy: 'Headroom · session "' + who(a) + '" waits for ' + (ask === 'prompt' ? 'a permission prompt' : 'an answer') + ' for ' + dur(a.waiting.ageS) + ' · pid ' + a.pid + (a.project ? ' · folder ' + a.project : ''),
    tip: rows(who(a), [['waits for', ask === 'prompt' ? 'permission' : 'an answer', 'b'], ['for', dur(a.waiting.ageS)], ['folder', a.project]]),
  })
}
function qLeft(a, x) {
  return qRow({
    kind: 'other', icon: 'leftover', name: x.name + ' (pid ' + x.pid + ')', dim: true, value: short(x.idleS), nicon: 'leftover', note: [null, 'No CPU for ' + short(x.idleS), who(a), 'stop it if not needed'],
    copy: 'Headroom · leftover "' + x.name + '" pid ' + x.pid + ' · no CPU for ' + dur(x.idleS) + ' · ' + who(a) + (a.project ? ' · folder ' + a.project : ''),
    tip: rows(x.name, [['pid', String(x.pid)], ['no CPU for', dur(x.idleS), 'w'], ['memory', x.mb >= 1 ? mb(x.mb) : null], ['processes', x.count > 1 ? String(x.count) : null], ['session', who(a)]]),
  })
}
function qLeftBehind(j) {
  const name = j.label || j.type, n = (j.procs || []).length
  return qRow({
    kind: kindOf(j.type), icon: 'leftover', name, dim: true, value: '+' + n, nicon: 'leftover', note: ['Ended', n + ' process' + (n === 1 ? '' : 'es') + ' still running', j.project],
    copy: 'Headroom · job ' + j.id + ' "' + name + '" ended, ' + n + ' processes still running' + ((j.procs || []).length ? ' · pids ' + j.procs.map(x => x.pid).join(' ') : ''),
    tip: rows(name, [['state', 'ended'], ['still running', n + ' processes', 'w'], ...(j.procs || []).slice(0, 5).map(x => [x.name, String(x.pid), 'top'])]),
  })
}
const LEGEND = [['heavy', 'Heavy job', 'build'], ['queue', 'Queued', 'other'], ['running', 'Running', 'build'], ['more', 'More running', 'other'], ['quiet', 'Running, quiet', 'other'], ['over', 'Past its usual time', 'build'], ['stuck', 'Stuck: no memory', 'other'], ['battery', 'Held for battery', 'other'], ['disk', 'Disk near floor', 'other'], ['hand', 'Waiting for you', 'other'], ['leftover', 'Idle leftover', 'build'], ['build', 'Build', 'build'], ['test', 'Tests', 'test'], ['browser', 'Browser', 'browser'], ['install', 'Install', 'install'], ['bench', 'Bench', 'bench'], ['other', 'Other', 'other']]
function showLegend(tour) {
  const box = clear($('leg')), c = el('div', 'legc'), g = el('div', 'lg')
  LEGEND.forEach(([ic, t, k], i) => {
    const d = el('div')
    const a = (i * 137) % 360 * Math.PI / 180
    d.style.cssText = '--k:var(--' + k + ');--i:' + Math.floor(i / 2) + ';--fx:' + Math.round(Math.cos(a) * 220) + 'px;--fy:' + Math.round(Math.sin(a) * 160) + 'px;--fr:' + (i % 2 ? 40 : -40) + 'deg'
    put(d, svg(ic), el('span', null, t))
    g.append(d)
  })
  c.append(g)
  if (tour) c.append(el('div', 'legcap', 'Hover Headroom any time: every icon is explained under its task.'))
  box.append(c)
  hideTip()
  box.classList.add('on')
  c.classList.toggle('fly', !!tour && !matchMedia('(prefers-reduced-motion: reduce)').matches)
}
function hideLegend() { $('leg').classList.remove('on') }
window.headroomTour = () => showLegend(true)
function renderWork(s) {
  const box = clear($('work')), idle = []
  const head = el('div', 'row sm colhead')
  head.append(el('span', 'cut', ''), put(el('span', 'res', null, rows('CPU', [['unit', '% of one core'], ['running', 'now'], ['finished', 'peak']])), vitalGlyph(1)), put(el('span', 'res', null, rows('Memory', [['running', 'now'], ['finished', 'peak']])), vitalGlyph(0)), put(el('span', 'age', null, rows('Time', [['running', 'so far'], ['finished', 'took']])), icon('clock') || el('span', null, 't')))
  box.append(head)
  let any = false
  for (const a of s.agents || []) {
    const newest = (x, y) => (x.ageS ?? 0) - (y.ageS ?? 0)
    const cmds = []
    const heavy = []
    const subs = (a.subagents || []).slice().sort((x, y) => (x.lastActiveS ?? 0) - (y.lastActiveS ?? 0))
    const recent = (a.recent || []).slice(0, RECENT_SESSION)
    const loops = a.loops && a.loops.count ? a.loops : null
    if (!cmds.length && !heavy.length && !subs.length && !recent.length && !loops && !a.waiting) { idle.push(who(a)); continue }
    any = true
    curWho = who(a)
    const d = el('div', 'agent')
    d.append(put(el('div', 'row', null, null, 'Headroom · session "' + who(a) + '"' + (a.session ? ' · id ' + a.session : '') + ' · pid ' + a.pid + (a.project ? ' · folder ' + a.project : '')), el('span', 'cut name', who(a)),
      ...cols(a.totals && a.totals.cpu >= 1 ? Math.round(a.totals.cpu) + '%' : '', a.totals ? mb(a.totals.mb) : '', a.waiting ? short(a.waitingS) : '', a.waiting ? 'bi' : 'm', a.waiting ? icon('hand.raised.fill', 'bi') : null)))
    const kids = [...cmds.map(c => ({ c })), ...heavy.map(g => ({ c: { ...g, name: g.headroom ? null : g.name + (g.count > 1 ? ' ×' + g.count : ''), ageS: g.oldestS, procs: [{ name: g.name, count: g.count }] } })), ...subs.map(sub => ({ sub })), ...recent.map(x => ({ done: x })), ...(loops ? [{ loops }] : [])]
    kids.forEach((k, i) => {
      const lastKid = i === kids.length - 1
      if (k.c) { d.append(cmdRow(k.c, lastKid ? '└ ' : '├ ')); return }
      if (k.done) { d.append(recentRow(k.done, lastKid ? '└ ' : '├ ')); return }
      if (k.loops) {
        d.append(put(el('div', 'row', null, rows('Wait loops', [['what', 'shell + sleep'], ['count', String(k.loops.count)], ['oldest', dur(k.loops.oldestS), 'w']])), treeEl(lastKid ? '└ ' : '├ '), icon('arrow.triangle.2.circlepath', 'wi'),
          el('span', 'cut wi', k.loops.count + ' wait loop' + (k.loops.count === 1 ? '' : 's')), ...cols('', '', short(k.loops.oldestS), 'wi')))
        return
      }
      const sub = k.sub, quiet = sub.lastActiveS >= 300 && (sub.commands || []).every(c => c.loop)
      const srow = put(el('div', 'row sub-row' + (openSubs.has(sub.id) ? ' open' : ''), null, null, 'Headroom · subagent "' + (sub.description || '') + '" · id ' + sub.id + ' · ' + curWho),
        treeEl(lastKid ? '└ ' : '├ '), el('span', 'cut sub', sub.description || '—', rows(sub.description || 'Subagent', [['type', sub.agentType], ['model', sub.model], ['effort', sub.effort], ['notes', sub.notesCount ? String(sub.notesCount) : null], ['open', 'click']])), ...cols('', quiet ? 'idle' : '', sub.lastActiveS < 20 ? '●' : short(sub.lastActiveS), quiet ? 'wi' : 'm', null, sub.lastActiveS < 20 ? 'active now' : 'last active ' + short(sub.lastActiveS) + ' ago'))
      if (sub.id) srow.addEventListener('click', () => { openSubs.has(sub.id) ? openSubs.delete(sub.id) : (openSubs.add(sub.id), loadDetail(sub.id)); render(last) })
      d.append(srow)
      const cont = lastKid ? '  ' : '│ '
      if (sub.note && sub.lastActiveS < 300 && !openSubs.has(sub.id)) d.append(put(el('div', 'row note-row'), treeEl(cont + '  '), el('span', 'cut m', sub.note, sub.note)))
      if (openSubs.has(sub.id)) d.append(put(el('div', 'row detail-row'), treeEl(cont + '  '), detailEl(sub.id)))
      const cs = [...(sub.commands || []).filter(c => c.loop).map(c => ({ c })), ...(sub.recent || []).slice(0, RECENT_SUB).map(x => ({ done: x }))]
      cs.forEach((e, j) => {
        const t = (lastKid ? '  ' : '│ ') + (j === cs.length - 1 ? '└ ' : '├ ')
        d.append(e.c ? cmdRow(e.c, t) : recentRow(e.done, t))
      })
    })
    box.append(d)
  }
  if (idle.length) box.append(put(el('div', 'row sm m'), el('span', 'cut', '◌ ' + idle.join(' · '))))
  box.hidden = !any && !idle.length
}

function renderTop(s) {
  const box = clear($('top')), p = s.processes || {}, total = ((s.readings || {}).memory || {}).totalBytes / 2 ** 20 || 8192
  const top = (p.byMemory || []).slice(0, 5)
  box.hidden = !top.length
  box.append(put(el('div', 'row sm m', null, 'Top memory users'), put(el('span', 'k'), vitalGlyph(0), el('span', null, 'mem')), el('span', 'cut', '')))
  for (const x of top) box.append(put(el('div', 'row sm', null, rows(x.name + (x.count > 1 ? ' ×' + x.count : ''), [['memory', mb(x.mb)], ['CPU', Math.round(x.cpu || 0) + '%']])), el('span', 'cut', x.name + (x.count > 1 ? ' ×' + x.count : '')), mini(x.mb / total), el('span', 'num m res', mb(x.mb))))
}

function renderToday(s) {
  const box = clear($('today')), t = s.today
  box.hidden = !t || !t.runs
  if (box.hidden) return
  const r = put(el('div', 'row sm m', null, rows('Headroom today', [['runs', String(t.runs)], ['waited', dur(t.waitedS)], ['failed', String(t.failed || 0), t.failed ? 'b' : ''], ['temp kept', mb(t.tmpKeptMB)]])),
    icon('clock.arrow.circlepath'), el('span', 'num', t.runs + ' runs'), put(el('span', 'num'), icon('hourglass'), el('span', null, ' ' + dur(t.waitedS))), t.failed ? el('span', 'num bi', '✕ ' + t.failed) : null)
  box.append(r)
  const runs = (s.last || []).slice(0, 10), longest = Math.max(1, ...runs.map(x => x.tookS || 0))
  const list = el('div', 'hist')
  for (const x of runs) {
    const failed = x.status !== 'done' || x.exitCode !== 0
    const ago = x.endedAt ? (Date.parse(s.at) - Date.parse(x.endedAt)) / 1000 : null
    const b = el('span', 'bar2'), i = el('i', failed ? 'b' : '')
    i.style.width = Math.max(3, (x.tookS || 0) / longest * 100) + '%'
    b.append(i)
    list.append(put(el('div', 'row sm', null, rows(x.label || x.type, [['result', failed ? (x.instantFail ? 'failed at once' : 'failed') : 'done', failed ? 'b' : 'g'], ['took', dur(x.tookS)], ['usually', x.usualS ? dur(x.usualS) + (x.usualIsGuess ? ' (guess)' : '') : null], ['peak memory', x.peakMB != null ? mb(x.peakMB) : null], ['kind', x.type], ['folder', x.project], ['ended', ago != null ? dur(ago) + ' ago' : null]]), 'Headroom · run #' + x.id + ' "' + (x.label || x.type) + '" · ' + x.type + ' in ' + x.project + ' · ' + (failed ? 'failed' : 'done') + ' · took ' + dur(x.tookS) + ' · see: headroom last'),
      icon(TYPE_ICON[x.type] || 'terminal', failed ? 'bi' : 'm'), el('span', 'cut' + (failed ? ' bi' : ''), (failed ? '✕ ' : '') + (x.label || x.type + ' · ' + x.project)), b, el('span', 'num m age', short(x.tookS))))
  }
  box.append(list)
}

let last = null, lastOk = 0
function render(s) {
  freshTick = s.at !== prevAt
  prevAt = s.at
  last = s
  const bat = (s.readings || {}).battery
  document.documentElement.classList.toggle('still', !!(bat && bat.present && bat.state === 'discharging' && bat.percent < 10))
  renderMac(s)
  renderNotes(s)
  renderQueue(s)
  renderWork(s)
  renderTop(s)
  renderToday(s)
}
async function tick() {
  try {
    const r = await fetch('/api/state', { cache: 'no-store' })
    if (!r.ok) throw new Error(r.status)
    const s = await r.json()
    lastOk = Date.now()
    document.body.classList.remove('off')
    render(s)
    for (const id of openSubs) loadDetail(id)
  } catch {
    document.body.classList.add('off')
  }
}
let timer = null
function schedule() {
  clearInterval(timer)
  if (document.visibilityState === 'visible') { tick(); timer = setInterval(tick, 4000) }
}
const tipEl = el('div', 'tip')
document.body.append(tipEl)
let tipFor = null, tipTimer = null, tipWarmUntil = 0
function fillTip(raw) {
  while (tipEl.firstChild) tipEl.firstChild.remove()
  if (raw[0] === '{') {
    const d = JSON.parse(raw)
    if (d.t) tipEl.append(el('div', 'tt', d.t))
    const g = el('div', 'tg')
    for (const [k, v, c] of d.r) { if (c === 'sep') { g.append(el('span', 'tsep')); continue } g.append(el('span', 'tk' + (c === 'top' ? ' tn' : ''), k), el('span', 'tv' + (c ? ' ' + c : ''), v)) }
    tipEl.append(g)
  } else tipEl.append(el('div', 'tt', raw))
}
function placeTip(t, px) {
  const r = t.getBoundingClientRect(), w = tipEl.offsetWidth, h = tipEl.offsetHeight
  const ax = r.width > 120 ? px : r.left + r.width / 2
  tipEl.style.left = Math.max(4, Math.min(innerWidth - w - 4, ax - w / 2)) + 'px'
  const above = r.top - h - 6 >= 4
  tipEl.style.top = (above ? r.top - h - 6 : r.bottom + 6) + 'px'
  tipEl.style.transformOrigin = Math.max(0, Math.min(w, ax - parseFloat(tipEl.style.left))) + 'px ' + (above ? '100%' : '0')
}
function hideTip() {
  clearTimeout(tipTimer)
  if (tipEl.style.display === 'block') tipWarmUntil = Date.now() + 600
  tipEl.style.display = 'none'
  tipEl.classList.remove('on')
  tipFor = null
}
document.addEventListener('mouseover', e => {
  const t = e.target.closest && e.target.closest('[data-tip]')
  if (t === tipFor) return
  if (!t) { hideTip(); return }
  hideTip()
  tipFor = t
  const px = e.clientX
  const show = () => { if (tipFor !== t) return; fillTip(t.dataset.tip); tipEl.style.display = 'block'; placeTip(t, px); if (!matchMedia('(prefers-reduced-motion: reduce)').matches && !document.documentElement.classList.contains('still') && tipEl.animate) tipEl.animate([{ opacity: 0, transform: 'scale(0.4)' }, { opacity: 1, transform: 'scale(1)' }], { duration: 200, easing: 'cubic-bezier(.2,.9,.3,1.2)' }) }
  if (Date.now() < tipWarmUntil) show(); else tipTimer = setTimeout(show, 250)
})
document.addEventListener('mouseleave', () => { tipEl.style.display = 'none' })
const onScroll = () => { const m = $('mac'); $('mini').classList.toggle('on', m && m.getBoundingClientRect().bottom < 0) }
let sbarTimer = null
const sbarDraw = () => {
  const b = $('sbar'), H = document.documentElement.scrollHeight, h = innerHeight
  if (H <= h + 1) { b.classList.remove('on'); return }
  const len = Math.max(24, h * h / H)
  b.style.height = len + 'px'
  b.style.transform = 'translateY(' + (scrollY / (H - h)) * (h - len) + 'px)'
}
addEventListener('scroll', () => {
  onScroll()
  sbarDraw()
  const b = $('sbar')
  b.classList.add('on')
  clearTimeout(sbarTimer)
  sbarTimer = setTimeout(() => b.classList.remove('on'), 700)
}, { passive: true })
const toast = el('div', 'toast')
document.body.append(toast)
let toastTimer = null
function copyText(t) {
  const a = document.createElement('textarea')
  a.value = t
  a.style.position = 'fixed'
  a.style.opacity = '0'
  document.body.append(a)
  a.select()
  let ok = false
  try { ok = document.execCommand('copy') } catch {}
  a.remove()
  if (!ok && navigator.clipboard) navigator.clipboard.writeText(t).catch(() => {})
}
document.addEventListener('click', e => {
  const t = e.target.closest && e.target.closest('[data-copy]')
  if (!t) return
  copyText(t.dataset.copy)
  hideTip()
  tipWarmUntil = 0
  toast.textContent = 'Copied'
  toast.style.left = Math.min(innerWidth - 60, e.clientX + 10) + 'px'
  toast.style.top = Math.max(2, e.clientY - 26) + 'px'
  toast.classList.remove('on')
  void toast.offsetWidth
  toast.classList.add('on')
  clearTimeout(toastTimer)
  toastTimer = setTimeout(() => toast.classList.remove('on'), 900)
})
document.addEventListener('visibilitychange', schedule)
$('leg').addEventListener('click', e => { e.stopPropagation(); hideLegend() })
document.addEventListener('keydown', e => { if (e.key === 'Escape') hideLegend() })
try { if (!window.headroomIcons && !window.gateIcons && !localStorage.getItem('headroom.tour')) { localStorage.setItem('headroom.tour', '1'); headroomTour() } } catch {}
if (document.visibilityState !== 'visible') tick()
schedule()
</script>
</body>
</html>

"""##
}

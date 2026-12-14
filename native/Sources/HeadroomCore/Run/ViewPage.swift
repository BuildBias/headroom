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
  --font: -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif;
}
@media (prefers-color-scheme: dark) {
  :root {
    --bg: #151517; --surface: #1e1e21; --ink: #ededf0; --ink-2: #b6b6bc; --muted: #85858d; --line: #2d2d31;
    --track: #2a2a2e; --fill: #6f6f77; --tip-bg: #000000; --ok-ink: #4ac26b; --warn: #f3b44a; --warn-ink: #f3b44a; --bad: #ff6b61; --bad-ink: #ff8a80; --run: #ffd60a; --run-dim: #8a7a2a; --on-run: #1d1a00; --q: #6aa8ff; --run-fill: color-mix(in srgb, #ffd60a 24%, #2a2a2e); --quiet-fill: color-mix(in srgb, #ffd60a 9%, #2a2a2e); --bad-fill: color-mix(in srgb, #ff6b61 13%, #1e1e21);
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
.qlist { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, max-content) minmax(3.5rem, max-content); gap: 0.25rem 0; padding: 0.25rem 0; }
.qi { position: relative; height: 1.625rem; border-radius: 0.8125rem; background: var(--track); overflow: hidden; grid-column: 1 / -1; display: grid; grid-template-columns: subgrid; column-gap: 0.75rem; align-items: center; padding: 0 0.75rem; }
.qi > span { position: relative; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.qi > .qf { position: absolute; inset: 0 auto 0 0; overflow: visible; background: var(--run-fill); transition: width 1s linear; }
.qf::after { content: ''; position: absolute; right: 0; top: 0; bottom: 0; width: 2px; background: var(--run); animation: alive 2s ease-in-out infinite; }
@keyframes alive { 50% { opacity: 0.3; } }
.qi[data-copy]:hover { box-shadow: inset 0 0 0 1px var(--fill); }
.qn { font-weight: 600; }
.qy { font-size: 0.6875rem; color: var(--muted); max-width: 10rem; }
.qs { grid-column: 1 / -1; padding: 0 0.75rem 0.125rem; margin-top: -0.125rem; font-size: 0.6875rem; color: var(--muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.qs b { font-weight: 600; color: var(--ink-2); }
.qv { text-align: right; font-weight: 600; }
.qi.quiet .qf { background: var(--quiet-fill); }
.qi.quiet .qf::after { animation: none; opacity: 0.4; }
.qi.quiet .qn { font-weight: 500; }
.qi.wait, .qi.mac { background: none; box-shadow: inset 0 0 0 1px var(--line); }
.qi.wait .qn, .qi.mac .qn { font-weight: 500; }
.qi.wait .qv { color: var(--q); }
.qi.mac .qn, .qi.mac .qv { color: var(--muted); font-weight: 500; }
.qi.stuck { background: var(--bad-fill); box-shadow: none; }
.qi.stuck .qn, .qi.stuck .qv { color: var(--bad-ink); }
.qdots { display: inline-flex; gap: 2px; margin-right: 0.25rem; vertical-align: 0.15em; }
.qdots i { width: 3px; height: 3px; border-radius: 50%; background: var(--q); animation: qwait 1.2s ease-in-out infinite; }
.qdots i:nth-child(2) { animation-delay: 0.2s; } .qdots i:nth-child(3) { animation-delay: 0.4s; }
@keyframes qwait { 0%, 60%, 100% { opacity: 0.25; } 30% { opacity: 1; } }
.qmeta { padding-top: 0; background: none !important; }
.stripe { position: relative; flex: none; width: 4rem; height: 0.375rem; border-radius: 0.1875rem; background: var(--track); overflow: hidden; }
.stripe i { position: absolute; left: 0; top: 0; bottom: 0; overflow: hidden; border-radius: inherit; background: var(--run); }
.stripe.over i { background: var(--warn); }
.stripe i::before { content: ''; position: absolute; top: 0; bottom: 0; left: -1rem; right: -1rem; background: repeating-linear-gradient(-45deg, rgba(0,0,0,0.16) 0 0.25rem, transparent 0.25rem 0.5rem); animation: stripes 0.7s linear infinite; }
.stripe.indef i { background: var(--run-dim); }
.qi.quiet .stripe i { background: var(--run-dim); }
.qi.quiet .stripe i::before { animation: none; }
@keyframes stripes { to { transform: translateX(0.7071rem); } }
.row.run .cmd { font-weight: 600; }
.live2 { background: none !important; padding-top: 0; gap: 0.375rem; }
.spark { display: inline-flex; align-items: flex-end; gap: 1px; height: 0.875rem; width: 4.5rem; flex: none; }
.spark i { flex: 1; background: var(--fill); border-radius: 1px 1px 0 0; }
.prog { display: inline-flex; align-items: center; gap: 0.25rem; flex: none; }
.pbar { width: 3rem; height: 0.3125rem; background: var(--track); border-radius: 0.15rem; overflow: hidden; }
.pbar i { display: block; height: 100%; background: var(--ink-2); }
.pbar i.over { background: var(--warn); }
@media (prefers-reduced-motion: reduce) { .run .ic, .queued .ic, .stripe i::before, .qf::after, .qdots i { animation: none; } .qi > .qf { transition: none; } }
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
@container (min-width: 44rem) { main { max-width: 64rem; grid-template-columns: 1fr 1fr; align-items: start; } #mac, #needs { grid-column: 1 / -1; } }
</style>
</head>
<body>
<div id="mini"></div>
<div id="sbar"></div>
<main>
<section id="mac"></section>
<section id="needs" hidden></section>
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
  box.append(g)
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

function flag(lv, name, val, title) {
  return put(el('div', 'row', null, title), el('span', 'dot ' + lv), el('span', 'cut', name), el('span', 'num ' + (lv === 'b' ? 'bi' : 'wi'), val))
}

function renderNeeds(s) {
  const box = clear($('needs')), list = []
  const lo = (s.processes || {}).leftovers || {}
  if (lo.spinningCount) list.push(flag('w', 'spinning', String(lo.spinningCount), rows('Spinning processes', [['count', String(lo.spinningCount)], ['CPU', 'a full core'], ['for', 'over 10m', 'w']])))
  for (const j of (s.headroom || {}).running || []) if (j.overdue && !j.usualIsGuess) list.push(flag('w', j.label || j.type, dur(j.elapsedS) + '/' + dur(j.usualS), rows(j.label || j.type, [['running', dur(j.elapsedS), 'w'], ['usually', dur(j.usualS)]])))
  for (const j of (s.headroom || {}).leftBehind || []) list.push(flag('w', j.label || j.type, '+' + (j.procs || []).length + ' left', rows(j.label || j.type, [['state', 'ended'], ['still running', (j.procs || []).length + ' processes', 'w']])))
  box.hidden = !list.length
  for (const r of list) box.append(r)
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

function renderQueue(s) {
  const box = clear($('queue')), items = []
  for (const a of s.agents || []) {
    const w = who(a)
    for (const c of a.commands || []) if (!c.loop && !(c.headroom && c.headroom.state === 'waiting') && !c.agentId) items.push({ c, w, p: a.project })
    for (const g of a.groups || []) if (g.headroom && g.headroom.state !== 'waiting') items.push({ c: { ...g, name: null, ageS: g.oldestS, procs: [{ name: g.name, count: g.count }] }, w, p: a.project })
    for (const sub of a.subagents || []) for (const c of sub.commands || []) if (!c.loop && !(c.headroom && c.headroom.state === 'waiting')) items.push({ c, w, p: a.project, sub: sub.description })
  }
  items.sort((x, y) => (y.c.ageS ?? 0) - (x.c.ageS ?? 0))
  const waiting = ((s.headroom || {}).waiting || []).slice().sort((x, y) => x.position - y.position)
  box.hidden = !items.length && !waiting.length
  if (box.hidden) return
  const list = el('div', 'qlist')
  for (const it of items) list.append(...qRun(it))
  for (const j of waiting) {
    const ag = (s.agents || []).find(a => a.session && j.session && a.session.startsWith(j.session))
    list.append(...qWait(j, ag ? who(ag) : null))
  }
  box.append(list)
}
function clock(s) {
  if (s == null || !isFinite(s)) return ''
  s = Math.max(0, Math.round(s))
  const two = n => String(n).padStart(2, '0')
  return (s >= 3600 ? Math.floor(s / 3600) + ':' + two(Math.floor(s / 60) % 60) : two(Math.floor(s / 60))) + ':' + two(s % 60)
}
function qSub(project, w, more) {
  const d = el('div', 'qs')
  if (project) d.append(el('b', null, project))
  const rest = [w, ...more].filter(Boolean).join(' · ')
  if (rest) d.append(document.createTextNode((project ? ' · ' : '') + rest))
  return d
}
function qRun({ c, w, p, sub }) {
  const g = c.headroom, name = c.name || (g && (g.label || g.type)) || '—', cpu = Math.round(c.cpu || 0), age = c.ageS
  const job = g && last && last.headroom ? (last.headroom.running || []).find(j => j.id === g.jobId) : null
  const quiet = job && job.quietSeconds != null
  const f = job && job.usualS ? job.elapsedS / job.usualS : null
  const procs = (c.procs || []).map(p => p.name + (p.count > 1 ? ' ×' + p.count : '')).join(' · ')
  const item = el('div', 'qi run' + (quiet ? ' quiet' : ''), null, null, 'Headroom · task "' + name + '" · running ' + dur(age) + (age != null ? ' (since ' + hm(Date.now() - age * 1000) + ')' : '') + ' · ' + w + (sub ? ' · subagent "' + sub + '"' : '') + (g && g.jobId ? ' · Headroom job ' + g.jobId : ''))
  if (f != null) { const fill = el('span', 'qf'); fill.style.width = Math.min(100, f * 100) + '%'; item.append(fill) }
  item.append(
    el('span', 'qn', name, rows(name, [['agent', w + (sub ? ' › ' + sub : '')], ['CPU now', cpu + '%'], ['processes', procs]])),
    el('span', 'qy num', quiet ? 'no output ' + short(job.quietSeconds) : c.mb >= 10 ? mb(c.mb) : '', quiet ? rows('Quiet', [['no output for', dur(job.quietSeconds)]]) : rows('Memory now', [['memory', mb(c.mb)], ['CPU', cpu + '%']])),
    el('span', 'qv num', clock(age), rows('Running', [['started', age != null ? hm(Date.now() - age * 1000) : null], ['running', dur(age)], [job && job.usualIsGuess ? 'guess' : 'usually', job && job.usualS ? dur(job.usualS) : null]])))
  const usual = job && job.usualS ? (job.usualIsGuess ? 'guess ' : 'usually ') + short(job.usualS) : null
  return [item, qSub(p, w, [cpu >= 1 ? cpu + '% CPU' : null, usual])]
}
function qWhy(j) {
  const n = j.need, why = j.why || ''
  if (j.blocked === 'stuck') {
    const h = ((last && last.headroom && last.headroom.holders) || [])[0]
    return h ? 'held by ' + h.name + ' ' + mb(h.mb) : n ? 'needs ' + mb(n.needMB) + ', room ' + mb(n.afterMB) : why
  }
  let m = why.match(/battery (\d+) min left, needs (\d+) \+ (\d+)/)
  if (m) return 'battery ' + m[1] + 'm, needs ' + (+m[2] + +m[3]) + 'm'
  if ((m = why.match(/battery (\d+)%, heavy work held below (\d+)%/))) return 'battery ' + m[1] + '%, below ' + m[2] + '%'
  if (n) return 'needs ' + mb(n.needMB) + ', room ' + mb(n.roomMB)
  if (/heavy job/.test(why)) { const all = (last && last.headroom && last.headroom.running) || [], r = all.find(x => x.heavy) || all[0]; if (r) return 'after ' + jobName(r) }
  return why
}
function jobName(r) {
  for (const a of (last && last.agents) || []) for (const c of [...(a.commands || []), ...(a.subagents || []).flatMap(x => x.commands || [])]) if (c.headroom && c.headroom.jobId === r.id && c.name) return c.name
  return r.label || r.type
}
function qWait(j, w) {
  const name = j.label || j.type, stuck = j.blocked === 'stuck', mac = j.blocked === 'mac', n = j.need || null
  const item = el('div', 'qi wait' + (stuck ? ' stuck' : mac ? ' mac' : ''), null, null, 'Headroom · ' + (stuck ? 'stuck' : 'queued') + ' "' + name + '" · #' + j.position + ' · waited ' + dur(j.waitedS) + ' · ' + w + (j.why ? ' · held: ' + j.why : ''))
  const holders = stuck ? ((last && last.headroom && last.headroom.holders) || []).map(h => [h.name, mb(h.mb)]) : []
  const tip = rows(stuck ? 'Stuck' : mac ? 'Held by the Mac' : 'Queued', [['agent', w], ['place', '#' + j.position], ['waited', dur(j.waitedS)]].concat(n ? [['needs', mb(n.needMB)], ['room now', mb(n.roomMB)], ['after Headroom jobs', mb(n.afterMB)]] : []).concat(holders))
  let val
  if (stuck) val = el('span', 'qv num', n ? '−' + mb(Math.max(0, n.needMB - n.afterMB)) : '—', tip)
  else if (mac) val = el('span', 'qv num', '—', tip)
  else {
    val = el('span', 'qv num', null, tip)
    const d = el('span', 'qdots')
    d.append(el('i'), el('i'), el('i'))
    val.append(d, document.createTextNode(j.startsInS == null ? '' : j.startsInS === 0 ? 'now' : short(j.startsInS)))
  }
  item.append(el('span', 'qn', name, rows(name, [['agent', w], ['type', j.type]])), el('span', 'qy', qWhy(j), j.why ? rows('Why', [['Headroom says', j.why]]) : null), val)
  const others = stuck ? ((last && last.headroom && last.headroom.holders) || []).slice(1).map(h => h.name + ' ' + mb(h.mb)) : []
  return [item, qSub(j.project, w, ['#' + j.position, 'waited ' + short(j.waitedS), ...others])]
}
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
  renderMac(s)
  renderNeeds(s)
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
  const show = () => { if (tipFor !== t) return; fillTip(t.dataset.tip); tipEl.style.display = 'block'; placeTip(t, px); if (!matchMedia('(prefers-reduced-motion: reduce)').matches && tipEl.animate) tipEl.animate([{ opacity: 0, transform: 'scale(0.4)' }, { opacity: 1, transform: 'scale(1)' }], { duration: 200, easing: 'cubic-bezier(.2,.9,.3,1.2)' }) }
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
if (document.visibilityState !== 'visible') tick()
schedule()
</script>
</body>
</html>

"""##
}

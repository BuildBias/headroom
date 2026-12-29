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
  --build: oklch(0.58 0.17 60); --test: oklch(0.55 0.14 120); --install: oklch(0.55 0.13 165); --browser: oklch(0.55 0.13 240); --bench: oklch(0.55 0.15 300); --other: #333336; --red: var(--bad-ink); --server: var(--ok-ink);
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
section { background: var(--surface); border: 1px solid var(--line); border-radius: 0.5rem; padding: 0.25rem 0.375rem; min-width: 0; container-type: inline-size; --cw: 4rem; --tw: 2.25rem; --gap: 0.375rem; --ind: 0.75rem; }
section[hidden] { display: none; }
.num { font-variant-numeric: tabular-nums; white-space: nowrap; }
.m { color: var(--muted); }
.cut { overflow: hidden; text-overflow: ellipsis; white-space: nowrap; min-width: 0; flex: 1; }
.row { display: flex; align-items: center; gap: var(--gap, 0.375rem); padding: 0.125rem 0; min-width: 0; min-height: 1.375rem; }
#work .row, #top .row, .hist .row { background: linear-gradient(var(--line), var(--line)) bottom / 100% 1px no-repeat; }
#work > .row:last-child, #work > :last-child .row, #top > .row:last-child, #top > :last-child .row, .hist .row:last-child { background: none; }
.slot { display: grid; grid-template-rows: 1fr; overflow: hidden; }
.slip { min-height: 0; overflow: hidden; }
.tr { display: flex; align-self: stretch; flex: none; margin: -0.125rem 0; }
.tr span { width: var(--ind, 0.75rem); position: relative; }
.tr .v::before, .tr .t::before, .tr .l::before { content: ''; position: absolute; left: 40%; top: 0; bottom: 0; border-left: 1px solid var(--fill); }
.tr .l::before { bottom: 50%; }
.tr .t::after, .tr .l::after { content: ''; position: absolute; left: 40%; right: 0.05rem; top: 50%; border-top: 1px solid var(--fill); }
.dot { width: 0.5rem; height: 0.5rem; border-radius: 50%; flex: none; align-self: center; }
.dot.w { background: var(--warn); } .dot.b { background: var(--bad); }
.wi { color: var(--warn-ink); } .bi { color: var(--bad-ink); }
.big { display: grid; grid-template-columns: repeat(var(--n, 5), minmax(0, 1fr)); gap: 0.375rem; text-align: center; }
.big .vi { display: flex; justify-content: center; height: 0.9375rem; color: var(--muted); }
.big .vi .ic { width: 0.9375rem; height: 0.9375rem; }
.big .wi .vi, .big .bi .vi { color: inherit; }
.big .v { font-size: 0.9375rem; font-weight: 650; white-space: nowrap; margin: 0.0625rem 0 0.25rem; }
.big .u { font-size: 0.75em; font-weight: 600; margin-left: 0.0625rem; }
.bar { position: relative; height: 0.375rem; background: var(--track); border-radius: 0.1875rem; overflow: hidden; margin-top: 0.25rem; }
.bar i { position: absolute; left: 0; top: 0; bottom: 0; background: var(--fill); }
.bar i.w { background: var(--warn); } .bar i.b { background: var(--bad); }
.bar s { position: absolute; top: 0; bottom: 0; width: 2px; background: var(--muted); }
.l1 { padding-left: 0.75rem; } .l2 { padding-left: 1.5rem; }
#queue { padding: 0; overflow: hidden; }
#queue > .slot + .slot > .slip > .qg { border-top: 1px solid var(--line); }
.qh { display: flex; align-items: center; gap: 0.3125rem; padding: 0.3125rem 0.5rem 0.1875rem; font-size: 0.625rem; font-weight: 700; letter-spacing: 0.06em; text-transform: uppercase; color: var(--muted); }
.qh .qc { margin-left: auto; font-variant-numeric: tabular-nums; }
.qh .si { width: 0.6875rem; height: 0.6875rem; }
.qg.run .qh, .qg.left .qh { color: var(--build); } .qg.srv .qh { color: var(--ok-ink); } .qg.srv .qn { font-weight: 500; } .qg.srv .qv { font-weight: 500; color: var(--ink-2); } .qg.q .qh { color: var(--ink-2); } .qg.wait .qh, .qg.you .qh { color: var(--red); }
.si { width: 0.75rem; height: 0.75rem; flex: none; display: block; overflow: visible; }
.qj { position: relative; display: grid; grid-template-columns: 0.875rem minmax(0, 1fr) minmax(3.5rem, auto); column-gap: 0.375rem; align-items: center; height: 1.625rem; padding: 0 0.5rem; }
.qj > * { position: relative; }
.qj > .qf { position: absolute; inset: 0.125rem auto 0.125rem 0; background: color-mix(in oklch, var(--k) 20%, transparent); border-right: 2px solid var(--k); }
.qj > .qf:not(.over) { animation: alive 2s ease-in-out infinite; }
.qj > .qf.over { border-right: 0; background: linear-gradient(90deg, color-mix(in oklch, var(--k) 20%, transparent) calc(var(--u) - 2px), var(--k) 0 var(--u), color-mix(in oklch, var(--k) 32%, transparent) 0); }
@keyframes alive { 50% { border-right-color: transparent; } }
.qj .si { color: var(--k); }
.qn { color: var(--ink); font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.qv { font-weight: 600; font-variant-numeric: tabular-nums; text-align: right; white-space: nowrap; }
.qj.qd .qn { font-weight: 500; }
.qg.you .qv { color: var(--red); }
.qj[data-copy]:hover { background: var(--track); }
.qnote { display: flex; align-items: center; gap: 0.3125rem; padding: 0 0.5rem 0.25rem 1.75rem; margin-top: -0.125rem; font-size: 0.6875rem; color: var(--muted); white-space: nowrap; overflow: hidden; }
.qnote .si { width: 0.6875rem; height: 0.6875rem; color: var(--k); }
.qnote span { overflow: hidden; text-overflow: ellipsis; }
.qnote b { color: var(--ink); font-weight: 600; }
.qdots { display: inline-flex; gap: 2px; margin-right: 0.1875rem; vertical-align: 0.15em; }
.qdots i { width: 3px; height: 3px; border-radius: 50%; background: currentColor; animation: qwait 1.2s ease-in-out infinite; }
.qdots i:nth-child(2) { animation-delay: 0.2s; } .qdots i:nth-child(3) { animation-delay: 0.4s; }
@keyframes qwait { 0%, 60%, 100% { opacity: 0.25; } 30% { opacity: 1; } }
#upd .upd { gap: 0.375rem; }
#upd .upbtn { font: inherit; font-weight: 600; font-size: 0.75rem; padding: 0.125rem 0.625rem; border-radius: 0.375rem; border: 1px solid var(--line); background: var(--track); color: var(--ink); cursor: pointer; }
#upd .upbtn:disabled { cursor: default; color: var(--muted); }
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
@media (prefers-reduced-motion: reduce) { .qj > .qf, .qdots i { animation: none !important; } .fly .lg div, .fly .legcap { animation: none; opacity: 1; transform: none; filter: none; } }
.hist .bar2 { margin-left: 0.25rem; flex: none; width: 3.5rem; height: 0.3125rem; background: var(--track); border-radius: 0.15rem; overflow: hidden; align-self: center; }
.hist .bar2 i { display: block; height: 100%; background: var(--fill); }
.hist .bar2 i.b { background: var(--bad); }
.tree { font-family: ui-monospace, Menlo, monospace; white-space: pre; color: var(--fill); flex: none; }
.sub { font-weight: 550; }
.glyph { width: 1rem; text-align: center; color: var(--muted); flex: none; }
.done-mark { font-size: 0.75rem; }
.ic { display: inline-block; flex: none; width: 1em; height: 1em; background: currentColor; -webkit-mask-size: contain; mask-size: contain; -webkit-mask-repeat: no-repeat; mask-repeat: no-repeat; -webkit-mask-position: center; mask-position: center; vertical-align: -0.125em; }
.row .ic { align-self: center; }
.vg { display: inline-flex; align-items: flex-end; gap: 1px; height: 0.75em; margin-right: 0.3em; vertical-align: -0.05em; }
.vg i { display: block; width: 0.19em; height: 100%; border-radius: 0.05em; background: currentColor; opacity: 0.3; }
.vg i.on { opacity: 1; }
.k { display: flex; align-items: center; }
.sm { font-size: 0.75rem; }
.off main { opacity: 0.5; }
.sub-row, .app-row { cursor: pointer; }
.app-row.open .cut { text-decoration: underline; text-decoration-color: var(--fill); }
.sorter { cursor: pointer; }
.sorter .arrow { margin-left: 0.125rem; }
.appic { width: 1rem; height: 1rem; flex: none; align-self: center; }
.vb { position: relative; flex: none; width: var(--cw); align-self: center; height: 1.125rem; border-radius: 0.1875rem; background: var(--track); overflow: hidden; display: flex; align-items: center; justify-content: flex-end; padding: 0 0.3125rem; font-variant-numeric: tabular-nums; white-space: nowrap; color: var(--ink-2); }
.vb i { position: absolute; left: 0; top: 0; bottom: 0; background: color-mix(in srgb, var(--fill) 55%, var(--track)); }
.vb span { position: relative; }
.vh { flex: none; width: var(--cw); text-align: right; padding-right: 0.3125rem; white-space: nowrap; }
.pid { flex: none; color: var(--muted); font-variant-numeric: tabular-nums; }
.vs { flex: none; width: var(--cw); }
.vt { flex: none; width: var(--tw); display: flex; align-items: center; justify-content: flex-end; gap: 0.125rem; text-align: right; white-space: nowrap; font-variant-numeric: tabular-nums; color: var(--muted); }
.done .vb { color: var(--muted); }
.lead .cut { font-weight: 600; }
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
#mini { position: fixed; top: 0; left: 0; right: 0; z-index: 8; overflow: hidden; display: flex; gap: 0.625rem; justify-content: space-between; padding: 0.25rem 0.5rem; background: var(--surface); border-bottom: 1px solid var(--line); font-size: 0.75rem; transform: translateY(-100%); opacity: 0; transition: transform 140ms ease-out, opacity 140ms ease-out; }
#mini.on { transform: none; opacity: 1; }
[data-copy] { cursor: pointer; }
.toast { position: fixed; z-index: 10; pointer-events: none; padding: 0.125rem 0.5rem; border-radius: 1rem; background: var(--tip-bg); color: var(--ink); border: 1px solid var(--line); box-shadow: 0 2px 8px rgba(0,0,0,0.18); font-size: 0.75rem; font-weight: 600; opacity: 0; transform: translateY(4px); transition: opacity 120ms ease-out, transform 120ms ease-out; }
.toast.on { opacity: 1; transform: none; }
@media (prefers-reduced-motion: reduce) { .toast { transition: none; } }
#mini .mv { display: inline-flex; align-items: center; gap: 0.25rem; font-weight: 600; }
@media (prefers-reduced-motion: reduce) { #mini { transition: none; } }
#work .row:hover, #top .row:hover, .hist .row:hover { background-color: var(--track); }
@container (min-width: 44rem) { main { max-width: 64rem; grid-template-columns: 1fr 1fr; align-items: start; } #mac, #queue { grid-column: 1 / -1; } }
#wel { position: fixed; left: 0; top: 0; width: 100vw; height: 100vh; z-index: 12; display: none; overflow: hidden; background: var(--bg); cursor: default; --led: #bf5a00; --glow: rgba(191, 90, 0, 0.45); }
@media (prefers-color-scheme: dark) { #wel { --led: #ff8a00; --glow: rgba(255, 138, 0, 0.8); } }
#wel.on { display: block; }
html.welon { overflow: hidden; }
.dots { -webkit-mask: radial-gradient(circle, #000 70%, transparent 72%) 0 0 / 2px 2px; mask: radial-gradient(circle, #000 70%, transparent 72%) 0 0 / 2px 2px; }
.wt { position: absolute; left: 0; right: 0; top: 44px; text-align: center; font: 800 min(30px, 8.8vw)/1.1 ui-monospace, "SF Mono", Menlo, monospace; letter-spacing: 0.06em; color: var(--led); text-shadow: 0 0 8px var(--glow); white-space: nowrap; animation: wfade 0.6s ease-out both; }
@keyframes wfade { from { opacity: 0; transform: translateY(6px); } }
.wh { position: absolute; top: 4px; z-index: 2; display: flex; align-items: center; gap: 4px; font-size: 0.875rem; font-weight: 600; color: var(--ink); white-space: nowrap; opacity: 0; transition: opacity 0.5s; }
.wh.on { opacity: 1; }
.wh.rev { flex-direction: row-reverse; }
.wh svg { width: 22px; height: 34px; flex: none; animation: wnudge 1s ease-in-out infinite; }
@keyframes wnudge { 50% { transform: translateY(-4px); } }
.wst { position: absolute; width: 340px; height: 480px; overflow: hidden; transform-origin: 0 0; }
.wbelt { position: absolute; background-color: var(--bg); }
.wbelt.h { border-top: 1.5px solid var(--fill); border-bottom: 1.5px solid var(--fill); background-image: repeating-linear-gradient(90deg, color-mix(in srgb, var(--fill) 50%, transparent) 0 1.5px, transparent 1.5px 12px); }
.wbelt.v { border-left: 1.5px solid var(--fill); border-right: 1.5px solid var(--fill); background-image: repeating-linear-gradient(0deg, color-mix(in srgb, var(--fill) 50%, transparent) 0 1.5px, transparent 1.5px 12px); }
.wscan { position: absolute; border: 2px solid var(--ink-2); border-radius: 16px; background: color-mix(in srgb, var(--bg) 50%, transparent); z-index: 3; overflow: hidden; }
.wscan::before, .wscan::after { content: ''; position: absolute; top: 6px; bottom: 6px; width: 0; border-left: 2px dashed var(--ink-2); }
.wscan::before { left: 4px; } .wscan::after { right: 4px; }
.wbeam { position: absolute; top: 4px; bottom: 4px; left: 12px; width: 2px; border-radius: 1px; background: var(--led); box-shadow: 0 0 6px var(--led); animation: wbeam 1.1s ease-in-out infinite alternate; }
@keyframes wbeam { from { left: 12px; } to { left: calc(100% - 14px); } }
.wpad { position: absolute; width: 50px; height: 5px; border-radius: 2.5px; background: var(--ink-2); z-index: 1; transition: transform 0.22s cubic-bezier(.3, 0, .2, 1); }
.wpad::after { content: ''; position: absolute; left: 50%; top: 50%; width: 9px; height: 9px; margin: -4.5px; border-radius: 50%; background: var(--ink-2); }
.wgate { position: absolute; width: 5px; height: 44px; border-radius: 2.5px; background: repeating-linear-gradient(#ff8a00 0 6px, #141414 6px 12px); z-index: 3; transform-origin: 50% 0; transition: transform 0.3s cubic-bezier(.3, 0, .2, 1); }
.wgate.open { transform: scaleY(0.08); }
.wqd { position: absolute; z-index: 1; display: flex; gap: 6px; opacity: 0; transition: opacity 0.4s; }
.wqd.on { opacity: 1; }
.wqd i { width: 6px; height: 6px; border-radius: 50%; background: var(--muted); animation: qwait 1.2s ease-in-out infinite; }
.wqd i:nth-child(2) { animation-delay: 0.2s; } .wqd i:nth-child(3) { animation-delay: 0.4s; }
.wtk { position: absolute; left: 0; top: 0; border-radius: 30%; color: var(--fill); z-index: 2; will-change: transform; transition: opacity 0.4s, color 0.35s; }
.wtk .wface { position: absolute; inset: 0; border-radius: 30%; overflow: hidden; }
.wtk .wbase { position: absolute; inset: 0; background: currentColor; opacity: 0.55; transition: opacity 0.4s; }
.wtk .wfill { position: absolute; left: 0; right: 0; bottom: 0; height: 0; background: currentColor; }
.wtk svg { position: absolute; left: 22%; top: 22%; width: 56%; height: 56%; color: var(--bg); opacity: 0; transition: opacity 0.35s, color 0.4s; }
.wtk.seen .wbase, .wtk.done .wbase { opacity: 1; }
.wtk.seen svg { opacity: 1; }
.wtk.work .wbase { opacity: 0.3; }
.wtk.work svg { color: var(--ink); }
.wtk.work .wface { animation: walive 1.6s ease-in-out infinite; }
@keyframes walive { 50% { filter: brightness(1.25); } }
.wtk.done svg { color: var(--bg); }
.wtk.wait { opacity: 0.45; }
#wel.calm *, #wel.calm { animation: none !important; transition: none !important; }
@media (prefers-reduced-motion: reduce) { #wel *, #wel { animation: none !important; transition: none !important; } }
@container (max-width: 20rem) { .row { --cw: 3.25rem; --gap: 0.25rem; --ind: 0.625rem; } .vb { padding: 0 0.1875rem; } .vh { padding-right: 0.1875rem; } }
@container (max-width: 17rem) { .pid { display: none; } }
@container (max-width: 13rem) { .row { --cw: 2.875rem; --tw: 0; } .vt { display: none; } .vb, .vh { font-size: 0.6875rem; } }
</style>
</head>
<body>
<div id="mini"></div>
<div id="sbar"></div>
<div id="leg"></div>
<div id="wel"></div>
<main>
<section id="upd" hidden></section>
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
const NB = '\u202f'
function mb(m) { return m == null ? '—' : m >= 9.95 * 1024 ? Math.round(m / 1024) + NB + 'GB' : m >= 1000 ? (m / 1024).toFixed(1) + NB + 'GB' : Math.round(m) + NB + 'MB' }
let CORES = navigator.hardwareConcurrency || 8
function core(c, all) { const n = (c || 0) / 100; return (n >= 9.95 ? Math.round(n) : n.toFixed(1)) + (all ? ' of ' + CORES : '') + ' cores' }
function who(a) { return a.title || String(a.pid) }
const TYPE_ICON = { 'test-file': 'testtube.2', 'test-suite': 'testtube.2', 'rust-build': 'hammer', xcode: 'hammer', 'js-build': 'hammer', 'jvm-build': 'hammer', 'image-build': 'hammer', 'browser-sweep': 'safari', bench: 'gauge.with.needle', seed: 'tray.and.arrow.down', install: 'shippingbox', other: 'terminal' }
function icon(name, cls) {
  const png = (window.headroomIcons || {})[name]
  if (!png) return null
  const s = el('span', 'ic' + (cls ? ' ' + cls : ''))
  s.style.webkitMaskImage = s.style.maskImage = 'url("' + png + '")'
  return s
}
const VITAL_ICON = { Memory: 'memorychip', Load: 'gauge.with.needle', 'Disk free': 'internaldrive', GPU: 'square.stack.3d.up', Download: 'arrow.down.circle', Battery: 'battery.50percent' }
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

const helpBtn = el('button', null, '?', 'Legend')
helpBtn.id = 'help'
helpBtn.addEventListener('click', e => { e.stopPropagation(); showLegend(false) })
function renderMac(s) {
  const box = clear($('mac')), r = s.readings || {}, L = (s.limits || {}).light || {}, S = (s.limits || {}).stop || {}
  const g = el('div', 'big'), cells = [], p = s.processes || {}
  const apps = (Array.isArray(p.apps) ? p.apps : p.byMemory || []).slice().sort((a, b) => b.mb - a.mb).slice(0, 2).map(x => [x.name, mb(x.mb), 'top'])
  const m = r.memory
  if (m && m.freePercent != null) {
    const tot = (m.totalBytes || 0) / 2 ** 20, avail = m.availableMB ?? tot * m.freePercent / 100, used = tot ? 1 - avail / tot : 0
    const lv = m.freePercent < (S.memoryFreePercent ?? 10) || m.pressureLevel >= 4 ? 'b' : m.freePercent < (L.memoryFreePercent ?? 25) || m.pressureLevel >= 2 ? 'w' : ''
    cells.push(['Memory', [Math.round(used * 100), '%'], used, lv, m.floorMB && tot ? 1 - m.floorMB / tot : null,
      withTop(rows('Memory', [['Available', mb(avail) + ' of ' + Math.round(tot / 1024) + NB + 'GB'], ['Pressure', m.pressureLevel >= 4 ? 'Critical' : m.pressureLevel >= 2 ? 'Warning' : null, m.pressureLevel >= 4 ? 'b' : 'w'], ['Swap', m.swapUsedMB >= 1 ? mb(m.swapUsedMB) : null]]), apps)])
  }
  const c = r.cpu
  if (c && c.perCore != null) {
    const lv = c.perCore > (L.overbookedPerCore ?? 3) ? 'b' : c.perCore > (L.loadPerCore ?? 1) ? 'w' : '', ld = c.load || []
    cells.push(['Load', [Math.round(c.perCore * 100), '%'], c.perCore / 2, lv, 0.5,
      withTop(rows('Load', [['Cores', c.cores != null ? String(c.cores) : null], ['Last minute', ld[0] != null ? ld[0].toFixed(1) : null], ['Last 15 minutes', ld[2] != null ? ld[2].toFixed(1) : null]]), (p.byCpu || []).slice(0, 1).map(x => [x.name, core(x.cpu), 'top']))])
  }
  const d = r.disk
  if (d && d.freeGB != null && d.totalBytes) {
    const total = d.totalBytes / 1e9, lv = d.freeGB < (S.diskFreeGB ?? 5) ? 'b' : d.freeGB < (L.diskFreeGB ?? 15) ? 'w' : ''
    const fall = diskFall(s)
    cells.push(['Disk free', [d.freeGB.toFixed(0), 'GB'], 1 - d.freeGB / total, lv || (fall ? 'w' : ''), 1 - (L.diskFreeGB ?? 15) / total,
      rows('Disk', [['Size', Math.round(total) + NB + 'GB'], ['Last 10 minutes', fall ? '−' + fall.gb.toFixed(1) + NB + 'GB' : null, 'w'], ['Heavy jobs wait below', (L.diskFreeGB ?? 15) + NB + 'GB']]), null, fall ? 'wi' : ''])
  }
  const gp = r.gpu
  if (gp && gp.utilPercent != null) {
    const u = gp.utilPercent
    cells.push(['GPU', [Math.round(u), '%'], u / 100, u >= 90 ? 'w' : '', null, null, 'gpu'])
  }
  const n = r.network
  if (n && (n.inBps != null || n.outBps != null)) {
    const tot = (n.inBps || 0) + (n.outBps || 0), dn = rate(n.inBps).split(NB)
    cells.push(['Download', [dn[0], dn[1] || ''], Math.min(1, Math.log10(1 + tot / 1e4) / 4), '', null,
      withTop(rows('Network', [['Upload', rate(n.outBps)]]), (p.byNet || []).slice(0, 2).map(x => [x.name + (x.count > 1 ? ' ×' + x.count : ''), rate(x.inBps), 'top'])), 'net'])
  }
  const b = r.battery
  if (b && b.present && b.state === 'discharging' && b.percent != null) {
    const lv = b.percent < (S.batteryPercent ?? 20) || b.minutesRemaining < (S.batteryMinutes ?? 30) ? 'b' : b.minutesRemaining < 2 * (S.batteryMinutes ?? 30) ? 'w' : ''
    cells.push(['Battery', [Math.round(b.percent), '%'], b.percent / 100, lv, null, b.minutesRemaining != null ? rows('Battery', [['Time left', dur(b.minutesRemaining * 60)]]) : null, 'bat'])
  }
  const mini = clear($('mini'))
  g.style.setProperty('--n', cells.length)
  cells.forEach(([k, v, frac, lv, mark, tip, kind, kc], idx) => {
    const glyph = () => kind === 'bat' ? icon('battery.50percent') || el('span', null, '▭') : kind === 'gpu' ? icon('square.stack.3d.up') || el('span', null, '▦') : kind === 'net' ? icon('arrow.up.arrow.down') || el('span', null, '⇅') : vitalGlyph(idx)
    const cell = el('div', lv === 'b' ? 'bi' : lv === 'w' ? 'wi' : '', null, tip || k)
    const vi = put(el('div', 'vi'), icon(VITAL_ICON[k]) || glyph())
    vi.setAttribute('aria-label', k)
    vi.setAttribute('role', 'img')
    put(cell, vi, put(el('div', 'v num'), document.createTextNode(String(v[0])), el('span', 'u', v[1])), bar(frac, lv, mark))
    g.append(cell)
    const mg = glyph()
    mg.setAttribute('aria-label', k)
    mini.append(put(el('span', 'mv' + (lv === 'b' ? ' bi' : lv === 'w' ? ' wi' : ''), null, tip || k), mg, el('span', 'num', v[0] + (v[1] === '%' ? '%' : NB + v[1]))))
  })
  box.append(g, helpBtn)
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
  if (frozen()) { pending = true; return }
  const box = clear($('notes')), list = s.notes || []
  box.hidden = !list.length
  for (const n of list) box.append(put(el('div', 'row', null, rows('Note from ' + (n.session || 'a session'), [['For', n.project || 'Whole Mac'], ['Expires in', n.expiresInS != null ? dur(n.expiresInS) : null]])),
    el('span', 'glyph', '✎'), el('span', 'cut', n.text), el('span', 'num m sm', dur(n.ageS))))
}

function rate(b) { if (b == null) return '—'; return (b < 1024 ? '0' + NB + 'KB' : b < 1048576 ? Math.round(b / 1024) + NB + 'KB' : (b / 1048576).toFixed(b < 10485760 ? 1 : 0) + NB + 'MB') + '/s' }
function withTop(tip, top) {
  if (!top.length) return tip
  const d = JSON.parse(tip)
  d.r.push(['—', '—', 'sep'], ...top.map(([k, v]) => [k, v, 'top']))
  return JSON.stringify(d)
}
function rows(title, list) { return JSON.stringify({ t: title, r: list.filter(x => x && x[1] != null && x[1] !== '') }) }
let curWho = ''
function hm(ms) { const d = new Date(ms); return String(d.getHours()).padStart(2, '0') + ':' + String(d.getMinutes()).padStart(2, '0') }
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
  fetch('/api/subagent?id=' + encodeURIComponent(id), { cache: 'no-store' }).then(r => r.ok ? r.json() : null).then(d => { if (d) { details[id] = d; if (last) dataRender(last) } }).catch(() => {})
}
function detailEl(id) {
  const d = details[id], box = el('div', 'detail')
  if (!d) { box.append(el('div', 'm', '…')); return box }
  if (d.brief) {
    const b = el('div', 'brief' + (openBriefs.has(id) ? ' full' : ''), d.brief)
    b.addEventListener('click', e => { e.stopPropagation(); openBriefs.has(id) ? openBriefs.delete(id) : openBriefs.add(id); render(last) })
    box.append(b)
  }
  const notes = d.notes || []
  for (const n of notes.slice(-6)) box.append(el('div', 'note', n))
  if (d.report) box.append(el('div', 'report', d.report))
  return box
}
function cpuCell(c) { return c >= 1 ? vb(Math.round(c) + '%', c / (CORES * 100)) : el('span', 'vs') }
function memCell(m) { return m >= 10 ? vb(mb(m), m / totalMB) : el('span', 'vs') }
function timeCell(text, cls, lead) { const t = el('span', 'vt' + (cls ? ' ' + cls : '')); if (lead) t.append(lead); t.append(text || ''); return t }
function workRow(key, cls, tip, copy, ...kids) {
  const r = put(el('div', 'row sm' + (cls ? ' ' + cls : ''), null, tip, copy), ...kids)
  r.dataset.key = key
  return r
}
function recentRow(x, tree, key) {
  const name = x.name
  return workRow(key + ':' + x.id, 'done', rows(name, [['Ended', x.endedAt ? hm(x.endedAt) : null], ['Result', x.failed ? 'Failed' : null, 'b'], ['Peak CPU', x.peakCpu >= 1 ? core(x.peakCpu, 1) : null], ['Headroom job', x.headroom && x.headroom.jobId != null ? '#' + x.headroom.jobId : null]]),
    'Headroom · task "' + name + '" · ' + (x.failed ? 'failed' : 'finished') + (x.endedAt ? ' ' + hm(x.endedAt) : '') + ' · took ' + dur(x.tookS) + (x.peakMB != null ? ' · peak ' + Math.round(x.peakCpu || 0) + '% CPU ' + mb(x.peakMB) : '') + ' · ' + curWho + ' · id ' + x.id,
    treeEl(tree), el('span', 'glyph done-mark' + (x.failed ? ' bi' : ' m'), x.failed ? '✕' : '✓'), el('span', 'cut' + (x.failed ? ' bi' : ' m'), name),
    cpuCell(x.peakCpu), memCell(x.peakMB), timeCell(short(x.tookS)))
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
  server: '<rect x="1" y="1.5" width="10" height="4" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.1"/><rect x="1" y="6.5" width="10" height="4" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.1"/><circle cx="3.4" cy="3.5" r=".8" fill="currentColor"/><circle cx="3.4" cy="8.5" r=".8" fill="currentColor"/>',
  database: '<ellipse cx="6" cy="2.7" rx="4.3" ry="1.7" fill="none" stroke="currentColor" stroke-width="1.1"/><path d="M1.7 2.7v6.6c0 .95 1.9 1.7 4.3 1.7s4.3-.75 4.3-1.7V2.7M1.7 6c0 .95 1.9 1.7 4.3 1.7S10.3 6.95 10.3 6" fill="none" stroke="currentColor" stroke-width="1.1"/>',
  up: '<circle cx="6" cy="6" r="3" fill="currentColor"/>',
  running: '<path d="M3 2l7 4-7 4z" fill="currentColor"/>',
}
function svg(name) {
  const w = document.createElement('span')
  w.innerHTML = '<svg class="si" viewBox="0 0 12 12" aria-hidden="true">' + SVG[name] + '</svg>'
  return w.firstChild
}
const KIND = { 'rust-build': 'build', xcode: 'build', 'js-build': 'build', 'jvm-build': 'build', 'image-build': 'build', 'test-file': 'test', 'test-suite': 'test', 'browser-sweep': 'browser', bench: 'bench', install: 'install' }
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
  if (o.key) wrap.dataset.key = o.key
  wrap.style.setProperty('--k', 'var(--' + o.kind + ')')
  const r = el('div', 'qj' + (o.dim ? ' qd' : ''), null, null, o.copy)
  if (o.fill != null) { const f = el('span', 'qf'), at = (n, x) => { n.style.width = Math.min(100, x * 100) + '%'; n.style.setProperty('--u', 100 / Math.max(1, x) + '%'); n.classList.toggle('over', x > 1) }; at(f, o.fill); r.append(f); if (o.grow) live(f, o.grow[0], (n, e) => at(n, e / o.grow[1]), last.now) }
  const v = el('span', 'qv', null, o.vtip)
  if (o.dots) { const d = el('span', 'qdots'); d.append(el('i'), el('i'), el('i')); v.append(d) }
  v.append(live(document.createTextNode(o.value || ''), o.tick, o.fmt && text(o.fmt), o.t))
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
  g.dataset.key = 'g:' + cls
  g.append(put(el('div', 'qh'), svg(icon), el('span', null, title), el('span', 'qc', String(list.length))))
  for (const r of list) g.append(r)
  return g
}
function renderQueue(s) {
  const box = $('queue'), H = s.headroom || {}, items = [], servers = H.servers || [], serving = new Set(servers.map(j => j.id)), seen = new Set(serving)
  const isTask = c => !c.loop && !c.server && !(c.headroom && (c.headroom.state === 'waiting' || serving.has(c.headroom.jobId)))
  for (const a of s.agents || []) {
    const w = who(a)
    for (const c of a.commands || []) if (isTask(c) && !c.agentId) items.push({ c, w, p: a.project })
    for (const g of a.groups || []) if (g.headroom && isTask(g)) items.push({ c: { ...g, name: null, ageS: g.oldestS, procs: [{ name: g.name, count: g.count }] }, w, p: a.project })
    for (const sub of a.subagents || []) for (const c of sub.commands || []) if (isTask(c)) items.push({ c, w, p: a.project, sub: sub.description })
  }
  for (const it of items) if (it.c.headroom && it.c.headroom.jobId != null) seen.add(it.c.headroom.jobId)
  for (const j of H.running || []) if (!seen.has(j.id)) items.push({ c: { name: null, ageS: j.elapsedS, t: s.now, headroom: { jobId: j.id, type: j.type, label: j.label, state: 'running' } }, w: null, p: j.project })
  items.sort((x, y) => (y.c.ageS ?? 0) - (x.c.ageS ?? 0))
  const waiting = (H.waiting || []).slice().sort((x, y) => x.position - y.position)
  const queued = waiting.filter(j => j.blocked !== 'stuck' && j.blocked !== 'mac'), held = waiting.filter(j => j.blocked === 'stuck' || j.blocked === 'mac')
  const heavyWaits = waiting.some(j => j.heavy)
  const you = (s.agents || []).filter(a => a.waiting && (a.waiting.kind === 'permission' || a.waiting.kind === 'input'))
  const left = []
  for (const a of s.agents || []) for (const x of a.idleLeft || []) left.push(qLeft(a, x))
  for (const j of H.leftBehind || []) left.push(qLeftBehind(j))
  const lo = (s.processes || {}).leftovers || {}
  if (lo.spinningCount) left.push(qRow({ key: 'spin', kind: 'other', icon: 'leftover', name: lo.spinningCount + ' spinning', value: lo.oldestS != null ? short(lo.oldestS) : '', note: ['Spinning', lo.cores ? Math.round(lo.cores * 100) + '% CPU' : null], nicon: 'leftover', tip: rows('Spinning processes', [['CPU', lo.cores ? core(lo.cores * 100, 1) : null]]) }))
  const groups = [
    qGroup('run', 'running', 'Running', items.map(it => qRun(it, heavyWaits))),
    qGroup('q', 'queue', 'Queued', queued.map(j => qWait(j, s))),
    qGroup('wait', 'stuck', 'Waiting for resources', held.map(j => qHeld(j, s))),
    qGroup('you', 'hand', 'Needs you', you.map(qYou)),
    qGroup('left', 'leftover', 'Leftovers', left),
    qGroup('srv', 'server', 'Servers', servers.map(qServer)),
  ].filter(Boolean)
  const had = new Map([...box.children].filter(n => n.classList.contains('slot') && !n.dataset.gone).map(n => [n.dataset.key, n.firstChild.firstChild]))
  keyed(box, groups.map(g => {
    const o = had.get(g.dataset.key)
    keyed(o || g, [...g.children], !o)
    return o || g
  }))
  box.hidden = !box.querySelector(':scope > .slot')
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
    key: g && g.jobId != null ? 'j:' + g.jobId : 'c:' + (w || '') + '|' + (sub || '') + '|' + name, kind, icon: kind, name, fill: job && job.usualIsGuess ? null : f, grow: f != null ? [job.elapsedS, job.usualS] : null, value: clock(age), tick: age, t: c.t, fmt: clock, nicon, note,
    copy: 'Headroom · task "' + name + '" · running ' + dur(age) + (age != null ? ' (since ' + hm(Date.now() - age * 1000) + ')' : '') + (w ? ' · ' + w : '') + (sub ? ' · subagent "' + sub + '"' : '') + (g && g.jobId != null ? ' · Headroom job ' + g.jobId : ''),
    tip: rows(name, [['Agent', nicon !== 'running' && w ? w + (sub ? ' › ' + sub : '') : null], ['CPU', cpu >= 1 ? core(cpu, 1) : null], ['Memory', nicon !== 'running' && nicon !== 'heavy' && memNow >= 10 ? mb(memNow) : null], ...(c.procs || []).slice(0, 2).map(x => [x.name, '×' + x.count, 'top'])].filter(x => x[1] != null).slice(0, 4)),
    vtip: age != null ? rows('Running time', [['Started', hm(Date.now() - age * 1000)], [job && job.usualIsGuess ? 'Guessed' : 'Usually', job && job.usualS ? dur(job.usualS) : null], [f > 1 ? 'Over by' : 'Left', f != null && !job.usualIsGuess ? dur(Math.abs(job.usualS - job.elapsedS)) : null, f > 1 ? 'w' : '']]) : null,
  })
}
function qServer(j) {
  const w = agentOf(j.session), ports = j.ports.join(', ')
  return qRow({
    key: 's:' + j.id, kind: 'server', icon: j.db ? 'database' : 'server', name: j.label, value: ':' + j.ports[0], nicon: 'up', note: ['Up ' + short(j.elapsedS), j.mb == null ? null : mb(j.mb), j.project],
    copy: 'Headroom · server "' + j.label + '" · port ' + ports + ' · up ' + dur(j.elapsedS) + (w ? ' · ' + w : '') + (j.project ? ' · folder ' + j.project : ''),
    tip: rows(j.label, [['Agent', w], ['Ports', ports], ['Folder', j.project]]),
  })
}
function needRows(n) {
  if (!n) return []
  return [['Needs', mb(n.needMB)], ['Free', mb(Math.max(0, n.roomMB))], ['Short by', mb(Math.max(0, n.needMB - n.roomMB)), 'w']]
}
function qWhy(j) {
  const n = j.need, why = j.why || ''
  if (n) return 'needs ' + mb(n.needMB) + ', room ' + mb(Math.max(0, n.roomMB))
  if (/heavy job/.test(why)) { const all = ((last && last.headroom && last.headroom.running) || []).filter(x => x.standing !== 'server'), r = all.find(x => x.heavy) || all[0]; if (r) return 'after ' + jobName(r) }
  return why
}
function jobName(r) {
  for (const a of (last && last.agents) || []) for (const c of [...(a.commands || []), ...(a.subagents || []).flatMap(x => x.commands || [])]) if (c.headroom && c.headroom.jobId === r.id && c.name) return c.name
  return r.label || r.type
}
function qWait(j, s) {
  const name = j.label || j.type, w = agentOf(j.session)
  return qRow({
    key: 'j:' + j.id, kind: kindOf(j.type), icon: kindOf(j.type), name, dim: true, dots: true, value: short(j.waitedS), tick: j.waitedS, t: s.now, fmt: short,
    nicon: 'queue', note: [null, '#' + j.position, qWhy(j), j.project],
    copy: 'Headroom · queued "' + name + '" · #' + j.position + ' · waited ' + dur(j.waitedS) + (w ? ' · ' + w : '') + (j.why ? ' · held: ' + j.why : ''),
    tip: rows(name, [['Agent', w], ['Place', j.position + ' of ' + ((s.headroom || {}).waiting || []).length], ['Starts in', j.startsInS ? 'about ' + dur(j.startsInS) : null]]),
    ntip: j.need ? rows('Waits for ' + (j.need.resource === 'disk' ? 'disk' : 'memory'), needRows(j.need)) : j.why ? j.why : null,
  })
}
function qHeld(j, s) {
  const name = j.label || j.type, w = agentOf(j.session), n = j.need, why = j.why || '', stuck = j.blocked === 'stuck'
  const holders = ((s.headroom || {}).holders || [])
  let icon = 'stuck', note
  if (n && n.resource === 'memory') {
    const free = stuck ? n.afterMB : n.roomMB
    note = ['Memory', 'needs ' + gb(n.needMB) + ', ' + gb(Math.max(0, free)) + ' free', ...holders.slice(0, 2).map(h => h.name + ' ' + gb(h.mb))]
  } else if (n && n.resource === 'disk') {
    const free = stuck ? n.afterMB : n.roomMB
    icon = 'disk'
    note = ['Disk', 'needs ' + gb(n.needMB) + ', ' + gb(Math.max(0, free)) + ' free']
  } else {
    let m
    if ((m = why.match(/battery (\d+) min left, needs (\d+) \+ (\d+)/))) { icon = 'battery'; note = ['Battery', m[1] + 'm left, needs ' + (+m[2] + +m[3]) + 'm'] }
    else if ((m = why.match(/battery (\d+)%, heavy work held below (\d+)%/))) { icon = 'battery'; note = ['Battery', m[1] + '%, heavy jobs wait below ' + m[2] + '%'] }
    else if (/the Mac says stop/.test(why)) note = ['The Mac', ...(s.reasons || []).slice(0, 2)]
    else note = ['Held', why]
  }
  return qRow({
    key: 'j:' + j.id, kind: kindOf(j.type), icon, name, dim: true, value: short(j.waitedS), tick: j.waitedS, t: s.now, fmt: short, nicon: icon, note,
    copy: 'Headroom · ' + (stuck ? 'stuck' : 'held') + ' "' + name + '" · #' + j.position + ' · waited ' + dur(j.waitedS) + (w ? ' · ' + w : '') + (why ? ' · held: ' + why : ''),
    tip: rows(name, [['Agent', w], ['Folder', j.project]]),
    ntip: n ? rows((n.resource === 'disk' ? 'Disk' : 'Memory') + ' short', [['Needs', mb(n.needMB)], ['Free', mb(Math.max(0, stuck ? n.afterMB : n.roomMB))], ...(n.resource === 'memory' ? holders.slice(0, 2).map(h => [h.name, mb(h.mb), 'top']) : [])]) : null,
  })
}
function qYou(a) {
  const app = a.kind === 'codex' ? 'Codex' : 'Claude', ask = a.waiting.kind === 'input' ? 'question' : 'prompt'
  return qRow({
    key: 'y:' + a.pid, kind: 'other', icon: 'hand', name: who(a), dim: true, value: short(a.waiting.ageS), tick: a.waiting.ageS, fmt: short, nicon: 'hand', note: [null, 'Answer the ' + ask + ' in ' + app],
    copy: 'Headroom · session "' + who(a) + '" waits for ' + (ask === 'prompt' ? 'a permission prompt' : 'an answer') + ' for ' + dur(a.waiting.ageS) + ' · pid ' + a.pid + (a.project ? ' · folder ' + a.project : ''),
    tip: rows(who(a), [['Folder', a.project], ['Since', hm(Date.now() - a.waiting.ageS * 1000)]]),
  })
}
function qLeft(a, x) {
  return qRow({
    key: 'l:' + x.pid, kind: 'other', icon: 'leftover', name: x.name + ' (pid ' + x.pid + ')', dim: true, value: short(x.idleS), nicon: 'leftover', note: [null, 'No CPU for ' + short(x.idleS), who(a)],
    copy: 'Headroom · leftover "' + x.name + '" pid ' + x.pid + ' · no CPU for ' + dur(x.idleS) + ' · ' + who(a) + (a.project ? ' · folder ' + a.project : ''),
    tip: rows(x.name, [['Memory', x.mb >= 1 ? mb(x.mb) : null], ['Processes', x.count > 1 ? String(x.count) : null], ['Folder', a.project]]),
  })
}
function qLeftBehind(j) {
  const name = j.label || j.type, n = (j.procs || []).length
  return qRow({
    key: 'b:' + j.id, kind: kindOf(j.type), icon: 'leftover', name, dim: true, value: '+' + n, nicon: 'leftover', note: ['Ended', n + ' process' + (n === 1 ? '' : 'es') + ' still running', j.project],
    copy: 'Headroom · job ' + j.id + ' "' + name + '" ended, ' + n + ' processes still running' + ((j.procs || []).length ? ' · pids ' + j.procs.map(x => x.pid).join(' ') : ''),
    tip: rows(name, (j.procs || []).slice(0, 4).map(x => [x.name, 'pid ' + x.pid, 'top'])),
  })
}
const LEGEND = [['heavy', 'Heavy job', 'build'], ['queue', 'Queued', 'other'], ['running', 'Running', 'build'], ['more', 'More running', 'other'], ['quiet', 'Running, quiet', 'other'], ['over', 'Past its usual time', 'build'], ['stuck', 'Stuck: no memory', 'other'], ['battery', 'Held for battery', 'other'], ['disk', 'Disk near floor', 'other'], ['hand', 'Waiting for you', 'other'], ['leftover', 'Idle leftover', 'build'], ['build', 'Build', 'build'], ['test', 'Tests', 'test'], ['browser', 'Browser', 'browser'], ['install', 'Install', 'install'], ['bench', 'Bench', 'bench'], ['other', 'Other', 'other'], ['server', 'Server', 'server'], ['database', 'Database', 'server']]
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
  const box = $('work'), rs = [put(el('div', 'row sm m'), el('span', 'cut', 'Work'), el('span', 'vh', 'CPU'), el('span', 'vh', 'Memory'), el('span', 'vt', 'Time'))]
  let any = false
  for (const a of s.agents || []) {
    const subs = (a.subagents || []).slice().sort((x, y) => (x.lastActiveS ?? 0) - (y.lastActiveS ?? 0))
    const recent = (a.recent || []).filter(x => x.name).slice(0, RECENT_SESSION)
    const loops = a.loops && a.loops.count ? a.loops : null
    if (!subs.length && !recent.length && !loops && !a.waiting) continue
    any = true
    curWho = who(a)
    const sk = 's:' + (a.session || a.pid), t = a.totals || {}
    const wait = a.waiting ? timeCell(short(a.waitingS), 'bi', icon('hand.raised.fill', 'bi')) : timeCell('')
    if (a.waiting) live(wait.lastChild, a.waitingS, text(short))
    rs.push(workRow(sk, 'lead', rows(who(a), [['Folder', a.project], ['Processes', t.procs ? String(t.procs) : null], ['CPU', t.cpu >= 1 ? core(t.cpu, 1) : null], ['Waiting for', a.waiting ? (a.waiting.kind === 'input' ? 'An answer' : 'Permission') : null, 'b']]),
      'Headroom · session "' + who(a) + '"' + (a.session ? ' · id ' + a.session : '') + ' · pid ' + a.pid + (a.project ? ' · folder ' + a.project : ''),
      el('span', 'cut', who(a)), cpuCell(t.cpu), memCell(t.mb), wait))
    const kids = [...subs.map(sub => ({ sub })), ...recent.map(x => ({ done: x })), ...(loops ? [{ loops }] : [])]
    kids.forEach((k, i) => {
      const end = i === kids.length - 1, tr = end ? '└ ' : '├ ', cont = end ? '  ' : '│ '
      if (k.done) { rs.push(recentRow(k.done, tr, sk)); return }
      if (k.loops) {
        rs.push(workRow(sk + ':loops', null, rows('Wait loops', [['Shell', k.loops.shell], ['Oldest started', k.loops.oldestS != null ? hm(Date.now() - k.loops.oldestS * 1000) : null]]), null,
          treeEl(tr), icon('arrow.triangle.2.circlepath', 'wi'), el('span', 'cut wi', k.loops.count + ' wait loop' + (k.loops.count === 1 ? '' : 's')), el('span', 'vs'), memCell(k.loops.mb), timeCell(short(k.loops.oldestS), 'wi')))
        return
      }
      const sub = k.sub, quiet = sub.lastActiveS >= 300 && (sub.commands || []).every(c => c.loop), uk = sk + ':' + sub.id
      const srow = workRow(uk, 'sub-row' + (openSubs.has(sub.id) ? ' open' : ''), rows(sub.description || 'Subagent', [['Type', sub.agentType], ['Model', [sub.model, sub.effort].filter(Boolean).join(' · ') || null], ['Last active', sub.lastActiveS >= 20 ? hm(Date.now() - sub.lastActiveS * 1000) : 'Now']]),
        'Headroom · subagent "' + (sub.description || '') + '" · id ' + sub.id + ' · ' + curWho,
        treeEl(tr), el('span', 'cut sub', sub.description || '—'), el('span', 'vs'), el('span', 'vs'), timeCell(sub.lastActiveS < 20 ? '●' : short(sub.lastActiveS), quiet ? 'wi' : null))
      if (sub.id) srow.addEventListener('click', () => { openSubs.has(sub.id) ? openSubs.delete(sub.id) : (openSubs.add(sub.id), loadDetail(sub.id)); render(last) })
      rs.push(srow)
      if (sub.note && sub.lastActiveS < 300 && !openSubs.has(sub.id)) rs.push(workRow(uk + ':note', 'note-row', null, null, treeEl(cont + '  '), el('span', 'cut m', sub.note)))
      if (openSubs.has(sub.id)) rs.push(workRow(uk + ':detail', 'detail-row', null, null, treeEl(cont + '  '), detailEl(sub.id)))
      const cs = [...(sub.commands || []).filter(c => c.loop).map(c => ({ c })), ...(sub.recent || []).filter(x => x.name).slice(0, RECENT_SUB).map(x => ({ done: x }))]
      cs.forEach((e, j) => {
        const t2 = cont + (j === cs.length - 1 ? '└ ' : '├ ')
        if (e.done) { rs.push(recentRow(e.done, t2, uk)); return }
        rs.push(workRow(uk + ':loop:' + (e.c.name || j), null, rows(e.c.name || 'Wait loop', [['Started', e.c.ageS != null ? hm(Date.now() - e.c.ageS * 1000) : null]]), null,
          treeEl(t2), icon('arrow.triangle.2.circlepath', 'wi'), el('span', 'cut wi', e.c.name || 'Wait loop'), el('span', 'vs'), memCell(e.c.mb), timeCell(short(e.c.ageS), 'wi')))
      })
    })
  }
  if (!any) rs.length = 0
  keyed(box, rs)
  box.hidden = !box.querySelector(':scope > .slot')
}

const openApps = new Set(), appTrees = {}, appIcons = new Map(), appKept = new Map()
function loadApp(key) {
  fetch('/api/app?key=' + encodeURIComponent(key), { cache: 'no-store' }).then(r => r.ok ? r.json() : null).then(d => { if (openApps.has(key)) { appTrees[key] = d; if (last) dataRender(last) } }).catch(() => {})
}
function watts(w) { return w == null ? '–' : w >= 9.95 ? String(Math.round(w)) : w >= 0.995 ? w.toFixed(1) : w.toFixed(2) }
function appIcon(x) {
  if (!x.app) return icon('terminal', 'm glyph') || el('span', 'glyph')
  if (!appIcons.has(x.app)) {
    const i = el('img', 'appic')
    i.alt = ''
    i.src = '/api/icon?app=' + encodeURIComponent(x.app)
    appIcons.set(x.app, i)
  }
  return appIcons.get(x.app)
}
function vb(text, frac) {
  const c = el('span', 'vb')
  if (frac != null) { const i = el('i'); i.style.width = Math.max(0, Math.min(100, frac * 100)) + '%'; c.append(i) }
  c.append(el('span', null, text))
  return c
}
let totalMB = 8192
function procRows(box, list, pre, key) {
  list.forEach((x, i) => {
    const end = i === list.length - 1, kids = flatKids(x).length
    const r = put(el('div', 'row sm', null, rows(x.name, [['Child processes', kids ? String(kids) : null]])),
      treeEl(pre + (end ? '└ ' : '├ ')), el('span', 'cut', x.name), el('span', 'pid', String(x.pid)), vb(x.w != null ? watts(x.w) + NB + 'W' : '–'), vb(mb(x.mb), x.mb / totalMB))
    r.dataset.key = key + ':' + x.pid
    box.push(r)
    procRows(box, x.kids || [], pre + (end ? '  ' : '│ '), key)
  })
}
function flatKids(x) { return (x.kids || []).flatMap(k => [k, ...flatKids(k)]) }
function appTip(key) {
  const x = ((last && last.processes && last.processes.apps) || []).find(a => a.key === key) || appKept.get(key), t = appTrees[key]
  if (!x) return null
  const all = t ? (t.procs || []).flatMap(p => [p, ...flatKids(p)]) : []
  const by = appSort.by === 'mb' || x.w == null ? 'mb' : 'w', sum = all.reduce((a, p) => a + (p[by] || 0), 0)
  const g = new Map()
  for (const p of all) { const e = g.get(p.name) || { name: p.name, n: 0, v: 0 }; e.n++; e.v += p[by] || 0; g.set(p.name, e) }
  const top = [...g.values()].sort((a, b) => b.v - a.v).slice(0, 2).filter(e => sum > 0 && e.v > 0 && g.size > 1)
  return rows(x.name, [['Processes', String(x.count)], ...top.map(e => [e.name + (e.n > 1 ? ' ×' + e.n : ''), Math.round(e.v / sum * 100) + '% of ' + (by === 'w' ? 'power' : 'memory'), 'top'])])
}
let appSort = (() => { try { const v = window.headroomSort || JSON.parse(localStorage.getItem('headroom.sort')); if (v && ['name', 'w', 'mb'].includes(v.by)) return v } catch {} return null })() || { by: 'name', desc: false }
function sortBy(by) {
  appSort = appSort.by === by ? { by, desc: !appSort.desc } : { by, desc: by !== 'name' }
  const v = JSON.stringify(appSort)
  try { localStorage.setItem('headroom.sort', v) } catch {}
  try { window.webkit.messageHandlers.headroom.postMessage('sort:' + v) } catch {}
  render(last)
}
function sortHead(by, cls, label, tip) {
  const h = put(el('span', cls + ' sorter', null, tip), label, appSort.by === by ? el('span', 'arrow', appSort.desc ? '▾' : '▴') : null)
  h.addEventListener('click', () => sortBy(by))
  return h
}
function appOrder(a, b) {
  const by = appSort.by, d = appSort.desc ? -1 : 1
  if (by === 'name') return d * a.name.localeCompare(b.name, undefined, { sensitivity: 'base' })
  if ((a[by] == null) !== (b[by] == null)) return a[by] == null ? 1 : -1
  return d * ((a[by] || 0) - (b[by] || 0)) || a.name.localeCompare(b.name)
}
let showSystem = window.headroomShowSystem === true
window.headroomSystem = v => { showSystem = v === true; if (last) render(last) }
function renderTop(s) {
  const box = $('top'), p = s.processes || {}, rs = []
  if (Array.isArray(p.apps)) {
    const keys = new Set(p.apps.map(x => x.key)), list = p.apps.filter(x => showSystem || x.w != null || openApps.has(x.key))
    for (const x of p.apps) if (openApps.has(x.key)) appKept.set(x.key, x)
    for (const k of openApps) if (!keys.has(k) && appKept.has(k)) list.push(appKept.get(k))
    box.hidden = !list.length
    rs.push(put(el('div', 'row sm m'), sortHead('name', 'cut', 'Energy'), sortHead('w', 'vh', 'Power'), sortHead('mb', 'vh', 'Memory')))
    for (const x of list.sort(appOrder)) {
      const open = openApps.has(x.key)
      const r = put(el('div', 'row sm app-row' + (open ? ' open' : ''), null, 'app:' + x.key),
        appIcon(x), el('span', 'cut', x.name), vb(x.w != null ? watts(x.w) + NB + 'W' : '–'), vb(mb(x.mb), x.mb / totalMB))
      r.dataset.key = 'a:' + x.key
      r.addEventListener('click', () => { open ? (openApps.delete(x.key), delete appTrees[x.key], appKept.delete(x.key)) : (openApps.add(x.key), appKept.set(x.key, x), loadApp(x.key)); render(last) })
      r.addEventListener('mouseenter', () => { if (!appTrees[x.key]) loadTip(x.key) })
      rs.push(r)
      if (open) { const t = appTrees[x.key]; if (t && t.procs) procRows(rs, t.procs, '', 'p:' + x.key); else { const w = put(el('div', 'row sm m'), treeEl('└ '), el('span', 'cut', '…')); w.dataset.key = 'w:' + x.key; rs.push(w) } }
    }
  } else {
    const top = (p.byMemory || []).slice(0, 5)
    box.hidden = !top.length
    rs.push(put(el('div', 'row sm m'), el('span', 'cut', 'Memory')))
    for (const x of top) {
      const r = put(el('div', 'row sm', null, rows(x.name + (x.count > 1 ? ' ×' + x.count : ''), [['CPU', core(x.cpu)]])), el('span', 'cut', x.name + (x.count > 1 ? ' ×' + x.count : '')), vb(mb(x.mb), x.mb / totalMB))
      r.dataset.key = 'm:' + x.name
      rs.push(r)
    }
  }
  keyed(box, rs)
}
const tipTrees = new Map()
function loadTip(key, then) {
  if (tipTrees.has(key)) return
  tipTrees.set(key, true)
  fetch('/api/app?key=' + encodeURIComponent(key), { cache: 'no-store' }).then(r => r.ok ? r.json() : null).then(d => {
    tipTrees.delete(key)
    if (!d) return
    appTrees[key] = d
    if (tipFor && tipFor.dataset.tip === 'app:' + key) { if (tipEl.style.display === 'block') tipRefresh(); else if (then) { clearTimeout(tipTimer); then() } }
  }).catch(() => tipTrees.delete(key))
}
const ROW_EASE = 'cubic-bezier(.2,.7,.2,1)', ROW_OPEN = 450, ROW_SLIDE = 300, ROW_GAP = 175
let settleUntil = 0, painted = false, batch = null
function still() { return matchMedia('(prefers-reduced-motion: reduce)').matches || document.documentElement.classList.contains('still') }
function shell(r) {
  const o = el('div', 'slot'), c = el('div', 'slip')
  o.dataset.key = r.dataset.key
  c.append(r)
  o.append(c)
  return o
}
let pointerIn = false, fromData = false, pending = false
function dataRender(s) { fromData = true; try { render(s) } finally { fromData = false } }
const frozen = () => fromData && pointerIn && painted
let appPointer = false
function setPointer(v) { pointerIn = v; if (!v && pending && last) { pending = false; render(last) } }
window.headroomPointer = v => { appPointer = true; setPointer(v === true) }
document.addEventListener('mousemove', () => { if (!appPointer) setPointer(true) }, { passive: true })
document.documentElement.addEventListener('mouseleave', () => { if (!appPointer) setPointer(false) })
function keyed(box, nodes, calm) {
  if (frozen()) {
    pending = true
    const by = new Map(nodes.filter(r => r.dataset.key).map(r => [r.dataset.key, r]))
    for (const n of box.children) {
      if (!n.classList.contains('slot') || n.dataset.gone) continue
      const r = by.get(n.dataset.key)
      if (r && n.firstChild.firstChild !== r) n.firstChild.replaceChildren(r)
    }
    return
  }
  const old = new Map(), was = [...box.children], quiet = calm || !painted || still()
  for (const n of was) if (n.classList.contains('slot') && !n.dataset.gone) old.set(n.dataset.key, n)
  const want = [], enter = []
  for (const r of nodes) {
    if (!r.dataset.key) { want.push(r); continue }
    const o = old.get(r.dataset.key)
    if (o) { if (o.firstChild.firstChild !== r) o.firstChild.replaceChildren(r); old.delete(r.dataset.key); want.push(o); continue }
    const n = shell(r)
    want.push(n)
    if (!quiet) enter.push(n)
  }
  const leave = quiet ? [] : was.filter(n => old.get(n.dataset.key) === n), keep = new Set(want)
  for (const n of was) {
    if (!(n.dataset.gone || leave.includes(n))) continue
    let next = null
    for (let j = was.indexOf(n) + 1; j < was.length && !next; j++) if (keep.has(was[j]) && !was[j].dataset.gone && !leave.includes(was[j])) next = was[j]
    want.splice(next ? want.indexOf(next) : want.length, 0, n)
    keep.add(n)
  }
  for (const n of was) if (!keep.has(n) && n.parentNode === box) n.remove()
  let at = box.firstChild
  for (const n of want) { if (n === at) at = at.nextSibling; else box.insertBefore(n, at) }
  if (!enter.length && !leave.length) return
  const out = ROW_SLIDE * 0.6 + ROW_OPEN, t0 = leave.length ? (leave.length - 1) * ROW_GAP + out : 0
  leave.forEach((n, k) => {
    n.dataset.gone = '1'
    n.style.pointerEvents = 'none'
    n.firstChild.animate([{ transform: 'none' }, { transform: 'translateX(-110%)' }], { duration: ROW_SLIDE, delay: k * ROW_GAP, easing: ROW_EASE, fill: 'forwards' })
    n.animate([{ gridTemplateRows: '1fr' }, { gridTemplateRows: '0fr' }], { duration: ROW_OPEN, delay: k * ROW_GAP + ROW_SLIDE * 0.6, easing: ROW_EASE, fill: 'forwards' }).finished.then(() => { const sec = n.closest('section'); n.remove(); if (sec && !sec.querySelector('.slot:not([data-gone])')) sec.hidden = true }, () => {})
  })
  enter.forEach((n, k) => {
    n.animate([{ gridTemplateRows: '0fr' }, { gridTemplateRows: '1fr' }], { duration: ROW_OPEN, delay: t0 + k * ROW_GAP, easing: ROW_EASE, fill: 'backwards' })
    n.firstChild.animate([{ transform: 'translateX(-110%)' }, { transform: 'none' }], { duration: ROW_SLIDE, delay: t0 + k * ROW_GAP + ROW_OPEN * 0.4, easing: ROW_EASE, fill: 'backwards' })
  })
  const ms = enter.length ? t0 + (enter.length - 1) * ROW_GAP + ROW_OPEN : t0
  batch = Math.max(batch || 0, ms)
}
function rowsMoved() {
  if (batch == null) return
  const ms = Math.max(batch, settleUntil - Date.now())
  batch = null
  let h = document.body.getBoundingClientRect().height
  for (const n of document.querySelectorAll('.slot')) h += (n.dataset.gone ? 0 : n.firstChild.firstChild.getBoundingClientRect().height) - n.getBoundingClientRect().height
  settleUntil = Date.now() + ms + 20
  postHeight(Math.ceil(h), Math.round(ms))
  setTimeout(fit, ms + 30)
}

function renderToday(s) {
  const box = clear($('today')), t = s.today
  box.hidden = !t || !t.runs
  if (box.hidden) return
  const r = put(el('div', 'row sm m'),
    icon('clock.arrow.circlepath'), el('span', 'num', t.runs + ' runs'), put(el('span', 'num', null, 'Waited today'), icon('hourglass'), el('span', null, ' ' + dur(t.waitedS))), t.failed ? el('span', 'num bi', '✕ ' + t.failed + ' failed') : null)
  box.append(r)
  const runs = (s.last || []).slice(0, 10), longest = Math.max(1, ...runs.map(x => x.tookS || 0))
  const list = el('div', 'hist')
  for (const x of runs) {
    const failed = x.status !== 'done' || x.exitCode !== 0
    const ago = x.endedAt ? (Date.parse(s.at) - Date.parse(x.endedAt)) / 1000 : null
    const b = el('span', 'bar2'), i = el('i', failed ? 'b' : '')
    i.style.width = Math.max(3, (x.tookS || 0) / longest * 100) + '%'
    b.append(i)
    list.append(put(el('div', 'row sm', null, rows(x.label || x.type, [['Exit code', failed && x.exitCode != null ? String(x.exitCode) : null, 'b'], [x.usualIsGuess ? 'Guessed' : 'Usually', x.usualS && !x.usualIsGuess ? dur(x.usualS) : null], ['Peak memory', x.peakMB != null ? mb(x.peakMB) : null], ['Folder', x.project], ['Ended', x.endedAt ? hm(Date.parse(x.endedAt)) : null]].filter(y => y[1] != null).slice(0, 4)), 'Headroom · run #' + x.id + ' "' + (x.label || x.type) + '" · ' + x.type + ' in ' + x.project + ' · ' + (failed ? 'failed' : 'done') + ' · took ' + dur(x.tookS) + ' · see: headroom last'),
      icon(TYPE_ICON[x.type] || 'terminal', failed ? 'bi' : 'm'), el('span', 'cut' + (failed ? ' bi' : ''), (failed ? '✕ ' : '') + (x.label || x.type + ' · ' + x.project)), b, el('span', 'vt', short(x.tookS))))
  }
  box.append(list)
}

let last = null, lastOk = 0, lives = []
function live(n, s, f, t) { if (f && s != null && isFinite(s)) lives.push([n, s, f, t ?? readAt()]); return n }
function text(fmt) { return (n, s) => { const t = fmt(s); if (n.textContent !== t) n.textContent = t } }
function readAt() { return last ? Date.parse(last.at) : NaN }
function advance(now = Date.now()) { for (const [n, s, f, t] of lives) f(n, s + (t > 0 ? Math.max(0, (now - t) / 1000) : 0)) }
let upd = {}
window.headroomUpdate = d => { upd = d || {}; renderUpd() }
function renderUpd() {
  const box = clear($('upd'))
  box.hidden = !upd.state
  if (box.hidden) return
  const busy = upd.state === 'updating', act = upd.state === 'ready' || upd.state === 'failed' && upd.v
  const b = el('button', 'upbtn', upd.state === 'ready' ? 'Update' : busy ? 'Updating…' : 'Retry')
  b.disabled = !act
  b.addEventListener('click', () => { try { window.webkit.messageHandlers.headroom.postMessage('update') } catch {} })
  box.append(put(el('div', 'row sm upd' + (upd.state === 'failed' ? ' wi' : '')), icon('arrow.down.circle') || el('span', null, '↓'),
    el('span', 'cut', upd.state === 'failed' ? 'Update failed: ' + upd.reason : 'Headroom ' + upd.v), upd.state === 'failed' && !upd.v ? null : b))
}
let held = null, holding = false
function anchors() {
  if (scrollY < 1) return null
  const out = []
  for (const n of document.querySelectorAll('main [data-key], main section')) {
    if (n.closest('[data-gone]')) continue
    const r = n.getBoundingClientRect()
    if (r.height > 0 && r.top >= 0) { out.push({ sel: n.dataset.key ? '[data-key="' + CSS.escape(n.dataset.key) + '"]' : '#' + n.id, y: r.top }); if (out.length === 3) break }
  }
  return out.length ? out : null
}
function holdView() {
  if (!held) return
  for (const a of held) {
    const n = [...document.querySelectorAll(a.sel)].find(x => !x.closest('[data-gone]'))
    if (!n) continue
    const d = n.getBoundingClientRect().top - a.y
    if (Math.abs(d) >= 0.5) scrollBy(0, d)
    return
  }
}
function holdLoop() {
  if (holding) return
  holding = true
  const step = () => { holdView(); if (!held || (Date.now() > settleUntil + 60 && !document.getAnimations().some(x => x.playState === 'running'))) { holding = false; return } requestAnimationFrame(step) }
  requestAnimationFrame(step)
}
for (const e of ['wheel', 'touchmove', 'keydown']) addEventListener(e, () => { held = null }, { passive: true })
function render(s) {
  held = anchors() || (held && scrollY >= 1 ? held : null)
  if (held) document.body.style.minHeight = document.documentElement.scrollHeight + 'px'
  draw(s)
  if (held) { holdView(); document.body.style.minHeight = ''; holdView(); holdLoop() }
}
function draw(s) {
  if (Date.now() - lastDraw > 2 * POLL_MS) painted = false
  lastDraw = Date.now()
  last = s
  lives = []
  totalMB = ((s.readings || {}).memory || {}).totalBytes / 2 ** 20 || totalMB
  CORES = ((s.readings || {}).cpu || {}).cores || CORES
  const bat = (s.readings || {}).battery
  document.documentElement.classList.toggle('still', !!(bat && bat.present && bat.state === 'discharging' && bat.percent < 10))
  renderMac(s)
  renderNotes(s)
  renderQueue(s)
  renderWork(s)
  renderTop(s)
  renderToday(s)
  advance()
  rowsMoved()
  tipRefresh()
  painted = true
}
async function tick() {
  try {
    const r = await fetch('/api/state', { cache: 'no-store' })
    if (!r.ok) throw new Error(r.status)
    const s = await r.json()
    lastOk = Date.now()
    document.body.classList.remove('off')
    dataRender(s)
    for (const id of openSubs) loadDetail(id)
    for (const k of openApps) loadApp(k)
  } catch {
    document.body.classList.add('off')
  }
}
let sentH = 0
function fit() {
  const row = document.querySelector('main .row'), step = row ? row.getBoundingClientRect().height : 0
  const h = Math.ceil(Math.max(document.body.getBoundingClientRect().height, tipEl.style.display === 'block' ? tipEl.getBoundingClientRect().bottom + 4 + scrollY : 0))
  if (!step || Math.abs(h - sentH) < step || Date.now() < settleUntil) return
  postHeight(h)
}
function postHeight(h, ms) {
  sentH = h
  try { window.webkit.messageHandlers.headroom.postMessage('height:' + h + (ms ? ':' + ms : '')) } catch {}
}
if (window.ResizeObserver) new ResizeObserver(() => fit()).observe(document.body)
let timer = null, ticker = null
const POLL_MS = 4000
let lastDraw = 0
window.headroomOpen = on => {
  pointerIn = false
  pending = false
  for (const a of document.getAnimations()) a.finish()
  painted = false
  held = null
  if (on) tick()
}
window.headroomPush = () => tick()
function schedule() {
  if (document.visibilityState !== 'visible') painted = false
  clearInterval(timer)
  clearInterval(ticker)
  if (document.visibilityState === 'visible') { tick(); if (!window.headroomPushed) timer = setInterval(tick, POLL_MS); ticker = setInterval(advance, 1000) }
}
const tipEl = el('div', 'tip')
document.body.append(tipEl)
const TIP_MS = 80
let tipGap = null, tipFor = null, tipTimer = null, tipWarmUntil = 0, tipIn = false, tipX = 0, tipKey = null, tipShown = null
function tipKeyOf(t) {
  const row = t.closest('[data-key]'), scope = row || t.closest('section, #mini') || document.body
  const list = [...scope.querySelectorAll('[data-tip]')]
  if (scope.matches('[data-tip]')) list.unshift(scope)
  return (row ? row.dataset.key : scope.id) + '#' + list.indexOf(t)
}
function fillTip(raw) {
  if (raw.startsWith('app:')) raw = appTip(raw.slice(4)) || ''
  if (raw === tipShown) return
  tipShown = raw
  while (tipEl.firstChild) tipEl.firstChild.remove()
  if (!raw) return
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
}
function tipRefresh() {
  if (tipEl.style.display !== 'block' || !tipFor) return
  if (!tipFor.isConnected) tipFor = [...document.querySelectorAll('[data-tip]')].find(n => !n.closest('[data-gone]') && tipKeyOf(n) === tipKey) || null
  if (!tipFor || tipFor.closest('[data-gone]')) { hideTip(); return }
  fillTip(tipFor.dataset.tip)
  placeTip(tipFor, tipX)
}
function hideTip() {
  clearTimeout(tipTimer)
  if (tipEl.style.display === 'block') tipWarmUntil = Date.now() + 600
  clearTimeout(tipGap)
  tipEl.style.display = 'none'
  fit()
  tipFor = null
  tipKey = null
  tipShown = null
}
function tipOut() { tipIn = false; hideTip() }
window.headroomHideTip = tipOut
document.addEventListener('mouseover', e => {
  tipIn = true
  const t = e.target.closest && e.target.closest('[data-tip]')
  clearTimeout(tipGap)
  if (t === tipFor) return
  if (!t) { if (tipEl.style.display === 'block') tipGap = setTimeout(hideTip, TIP_MS); else hideTip(); return }
  const k = tipKeyOf(t)
  if (k === tipKey && tipEl.style.display === 'block') { tipFor = t; tipRefresh(); return }
  const warm = tipEl.style.display === 'block' || Date.now() < tipWarmUntil
  hideTip()
  tipFor = t
  tipKey = k
  const px = tipX = e.clientX
  const show = () => { if (tipFor !== t || !tipIn || !t.isConnected || welOn) return; fillTip(t.dataset.tip); tipEl.style.display = 'block'; placeTip(t, px); fit() }
  const app = t.dataset.tip.startsWith('app:') && t.dataset.tip.slice(4)
  if (app && !appTrees[app]) { loadTip(app, show); tipTimer = setTimeout(show, warm ? TIP_MS : TIP_MS * 2); return }
  if (warm) show(); else tipTimer = setTimeout(show, TIP_MS)
})
document.addEventListener('mouseout', e => { if (!e.relatedTarget) tipOut() })
document.documentElement.addEventListener('mouseleave', tipOut)
addEventListener('blur', tipOut)
document.addEventListener('visibilitychange', () => { if (document.visibilityState !== 'visible') tipOut() })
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
document.addEventListener('keydown', e => { if (e.key === 'Escape') { if (welOn) welcomeDone(); else hideLegend() } })
const wel = $('wel')
let welOn = false, welTimers = [], welRaf = 0, welHint = null
function lowBattery(s) {
  const b = s && s.readings && s.readings.battery
  return !!(b && b.present && b.percent < 10 && (b.state === 'discharging' || b.source === 'Battery Power'))
}
function welStop() { welTimers.forEach(clearTimeout); welTimers = []; cancelAnimationFrame(welRaf); welRaf = 0 }
function welcomeDone() {
  if (!welOn) return
  welOn = false
  welStop()
  hideTip()
  if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.headroom) window.webkit.messageHandlers.headroom.postMessage('welcomeDone')
  else welTimers.push(setTimeout(welcomeEnd, 400))
}
function welcomeEnd() { hideTip(); welOn = false; welStop(); wel.classList.remove('on', 'calm'); document.documentElement.classList.remove('welon'); clear(wel) }
window.headroomWelcomeEnd = welcomeEnd
function welWorld(stage) {
  const V = 72, AUP = 170, ADN = 320, GAP = 10, BW = 40, BIG = 46, SMALL = 30, CAP = 4
  const OUT_Y = 22, PARK_Y = 127, AISLE_Y = 232, GATE_Y = 282, IN_Y = 352, LOW_Y = 457, RX = 264, LX = 316, SENSOR_X = RX - 70, SPURS = [36, 94, 152, 210]
  const add = (cls, css) => { const d = el('div', cls); Object.assign(d.style, css); stage.append(d); return d }
  const belts = []
  const belt = (a, b, idle) => {
    const h = a[1] === b[1], x0 = Math.min(a[0], b[0]), x1 = Math.max(a[0], b[0]), y0 = Math.min(a[1], b[1]), y1 = Math.max(a[1], b[1])
    const d = add('wbelt ' + (h ? 'h' : 'v'), { left: x0 - BW / 2 + 'px', top: y0 - BW / 2 + 'px', width: (h ? x1 - x0 + BW : BW) + 'px', height: (h ? BW : y1 - y0 + BW) + 'px' })
    belts.push({ a, b, h, dir: h ? Math.sign(b[0] - a[0]) : Math.sign(b[1] - a[1]), d, off: 0, idle })
  }
  belt([-60, IN_Y], [RX, IN_Y], V)
  belt([RX, IN_Y], [RX, LOW_Y], V)
  belt([RX, LOW_Y], [LX, LOW_Y], V)
  belt([LX, LOW_Y], [LX, GATE_Y], V)
  belt([LX, GATE_Y], [RX, GATE_Y], 0)
  belt([RX, IN_Y], [RX, AISLE_Y], V)
  for (const x of SPURS) belt([x, AISLE_Y], [x, OUT_Y], 0)
  belt([RX, AISLE_Y], [SPURS[0], AISLE_Y], V)
  belt([SPURS[0], OUT_Y], [400, OUT_Y], V)
  add('wscan', { left: '58px', top: IN_Y - 32 + 'px', width: '84px', height: '64px' }).append(el('div', 'wbeam'))
  const paddle = add('wpad', { left: RX - 25 + 'px', top: IN_Y - 2.5 + 'px', transform: 'rotate(-45deg)' })
  const gate = add('wgate', { left: LX - 32 + 'px', top: GATE_Y - 22 + 'px' })
  const qd = add('wqd', { left: LX - 15 + 'px', top: '0px' })
  qd.append(el('i'), el('i'), el('i'))
  const path = pts => {
    const segs = []
    let L = 0
    for (let i = 1; i < pts.length; i++) {
      const a = pts[i - 1], b = pts[i], len = Math.abs(b[0] - a[0]) + Math.abs(b[1] - a[1])
      if (len) { segs.push({ a, b, l0: L, len }); L += len }
    }
    return { segs, L }
  }
  const at = (p, s) => {
    s = Math.max(0, Math.min(p.L, s))
    for (const g of p.segs) if (s <= g.l0 + g.len) { const f = (s - g.l0) / g.len; return [g.a[0] + (g.b[0] - g.a[0]) * f, g.a[1] + (g.b[1] - g.a[1]) * f] }
    const g = p.segs[p.segs.length - 1]
    return g ? [g.b[0], g.b[1]] : [0, 0]
  }
  const hit = (ax, ay, as, bx, by, bs) => Math.abs(ax - bx) < (as + bs) / 2 - 0.01 && Math.abs(ay - by) < (as + bs) / 2 - 0.01
  const MIX = [['browser', 0], ['test', 1], ['other', 0], ['build', 1], ['install', 0], ['test', 0], ['bench', 1], ['browser', 0]]
  let tasks = [], n = 0, used = 0, clock = 0, nextSpawn = 2.5, gateOpen = 0
  const spurUsed = SPURS.map(() => null)
  const setPath = (t, pts) => { t.path = path([[t.x, t.y], ...pts]); t.s = 0 }
  const make = (kind, big, x, y) => {
    const size = big ? BIG : SMALL, d = el('div', 'wtk')
    d.style.width = d.style.height = size + 'px'
    const face = el('div', 'wface dots'), fill = el('div', 'wfill')
    face.append(el('div', 'wbase'), fill)
    const w = document.createElement('span')
    w.innerHTML = '<svg viewBox="0 0 12 12" aria-hidden="true">' + SVG[kind === 'other' ? 'running' : kind] + '</svg>'
    d.append(face, w.firstChild)
    d.dataset.id = String(++n)
    stage.append(d)
    const t = { d, kind, big, size, need: big ? 2 : 1, x, y, v: V, s: 0, state: 'in', work: 0, dur: big ? 5.2 : 2.6, moving: true, fill }
    t.path = path([[x, y], [RX, y]])
    tasks.push(t)
    return t
  }
  const see = t => { t.seen = true; t.d.style.color = 'var(--' + t.kind + ')'; t.d.classList.add('seen') }
  const queued = () => tasks.filter(t => t.state === 'queue')
  const pickSpur = () => spurUsed.findIndex(v => v == null)
  const canWork = t => used + t.need <= CAP && pickSpur() >= 0
  const park = (t, i, work) => { spurUsed[i] = t; used += t.need; t.spur = i; t.state = 'park'; t.work = work * t.dur; t.v = 0; t.moving = false; t.x = SPURS[i]; t.y = PARK_Y; t.path = path([[t.x, t.y]]); see(t); t.d.classList.add('work'); t.fill.style.height = work * 100 + '%' }
  const toWork = (t, via) => {
    const i = pickSpur()
    spurUsed[i] = t
    used += t.need
    t.spur = i
    t.state = 'toWork'
    t.d.classList.remove('wait')
    setPath(t, [...via, [SPURS[i], AISLE_Y], [SPURS[i], PARK_Y]])
  }
  const decide = t => {
    const head = queued()[0]
    if (canWork(t) && !(head && canWork(head))) { t.route = 'up'; toWork(t, [[RX, IN_Y], [RX, AISLE_Y]]) }
    else { t.route = 'down'; t.state = 'toQueue'; t.d.classList.add('wait'); setPath(t, [[RX, IN_Y], [RX, LOW_Y], [LX, LOW_Y], [LX, GATE_Y]]) }
  }
  const riserClear = () => !tasks.some(o => o.state === 'toWork' && ((Math.abs(o.x - RX) < 1 && o.y > GATE_Y - 70 && o.y <= IN_Y) || (Math.abs(o.y - GATE_Y) < 1 && o.x > RX)))
  const outClear = x => !tasks.some(o => o.state === 'out' && ((Math.abs(o.y - OUT_Y) < 1 && o.x > x - 90 && o.x < x + 40) || Math.abs(o.x - x) < 1))
  const free = t => {
    const end = t.path.L - t.s, look = t.v * t.v / (2 * ADN) + GAP + 30
    for (let k = 1; k <= Math.min(end, look + GAP); k++) {
      const [x, y] = at(t.path, t.s + k)
      for (const o of tasks) if (o !== t && hit(x, y, t.size, o.x, o.y, o.size)) return { d: k - 1, end: false }
    }
    return { d: end, end: true }
  }
  function step(dt) {
    clock += dt
    if (clock >= nextSpawn && queued().length + tasks.filter(t => t.state === 'toQueue').length < 3 && !tasks.some(t => t.x < 10 && Math.abs(t.y - IN_Y) < 1)) { const [k, b] = MIX[(n - 4) % MIX.length]; make(k, b, -60, IN_Y); nextSpawn = clock + 2.5 }
    for (const t of tasks) {
      if (t.state === 'in' && t.x >= 142 && !t.seen) see(t)
      if (t.state === 'in' && t.x >= SENSOR_X) decide(t)
      if (t.state === 'queue' && queued()[0] === t && canWork(t) && riserClear()) { toWork(t, [[RX, GATE_Y], [RX, AISLE_Y]]); gateOpen = 1 }
      if (t.state === 'park') {
        t.work += dt
        t.fill.style.height = Math.min(100, t.work / t.dur * 100) + '%'
        if (t.work >= t.dur) { t.state = 'done'; t.d.classList.remove('work'); t.d.classList.add('done') }
      }
      if (t.state === 'done' && outClear(SPURS[t.spur])) { t.state = 'out'; used -= t.need; spurUsed[t.spur] = null; setPath(t, [[SPURS[t.spur], OUT_Y], [400, OUT_Y]]) }
    }
    for (const t of tasks) {
      if (t.state === 'park' || t.state === 'done') continue
      const f = free(t), room = f.end ? f.d : Math.max(0, f.d - GAP)
      const target = Math.min(V, Math.sqrt(2 * ADN * room))
      t.v = target < t.v ? target : Math.min(target, t.v + AUP * dt)
      t.s = Math.min(t.s + t.v * dt, t.s + room, t.path.L)
      const [x, y] = at(t.path, t.s)
      if (x !== t.x || y !== t.y) t.dir = [Math.sign(x - t.x), Math.sign(y - t.y)]
      t.x = x; t.y = y
      if (t.v > 20) t.moving = true
      if (t.moving && t.v < 0.5) { t.moving = false; t.settle = 0 }
      if (t.state === 'toWork' && t.s >= t.path.L - 0.01) { t.state = 'park'; t.d.classList.add('work') }
      if (t.state === 'toQueue' && t.s >= t.path.L - 0.01) t.state = 'queue'
      if (t.state === 'out' && t.x > 390) t.gone = true
    }
    for (const t of tasks) if (t.gone) t.d.remove()
    tasks = tasks.filter(t => !t.gone)
    gateOpen = Math.max(0, gateOpen - dt)
  }
  const onBelt = g => tasks.filter(t => g.h ? Math.abs(t.y - g.a[1]) < 1 && t.x >= Math.min(g.a[0], g.b[0]) && t.x <= Math.max(g.a[0], g.b[0]) : Math.abs(t.x - g.a[0]) < 1 && t.y >= Math.min(g.a[1], g.b[1]) && t.y <= Math.max(g.a[1], g.b[1]))
  function draw(dt) {
    for (const g of belts) {
      const on = onBelt(g), v = on.length ? Math.min(...on.map(t => t.v)) : g.idle
      g.off = (g.off + v * dt * g.dir) % 12
      g.d.style.backgroundPosition = g.h ? g.off + 'px 0' : '0 ' + g.off + 'px'
    }
    for (const t of tasks) {
      let ox = 0, oy = 0
      if (t.settle != null) {
        t.settle += dt
        if (t.settle > 0.4 || t.v > 1) t.settle = null
        else if (t.dir) { const a = 1.6 * Math.exp(-t.settle / 0.08) * Math.sin(t.settle * 2 * Math.PI / 0.2); ox = a * t.dir[0]; oy = a * t.dir[1] }
      }
      t.d.style.transform = 'translate(' + (t.x - t.size / 2 + ox) + 'px,' + (t.y - t.size / 2 + oy) + 'px)'
    }
    const near = tasks.find(t => t.route && Math.abs(t.x - RX) < 1 && Math.abs(t.y - IN_Y) < 40) || tasks.filter(t => t.route && Math.abs(t.y - IN_Y) < 1 && t.x < RX).sort((a, b) => b.x - a.x)[0]
    if (near) paddle.style.transform = near.route === 'up' ? 'rotate(-45deg)' : 'rotate(45deg)'
    gate.classList.toggle('open', gateOpen > 0)
    const line = tasks.filter(t => t.state === 'queue' || (t.state === 'toQueue' && Math.abs(t.x - LX) < 1))
    const tail = line.sort((a, b) => b.y - a.y)[0]
    qd.classList.toggle('on', !!tail)
    if (tail) qd.style.top = Math.min(LOW_Y - 3, tail.y + tail.size / 2 + 6) + 'px'
  }
  function scene(still) {
    if (still) {
      park(make('bench', 1, 0, 0), 0, 0.6)
      park(make('install', 0, 0, 0), 1, 0.4)
      park(make('browser', 0, 0, 0), 2, 0.75)
      for (const [k, b, y] of [['build', 1, GATE_Y], ['test', 0, GATE_Y + BIG / 2 + SMALL / 2 + GAP]]) {
        const t = make(k, b, LX, y)
        see(t)
        t.state = 'queue'; t.route = 'down'; t.v = 0; t.path = path([[LX, y]]); t.d.classList.add('wait')
      }
      const s = make('other', 0, 100, IN_Y)
      s.v = 0
      paddle.style.transform = 'rotate(45deg)'
    } else {
      park(make('bench', 1, 0, 0), 0, 0.5)
      park(make('test', 0, 0, 0), 1, 0.25)
      make('build', 1, 120, IN_Y)
      make('install', 0, 40, IN_Y)
    }
    draw(0)
  }
  return { step, draw, scene, clock: () => clock }
}
function welAim(x) {
  const hint = welHint, ax = Math.max(12, Math.min(innerWidth - 12, x == null ? 20 : +x || 20)), rev = ax > innerWidth / 2
  hint.classList.toggle('rev', rev)
  hint.style.left = rev ? '' : Math.round(ax - 11) + 'px'
  hint.style.right = rev ? Math.round(innerWidth - ax - 11) + 'px' : ''
}
window.headroomWelcomeArrow = x => { if (welOn && welHint) welAim(x) }
window.headroomWelcome = o => {
  o = o || {}
  welcomeEnd()
  hideLegend()
  hideTip()
  const still = !!o.still || matchMedia('(prefers-reduced-motion: reduce)').matches || document.documentElement.classList.contains('still') || lowBattery(last)
  const hint = el('div', 'wh'), title = el('div', 'wt dots'), stage = el('div', 'wst')
  hint.innerHTML = '<svg viewBox="0 0 22 34" aria-hidden="true"><path d="M11 32V4M3 12l8-8 8 8" stroke="#ff8a00" stroke-width="3.5" fill="none" stroke-linecap="round" stroke-linejoin="round"/></svg>'
  hint.append(el('span', null, 'Hover the icon'))
  title.append('RUN AS MUCH', el('br'), 'AS YOUR MAC', el('br'), 'CAN HANDLE')
  wel.append(hint, title, stage)
  welOn = true
  wel.classList.toggle('calm', still)
  scrollTo(0, 0)
  document.documentElement.classList.add('welon')
  wel.classList.add('on')
  welHint = hint
  welAim(o.arrowX)
  const top = Math.ceil(title.getBoundingClientRect().bottom) + 6
  const k = Math.max(0.4, Math.min(innerWidth / 340, (innerHeight - top - 4) / 480))
  stage.style.top = top + 'px'
  stage.style.left = Math.round((innerWidth - 340 * k) / 2) + 'px'
  stage.style.transform = 'scale(' + k + ')'
  const world = welWorld(stage)
  world.scene(still)
  if (still) {
    hint.classList.add('on')
    welTimers.push(setTimeout(welcomeDone, 4000))
  } else {
    welTimers.push(setTimeout(() => hint.classList.add('on'), 600))
    let prev = null
    const frame = now => {
      if (!welOn) return
      const dt = prev == null ? 0 : Math.min(0.05, (now - prev) / 1000)
      prev = now
      world.step(dt)
      world.draw(dt)
      if (world.clock() >= 13) { welcomeDone(); return }
      welRaf = requestAnimationFrame(frame)
    }
    welRaf = requestAnimationFrame(frame)
  }
  return still ? 'still' : 'play'
}
wel.addEventListener('click', e => { e.stopPropagation(); welcomeDone() })
try { if (!window.headroomIcons && !window.gateIcons && !localStorage.getItem('headroom.tour')) { localStorage.setItem('headroom.tour', '1'); headroomTour() } } catch {}
if (document.visibilityState !== 'visible') tick()
schedule()
</script>
</body>
</html>

"""##
}

import { test } from 'node:test'
import assert from 'node:assert/strict'
import { decide, expectedWait, remaining, standingText } from '../lib/admit.mjs'
import { adjust, estimateFor, estimateOf, estimates, forecast, percentile, median, slowdown } from '../lib/estimate.mjs'
import { buildTypes } from '../lib/types.mjs'
import { judge, diskFall } from '../lib/verdict.mjs'
import { defaults, mergeLimits } from '../lib/limits.mjs'
import { memHolders } from '../lib/holders.mjs'

const NOW = 1_000_000_000
const EST = {
  heavy: { memMB: 1500, cpu: 4, minutes: 10, diskMB: 400 },
  big: { memMB: 2500, cpu: 6, minutes: 8, diskMB: 3000 },
  huge: { memMB: 9000, cpu: 4, minutes: 5, diskMB: 100 },
  light: { memMB: 400, cpu: 1, minutes: 1, diskMB: 100 },
  disky: { memMB: 400, cpu: 1, minutes: 1, diskMB: 60000 },
  bench: { memMB: 800, cpu: 4, minutes: 5, diskMB: 100 },
}
const reading = (freePercent = 60, freeGB = 50, cores = 8) => ({ memory: { totalBytes: 8 * 2 ** 30, freePercent, availableMB: 8192 * freePercent / 100, floorMB: 8192 * 0.15 }, cpu: { cores }, disk: { freeGB } })
let n = 0
const job = (type, extra = {}) => ({ id: ++n, type, heavy: ['heavy', 'big', 'huge', 'bench'].includes(type), priority: 0, arrivedAt: NOW - 1000 + n, ...extra })
const run = (type, extra = {}) => job(type, { startedAt: NOW - 30_000, footMB: EST[type].memMB, ...extra })
const OPEN = mergeLimits(defaults, { queue: { maxHeavy: null, maxLight: null } })
const go = (input) => decide({ reading: reading(), verdict: 'go', estimates: EST, limits: defaults, now: NOW, waiting: [], running: [], ...input })

test('rule 1: stop admits nothing, not even forced jobs', () => {
  const w = [job('light'), job('heavy', { force: true })]
  const d = go({ waiting: w, verdict: 'stop' })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[w[0].id], 'the Mac says stop')
  assert.equal(d.blocked[w[1].id], 'mac')
})

test('rule 2: priority, then arrival; heavy never overtaken by a later heavy', () => {
  const a = job('heavy'), b = job('heavy', { priority: 5 })
  assert.deepEqual(go({ waiting: [a, b], reading: reading(42) }).admit, [b.id])
  const first = job('big'), later = job('heavy')
  const d = go({ waiting: [first, later], reading: reading(42), running: [run('light')] })
  assert.deepEqual(d.admit, [])
  assert.match(d.because[first.id], /needs 2500 MB/)
  assert.equal(d.because[later.id], 'behind an earlier heavy job')
})

test('rule 2: light jobs may pass a waiting heavy job', () => {
  const h = job('big'), l = job('light')
  const d = go({ waiting: [h, l], reading: reading(42), running: [run('light')] })
  assert.deepEqual(d.admit, [l.id])
  assert.equal(d.blocked[h.id], 'queue')
})

test('rule 3: no job-count caps by default; a config can set them, shown as your setting', () => {
  const h = job('heavy')
  assert.deepEqual(go({ waiting: [h], running: [run('heavy')], reading: reading(80) }).admit, [h.id])
  const one = mergeLimits(defaults, { queue: { maxHeavy: 1, maxLight: 4 } })
  const h1 = job('heavy')
  const d = go({ waiting: [h1], running: [run('heavy')], reading: reading(80), limits: one })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[h1.id], '1 heavy job running, at most 1 (your setting)')
  assert.equal(d.blocked[h1.id], 'queue')
  const ls = [job('light'), job('light'), job('light'), job('light'), job('light')]
  const d2 = go({ waiting: ls, limits: one })
  assert.deepEqual(d2.admit, ls.slice(0, 4).map(j => j.id))
  assert.equal(d2.because[ls[4].id], '4 light jobs running, at most 4 (your setting)')
  const raised = mergeLimits(defaults, { queue: { maxHeavy: 3 } })
  const h3 = job('heavy')
  assert.equal(go({ waiting: [h3], running: [run('heavy'), run('heavy'), run('heavy')], reading: reading(80), limits: raised }).because[h3.id], '3 heavy jobs running, at most 3 (your setting)')
  const ls2 = [job('light'), job('light'), job('light'), job('light'), job('light')]
  assert.deepEqual(go({ waiting: ls2 }).admit, ls2.map(j => j.id))
})

test('rule 3: heavy jobs that fit start together; the next waits for memory', () => {
  const hs = [job('heavy'), job('heavy'), job('heavy'), job('heavy')]
  const d = go({ waiting: hs, reading: reading(80), limits: OPEN })
  assert.deepEqual(d.admit, hs.slice(0, 3).map(j => j.id))
  assert.equal(d.because[hs[3].id], 'needs 1500 MB, room for 825 MB')
  assert.equal(d.blocked[hs[3].id], 'queue')
  assert.deepEqual(d.need[hs[3].id], { resource: 'memory', needMB: 1500, roomMB: 825, afterMB: 5325 })
  const fourth = job('heavy')
  const ramping = [0, 1, 2].map(() => run('heavy', { startedAt: NOW - 10_000, footMB: null }))
  const d2 = go({ waiting: [fourth], running: ramping, reading: reading(80), limits: OPEN })
  assert.deepEqual(d2.admit, [])
  assert.equal(d2.because[fourth.id], 'needs 1500 MB, room for 825 MB')
})

test('rule 3: a bench waits for heavy jobs to end, then runs alone', () => {
  const b = job('bench'), later = job('heavy'), l = job('light')
  const d = go({ waiting: [b, later, l], running: [run('heavy')] })
  assert.deepEqual(d.admit, [l.id])
  assert.equal(d.because[b.id], '1 heavy job running, a bench runs alone')
  assert.equal(d.blocked[b.id], 'queue')
  assert.equal(d.because[later.id], 'behind an earlier heavy job')
  const busy = job('bench')
  const d2 = go({ waiting: [busy], running: [0, 1, 2, 3, 4].map(() => run('light')) })
  assert.deepEqual(d2.admit, [])
  assert.equal(d2.because[busy.id], 'needs 4 cores, Headroom jobs use 5 of 8, a bench runs alone')
  const h = job('heavy'), l2 = job('light')
  const d3 = go({ waiting: [h, l2], running: [run('bench')] })
  assert.deepEqual(d3.admit, [l2.id])
  assert.equal(d3.because[h.id], 'a bench is running alone')
  const first = job('bench'), next = job('heavy')
  const d4 = go({ waiting: [first, next] })
  assert.deepEqual(d4.admit, [first.id])
  assert.equal(d4.because[next.id], 'a bench is running alone')
  assert.equal(go({ waiting: [job('bench')], running: [run('light')] }).admit.length, 1)
})

test('rule 4: memory room is available minus the floor minus what running jobs may still grow by', () => {
  const h = job('heavy')
  assert.deepEqual(go({ waiting: [h], reading: reading(35) }).admit, [h.id])
  const l = job('heavy')
  const d = go({ waiting: [l], reading: reading(35), running: [run('light', { footMB: null })] })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[l.id], 'needs 1500 MB, room for 1238 MB')
  assert.equal(d.free.chargesMB, 400)
  assert.equal(go({ waiting: [job('heavy')], reading: reading(35), running: [run('light', { footMB: 400 })] }).admit.length, 1)
  assert.equal(go({ waiting: [job('heavy')], reading: reading(35), running: [run('light', { footMB: 900 })] }).admit.length, 1)
  const half = job('heavy')
  assert.equal(go({ waiting: [half], reading: reading(35), running: [run('light', { footMB: 150 })] }).because[half.id], 'needs 1500 MB, room for 1388 MB')
  const ls = [job('light'), job('light'), job('light')]
  assert.deepEqual(go({ waiting: ls, reading: reading(25) }).admit, ls.slice(0, 2).map(j => j.id))
  const fallback = { memory: { totalBytes: 8 * 2 ** 30, availableMB: 2910 }, cpu: { cores: 8 }, disk: { freeGB: 50 } }
  const f = job('heavy')
  assert.deepEqual(go({ waiting: [f], reading: fallback, running: [run('light', { footMB: 400 })] }).admit, [f.id])
  const f2 = job('heavy')
  assert.equal(go({ waiting: [f2], reading: fallback, running: [run('light', { footMB: 380 })] }).because[f2.id], 'needs 1500 MB, room for 1497 MB')
  assert.equal(go({ waiting: [job('light')], reading: fallback }).free.floorMB, 1393)
})

test('while the Mac swaps, heavy work gets no memory room; light work still fits, and a heavy job may run alone', () => {
  const r = reading(80)
  r.memory.swapping = true
  const h = job('heavy'), l = job('light')
  const d = go({ waiting: [h, l], running: [run('light', { footMB: null })], reading: r })
  assert.equal(d.because[h.id], 'needs 1500 MB, room for 0 MB, the Mac is swapping')
  assert.equal(d.blocked[h.id], 'queue')
  assert.deepEqual(d.admit, [l.id])
  const alone = job('heavy')
  assert.match(go({ waiting: [alone], reading: r }).because[alone.id], /^alone: needs 1500 MB, room for 0 MB, the Mac is swapping/)
})

test('a running job that stops beating, stalls or passes the overdue line frees its slot; its standing says so', () => {
  const stalled = run('heavy', { quietS: 150 })
  const b = job('bench')
  const d = go({ waiting: [b], running: [stalled] })
  assert.deepEqual(d.admit, [b.id])
  assert.deepEqual(d.running[stalled.id], { state: 'stalled', counted: false, forS: 150 })
  assert.equal(standingText(d.running[stalled.id]), 'stalled 3m, slot freed')
  const over = run('heavy', { startedAt: NOW - 1_900_000 })
  const d2 = go({ waiting: [job('bench')], running: [over] })
  assert.equal(d2.admit.length, 1)
  assert.deepEqual(d2.running[over.id], { state: 'overdue', counted: false, overS: 1300 })
  assert.equal(standingText(d2.running[over.id]), 'overdue by 21m40s, slot freed')
  const stopped = run('heavy', { heartbeat: NOW - 30_000, beatEvery: 2000 })
  const d3 = go({ waiting: [job('bench')], running: [stopped] })
  assert.equal(d3.admit.length, 1)
  assert.equal(standingText(d3.running[stopped.id]), 'no heartbeat for 30s, slot freed')
  const beating = run('heavy', { heartbeat: NOW - 13_000, beatEvery: 2000 })
  const b4 = job('bench')
  assert.equal(go({ waiting: [b4], running: [beating] }).because[b4.id], '1 heavy job running, a bench runs alone')
  const late = run('heavy', { startedAt: NOW - 700_000 })
  const one = mergeLimits(defaults, { queue: { maxHeavy: 1 } })
  const w = job('heavy')
  const d5 = decide({ waiting: [w], running: [late], reading: reading(80), verdict: 'go', estimates: EST, limits: one, now: NOW })
  assert.deepEqual(d5.running[late.id], { state: 'late', counted: true, overS: 100, leftS: 1100 })
  assert.equal(standingText(d5.running[late.id]), 'over its estimate by 1m40s')
  assert.equal(expectedWait(w, { waiting: [w], running: [late], estimates: EST, decision: d5, now: NOW }), 1100)
  const gone = job('heavy', { heartbeat: NOW - 60_000, beatEvery: 5000 }), next = job('heavy')
  const d6 = go({ waiting: [gone, next], running: [run('heavy')], reading: reading(30) })
  assert.equal(d6.blocked[gone.id], 'stopped')
  assert.equal(d6.because[gone.id], 'its headroom run has not checked in for 1m00s')
  assert.notEqual(d6.because[next.id], 'behind an earlier heavy job')
})

test('rule 4: a job bigger than the room runs alone when nothing runs and the verdict is go', () => {
  const big = job('huge'), l = job('light')
  const d = go({ waiting: [big, l] })
  assert.deepEqual(d.admit, [big.id])
  assert.match(d.because[big.id], /^alone: needs 9000 MB/)
  assert.equal(d.because[l.id], 'a job too big to share is running alone')
  assert.deepEqual(go({ waiting: [job('huge')], running: [run('light')] }).admit, [])
  assert.deepEqual(go({ waiting: [job('light'), job('huge')], reading: reading(20) }).admit.length, 1)
  const second = job('huge')
  const d2 = go({ waiting: [job('light', { priority: 1 }), second], reading: reading(17) })
  assert.ok(!d2.admit.includes(second.id))
})

test('rule 5: Headroom jobs book up to overbookedPerCore jobs per core', () => {
  const h = job('big')
  const d = go({ waiting: [h], reading: reading(90), running: [run('big'), run('big'), run('big'), run('light')], limits: OPEN })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[h.id], 'needs 6 cores, Headroom jobs already book 19 of 24 (3 per core)')
  assert.equal(go({ waiting: [job('big')], reading: reading(90), running: [run('big'), run('big'), run('big')], limits: OPEN }).admit.length, 1)
  const one = mergeLimits(defaults, { light: { overbookedPerCore: 1 } })
  const h2 = job('big')
  assert.equal(go({ waiting: [h2], running: [run('light'), run('light'), run('light')], limits: one }).because[h2.id], 'needs 6 cores, Headroom jobs already book 3 of 8 (1 per core)')
})

test('rule 6: disk above the stop floor', () => {
  const j = job('disky'), b = job('big')
  const d = go({ waiting: [j, b], reading: reading(60, 7) })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[j.id], 'stuck: needs 60000 MB disk, 2000 MB above the stop floor even after Headroom jobs end')
  assert.equal(d.blocked[b.id], 'stuck')
  const queued = job('disky'), r = run('disky')
  const d2 = go({ waiting: [queued], reading: reading(60, 64), running: [r] })
  assert.equal(d2.blocked[queued.id], 'mac')
  assert.deepEqual(d2.need[queued.id], { resource: 'disk', needMB: 60000, roomMB: 59000, afterMB: 119000 })
})

test('rule 7: a light verdict holds nothing that fits; too big for memory runs alone only while no Headroom job runs; disk still holds', () => {
  const h = job('heavy'), l = job('light')
  assert.deepEqual(go({ waiting: [h, l], verdict: 'light' }).admit, [h.id, l.id])
  const u = job('huge')
  const alone = go({ waiting: [u], verdict: 'light' })
  assert.deepEqual(alone.admit, [u.id])
  assert.match(alone.because[u.id], /^alone: needs \d+ MB, room for \d+ MB; nothing else of Headroom's running; may swap$/)
  assert.deepEqual(go({ waiting: [job('huge')], verdict: 'light', running: [run('light')] }).admit, [])
  assert.deepEqual(go({ waiting: [job('huge')], verdict: 'stop' }).admit, [])
  assert.deepEqual(go({ waiting: [job('disky')], verdict: 'light', reading: reading(60, 7) }).admit, [])
})

test('rule 8: forced jobs skip 3 to 7', () => {
  const f = job('big', { force: true })
  const d = go({ waiting: [f], verdict: 'light', reading: reading(16, 6), running: [run('heavy'), run('heavy')] })
  assert.deepEqual(d.admit, [f.id])
  assert.equal(d.because[f.id], 'forced')
})

test('unknown readings hold jobs', () => {
  const l = job('light')
  assert.equal(go({ waiting: [l], reading: { cpu: { cores: 8 }, disk: { freeGB: 50 } } }).because[l.id], 'memory free unknown')
  assert.equal(go({ waiting: [l], reading: { memory: { totalBytes: 8e9, freePercent: 60 }, cpu: { cores: 8 } } }).because[l.id], 'disk free unknown')
})

test('expected wait', () => {
  const r = run('heavy', { startedAt: NOW - 120_000 })
  const a = job('heavy'), b = job('heavy'), l = job('light')
  const waiting = [a, b, l]
  const ctx = { waiting, running: [r, run('light', { startedAt: NOW - 30_000 })], estimates: EST, now: NOW }
  ctx.decision = decide({ ...ctx, reading: reading(), verdict: 'go', limits: mergeLimits(defaults, { queue: { maxHeavy: 1, maxLight: 1 } }) })
  assert.equal(expectedWait(a, ctx), 480)
  assert.equal(expectedWait(b, ctx), 480 + 600)
  assert.equal(expectedWait(l, ctx), 30)
  const held = { ...ctx, decision: decide({ ...ctx, reading: reading(), verdict: 'stop', limits: defaults }) }
  assert.equal(expectedWait(a, held), null)
})

test('expected wait: heavy jobs share, so the wait ends when enough room frees, not when all of them end', () => {
  const soon = run('heavy', { startedAt: NOW - 480_000 }), late = run('heavy', { startedAt: NOW - 120_000 })
  const ctxOf = waiting => {
    const ctx = { waiting, running: [soon, late], estimates: EST, now: NOW }
    return { ...ctx, decision: decide({ ...ctx, reading: reading(30), verdict: 'go', limits: OPEN }) }
  }
  const big = job('big')
  const one = ctxOf([big])
  assert.equal(one.decision.blocked[big.id], 'queue')
  assert.equal(expectedWait(big, one), 120)
  const next = job('big')
  assert.equal(expectedWait(next, ctxOf([big, next])), 600)
  const bench = job('bench')
  assert.equal(expectedWait(bench, ctxOf([bench])), 480)
})

test('percentiles', () => {
  assert.equal(percentile([1, 2, 3, 4, 5, 6, 7, 8, 9, 10], 90), 9)
  assert.equal(percentile([5, 1, 3], 90), 5)
  assert.equal(percentile([], 90), null)
  assert.equal(median([3, 1, 2]), 2)
  assert.equal(median([4, 1, 3, 2]), 2.5)
  assert.equal(median([null, 7]), 7)
})

test('estimates: measured from the first successful run, with its basis', () => {
  const types = buildTypes()
  const t = types.list.find(x => x.name === 'test-suite')
  assert.deepEqual(estimateFor(t, []), { memMB: 1500, cpu: 4, minutes: 10, diskMB: 400, source: 'guess', runs: 0, failed: 0, basis: 'guess' })
  assert.equal(estimateFor(t, [], { failed: 2 }).basis, 'guess (2 failed runs)')
  const one = [{ durationS: 240, peakMB: 900, cpuS: 480, diskPeakMB: 850, diskPeakSwapMB: 300, loadAvg: 0.5 }]
  assert.deepEqual(estimateFor(t, one), {
    memMB: 900, cpu: 2, minutes: 4, diskMB: 550, source: 'measured', runs: 1, failed: 0, minS: null, maxS: null, load: null, diskGuessed: false, basis: '1 run',
  })
  const mixed = [{ durationS: 60, peakMB: 900, cpuS: 60, loadAvg: 0.8 }, { durationS: 600, peakMB: 1100, cpuS: 600, loadAvg: 4 }]
  const m = estimateFor(t, mixed)
  assert.equal(m.minutes, 1)
  assert.equal(m.memMB, 1100)
  assert.equal(m.diskMB, 400)
  assert.equal(m.basis, '2 runs, 1m00s to 10m00s, disk a guess')
  const loaded = estimateFor(t, mixed.map(r => ({ ...r, loadAvg: 3 })))
  assert.equal(loaded.minutes, 5.5)
  assert.match(loaded.basis, /measured under load/)
  const five = [100, 200, 300, 400, 5000].map(p => ({ durationS: 10, peakMB: p, cpuS: 0, diskPeakMB: p, loadAvg: 1 }))
  assert.equal(estimateFor(t, five.slice(0, 4)).memMB, 400)
  assert.equal(estimateFor(t, five).memMB, 5000)
  const ten = [...five, ...five].map((r, i) => ({ ...r, peakMB: (i + 1) * 100 }))
  assert.equal(estimateFor(t, ten).memMB, 900)
  assert.equal(estimateFor(t, five).cpu, 1)
  const all = estimates(types, { 'test-suite': { projects: { code: { ok: one, failed: 1 } } }, 'rust-build': { projects: { code: { ok: [], failed: 3 } } } })
  assert.equal(estimateOf(all, 'test-suite', 'code').source, 'measured')
  assert.equal(estimateOf(all, 'test-suite', 'code').failed, 1)
  assert.equal(estimateOf(all, 'rust-build', 'code').basis, 'guess (3 failed runs)')
  assert.equal(estimateOf(all, 'other', 'code').memMB, 500)
  assert.equal(estimateOf(all, 'test-suite', 'code').heavy, true)
})

test('estimates: per type and project; another project gets the guess, not those runs', () => {
  const types = buildTypes()
  const run = (durationS, peakMB) => ({ durationS, peakMB, cpuS: durationS, diskPeakMB: 50, loadAvg: 0.5 })
  const all = estimates(types, {
    'test-suite': { projects: { tiny: { ok: [run(11, 200)], n: 1, failed: 0 }, shop: { ok: [run(600, 1400), run(620, 1500)], n: 2, failed: 2 } } },
    'rust-build': { projects: { app: { ok: [], n: 0, failed: 1 } } },
  })
  const tiny = estimateOf(all, 'test-suite', 'tiny'), big = estimateOf(all, 'test-suite', 'shop')
  assert.equal(tiny.source, 'measured')
  assert.equal(Math.round(tiny.minutes * 60), 11)
  assert.equal(tiny.basis, '1 run')
  assert.equal(big.source, 'measured')
  assert.equal(Math.round(big.minutes * 60), 610)
  assert.equal(big.failed, 2)
  const other = estimateOf(all, 'test-suite', 'headroom')
  assert.equal(other.source, 'guess')
  assert.equal(other.minutes, 10)
  assert.equal(other.memMB, 1500)
  assert.equal(other.basis, 'guess (no runs in headroom yet; 3 runs elsewhere)')
  assert.equal(estimateOf(all, 'rust-build', 'app').basis, 'guess (1 failed run)')
  assert.equal(estimateOf(all, 'rust-build', 'web').basis, 'guess')
  assert.equal(estimateOf(all, 'test-suite', null).basis, 'guess (no runs in this project yet; 3 runs elsewhere)')
  const scaled = adjust(all, 2)
  assert.equal(estimateOf(scaled, 'test-suite', 'headroom').minutes, 20)
  assert.equal(estimateOf(scaled, 'test-suite', 'tiny').factor, 2)
  const slow = job('heavy', { type: 'test-suite', project: 'shop', startedAt: NOW - 60_000 })
  const fast = { ...slow, project: 'tiny' }
  assert.equal(Math.round(remaining(slow, all, NOW)), 550)
  assert.equal(remaining(fast, all, NOW), 0)
})

test('forecasts scale with the load, capped at 5x', () => {
  const e = { minutes: 4, source: 'measured' }
  assert.equal(slowdown({ cpu: { cores: 8, load: [24, 10, 8] } }), 3)
  assert.equal(slowdown({ cpu: { cores: 8, load: [4, 10, 8] } }), 1)
  assert.equal(slowdown({ cpu: { cores: 8, load: [80, 10, 8] } }), 5)
  assert.equal(slowdown(null), 1)
  const a = adjust({ x: e }, 3).x
  assert.equal(a.minutes, 12)
  assert.equal(forecast(a), 'about 12m00s (usual 4m00s, Mac 3.0x overbooked)')
  assert.equal(adjust(adjust({ x: e }, 3), 2).x.minutes, 8)
  assert.equal(forecast(adjust({ x: e }, 1).x), 'about 4m00s')
})

test('starvation: a heavy job kept waiting by the queue holds later light jobs', () => {
  const patient = job('big', { queueWaitedS: 400 }), l = job('light')
  const d = go({ waiting: [patient, l], reading: reading(42), running: [run('heavy')] })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[l.id], 'a heavy big job has waited 7m for its turn, later light jobs let it go first')
  assert.equal(d.blocked[l.id], 'queue')
  const early = job('light', { priority: 1 })
  assert.deepEqual(go({ waiting: [patient, early], reading: reading(42), running: [run('heavy')] }).admit, [early.id])
  const fresh = job('big', { queueWaitedS: 100 }), l2 = job('light')
  assert.deepEqual(go({ waiting: [fresh, l2], reading: reading(42), running: [run('heavy')] }).admit, [l2.id])
  const held = job('big', { queueWaitedS: 900 }), l3 = job('light')
  assert.deepEqual(go({ waiting: [held, l3], verdict: 'light' }).admit, [held.id, l3.id])
})

const healthy = (freeGB = 50) => ({
  memory: { totalBytes: 8589934592, freePercent: 60, availableMB: 4915, pressureLevel: 1, swapUsedMB: 100, swapTotalMB: 1024 },
  cpu: { cores: 8, load: [2, 2, 2], perCore: 0.25 },
  disk: { freeGB },
  battery: { present: false },
  thermal: { speedLimit: null },
  network: { defaultRoute: true },
  processes: {},
})
const min = 60_000

test('trend: steady disk stays go', () => {
  const history = [{ at: NOW - 9 * min, freeGB: 50.4 }, { at: NOW - 5 * min, freeGB: 50.2 }]
  assert.deepEqual(judge(healthy(50), defaults, { history, now: NOW }), { verdict: 'go', reasons: [] })
  assert.deepEqual(judge(healthy(50), defaults, { history: [{ at: NOW - 20 * min, freeGB: 60 }], now: NOW }).verdict, 'go')
})

test('trend: falling disk is light', () => {
  const history = [{ at: NOW - 9 * min, freeGB: 51.5 }, { at: NOW - 4 * min, freeGB: 51 }]
  assert.deepEqual(judge(healthy(50), defaults, { history, now: NOW }), { verdict: 'light', reasons: ['disk fell 1.5 GB in 10 min'] })
})

test('trend: a fall that reaches the floor soon is stop', () => {
  const history = [{ at: NOW - 5 * min, freeGB: 25 }]
  assert.deepEqual(judge(healthy(17), defaults, { history, now: NOW }), { verdict: 'stop', reasons: ['disk fell 8 GB in 10 min, 5 GB floor in 8 min at this rate'] })
  assert.deepEqual(diskFall(17, history, NOW), { gb: 8, minutes: 5 })
  assert.equal(diskFall(null, history, NOW), null)
})

test('cpu overload rules', () => {
  const cpu = load => ({ ...healthy(), cpu: { cores: 8, load, perCore: Math.round((load[0] / 8) * 100) / 100 } })
  assert.deepEqual(judge(cpu([24, 10, 8]), defaults), { verdict: 'light', reasons: ['load 24 on 8 cores'] })
  assert.deepEqual(judge(cpu([56, 20, 10]), defaults), {
    verdict: 'light', reasons: ['cpu overbooked 7.0x (load 56 on 8 cores): runs will be several times slower, expect timeouts and false test failures'],
  })
  assert.deepEqual(judge(cpu([10, 36.8, 20]), defaults), { verdict: 'light', reasons: ['cpu overbooked 4.6x for 5 minutes: anything started now will crawl', 'load 10 on 8 cores'] })
  assert.equal(judge(cpu([60, 30, 30]), defaults).verdict, 'light')
  assert.equal(judge(cpu([2, 40, 2]), mergeLimits(defaults, { light: { load5PerCore: 6 } })).verdict, 'go')
})

test('spinning processes are a note that leaves the verdict alone', () => {
  assert.deepEqual(judge({ ...healthy(), leftovers: { spinningCount: 2 } }, defaults), { verdict: 'go', reasons: ['note: 2 processes spinning for over 10 min (headroom procs)'] })
  assert.deepEqual(judge({ ...healthy(), leftovers: { spinningCount: 0 } }, defaults), { verdict: 'go', reasons: [] })
})

test('battery: a job runs only if minutes left cover it plus the stop floor', () => {
  const bat = m => ({ ...reading(), battery: { present: true, state: 'discharging', percent: 38, minutesRemaining: m } })
  const a = job('heavy')
  assert.deepEqual(go({ waiting: [a], reading: bat(60) }).admit, [a.id])
  const b = job('heavy')
  const d = go({ waiting: [b], reading: bat(35) })
  assert.deepEqual(d.admit, [])
  assert.equal(d.because[b.id], 'battery 35 min left, needs 10 + 30 min floor')
  assert.equal(d.blocked[b.id], 'mac')
  const c = job('heavy', { force: true })
  assert.deepEqual(go({ waiting: [c], reading: bat(35) }).admit, [c.id])
})

test('battery hold setting: heavy jobs wait below the chosen percent, light jobs do not', () => {
  const limits = mergeLimits(defaults, { hold: { batteryPercent: 40 } })
  const r = { ...reading(), battery: { present: true, state: 'discharging', percent: 35, minutesRemaining: 300 } }
  const h = job('heavy'), l = job('light')
  const d = decide({ reading: r, verdict: 'go', estimates: EST, limits, now: NOW, waiting: [h, l], running: [] })
  assert.deepEqual(d.admit, [l.id])
  assert.equal(d.because[h.id], 'battery 35%, heavy work held below 40% (your setting)')
  assert.deepEqual(go({ waiting: [job('heavy')], reading: r }).admit.length, 1)
})

test('incident 944: a stuck heavy job at the head lets later jobs that fit start; with nothing of Headroom running it runs alone', () => {
  const xcode = job('big', { queueWaitedS: 3110 }), l = job('light'), h = job('heavy')
  const r = run('light')
  const d = go({ waiting: [xcode, l, h], verdict: 'light', reading: reading(40), running: [r] })
  assert.deepEqual(d.admit, [l.id, h.id])
  assert.equal(d.blocked[xcode.id], 'stuck')
  assert.match(d.because[xcode.id], /^stuck: needs 2500 MB, room for \d+ MB even after Headroom jobs end$/)
  assert.equal(d.need[xcode.id].resource, 'memory')
  const ctx = { waiting: [xcode, l, h], running: [r], estimates: EST, decision: d, now: NOW }
  assert.equal(expectedWait(xcode, ctx), null)
  const idle = go({ waiting: [xcode, l, h], verdict: 'light', reading: reading(40) })
  assert.deepEqual(idle.admit, [xcode.id])
  assert.equal(idle.because[xcode.id], "alone: needs 2500 MB, room for 2048 MB; nothing else of Headroom's running; may swap")
  assert.equal(idle.because[l.id], 'a job too big to share is running alone')
})

test('incident 944: a stuck job sets no starvation; a merely queued one still does', () => {
  const stuck = job('big', { queueWaitedS: 900 }), l = job('light')
  assert.deepEqual(go({ waiting: [stuck, l], reading: reading(40), running: [run('light')] }).admit, [l.id])
  const queued = job('big', { queueWaitedS: 900 }), l2 = job('light'), h2 = job('heavy')
  const d = go({ waiting: [queued, l2, h2], reading: reading(42), running: [run('light')] })
  assert.equal(d.blocked[queued.id], 'queue')
  assert.deepEqual(d.admit, [])
  assert.match(d.because[l2.id], /^a heavy big job has waited 15m for its turn/)
  assert.equal(d.because[h2.id], 'behind an earlier heavy job')
  const ramp = run('light', { startedAt: NOW - 10_000, footMB: null })
  const q2 = job('big', { queueWaitedS: 900 })
  assert.equal(go({ waiting: [q2], reading: reading(46), running: [ramp] }).blocked[q2.id], 'queue')
})

test('memory holders: top 3 outside Headroom jobs, with the owning session when known', () => {
  const rows = [
    { pid: 10, ppid: 1, rssMB: 300, name: 'claude' },
    { pid: 11, ppid: 10, rssMB: 20, name: 'zsh' },
    { pid: 12, ppid: 11, rssMB: 30, name: 'node' },
    { pid: 13, ppid: 12, rssMB: 1800, name: 'swift-frontend' },
    { pid: 14, ppid: 11, rssMB: 900, name: 'node' },
  ]
  const groups = [{ name: 'swift-frontend', mb: 1800 }, { name: 'Simulator', mb: 1400 }, { name: 'node', mb: 1300 }, { name: 'claude', mb: 300 }]
  const sessions = [{ sid: 'abcdef1234567890', ppids: [10], project: 'ios', lastT: 1 }]
  const list = memHolders({ groups, rows, jobs: [{ pid: 12, childPid: 13 }], sessions })
  assert.deepEqual(list, [
    { name: 'Simulator', mb: 1400, session: null, project: null },
    { name: 'node', mb: 900, session: 'abcdef12', project: 'ios' },
    { name: 'node', mb: 370, session: null, project: null },
  ])
  assert.deepEqual(memHolders({ groups, rows, jobs: [], sessions: [] })[0], { name: 'swift-frontend', mb: 1800, session: null, project: null })
})

test('room counts what stayed available over the settle window: a spike alone does not admit, a steady level does', async () => {
  const { mkdtempSync, rmSync } = await import('node:fs')
  const os = (await import('node:os')).default
  const path = (await import('node:path')).default
  const { open, saveMemory, memoryFacts } = await import('../lib/store.mjs')
  const d = mkdtempSync(path.join(os.tmpdir(), 'headroom-steady-'))
  const db = open(d)
  const T = Date.now()
  const facts = (before, now) => {
    db.exec('DELETE FROM memhist')
    for (const [ago, mb] of before) saveMemory(db, T - ago * 1000, { availableMB: mb })
    return memoryFacts(db, { totalBytes: 8589934592, availableMB: now }, defaults, T)
  }
  const spike = facts([[25, 800], [15, 1200], [5, 1300]], 2803)
  assert.deepEqual([spike.steadyMB, spike.steadyWindowS, spike.availableMB], [1200, 20, 2803])
  const steady = facts([[15, 2700], [5, 2750]], 2803)
  assert.equal(steady.steadyMB, 2700)
  assert.equal(facts([], 2803).steadyMB, 2803)
  const running = { id: 1, type: 'other', heavy: false, priority: 0, arrivedAt: T - 60000, startedAt: T - 30000, footMB: 500 }
  const waiting = { id: 2, type: 'test-suite', heavy: true, priority: 0, arrivedAt: T - 1000 }
  const d2 = (m, w = waiting) => decide({ waiting: [w], running: [running], reading: { memory: m, cpu: { cores: 8 }, disk: { freeGB: 50 } }, verdict: 'go', limits: defaults, now: T })
  assert.deepEqual(d2(spike).admit, [])
  assert.equal(d2(spike).because[2], 'stuck: needs 500 MB, room for 307 MB even after Headroom jobs end')
  assert.deepEqual(d2(steady).admit, [2])
  assert.deepEqual(d2(spike, { ...waiting, force: true }).admit, [2])
  db.close()
  rmSync(d, { recursive: true, force: true })
})

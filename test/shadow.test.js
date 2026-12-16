import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { decide } from '../lib/admit.mjs'
import { defaults, mergeLimits } from '../lib/limits.mjs'

const LIM = mergeLimits(defaults, { queue: { reserveFreePercent: 15 } })
import { open, record, saveMemory } from '../lib/store.mjs'
import { buildLookup, saveShadow, shadowFor, shadowReport, shadowStep, shadowText, swapOnsets, windowState } from '../lib/shadow.mjs'
import { roundSizes, shownKey, waitLines } from '../lib/run.mjs'
import { stuckText } from '../lib/hook.mjs'

const NOW = 1_800_000_000_000
const MB = 2 ** 20
let dir
before(() => { dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-shadow-')) })
after(() => rmSync(dir, { recursive: true, force: true }))

const db = name => open(path.join(dir, name))
const EST = {
  xcode: { memMB: 3000, cpu: 2, minutes: 10, diskMB: 100, source: 'guess', basis: 'guess' },
  'suite/code': { memMB: 1500, cpu: 2, minutes: 5, diskMB: 100, source: 'measured', basis: '9 runs' },
  light: { memMB: 400, cpu: 1, minutes: 1, diskMB: 100, source: 'guess', basis: 'guess' },
}
const reading = freePercent => ({ memory: { totalBytes: 8000 * MB, freePercent, availableMB: 80 * freePercent, floorMB: 0 }, cpu: { cores: 8 }, disk: { freeGB: 50 } })
const job = (id, type, extra = {}) => ({ id, type, heavy: type !== 'light', priority: 0, arrivedAt: NOW - 60000 + id, project: 'code', ...extra })
const BUSY = [job(9, 'light', { startedAt: NOW - 30000, footMB: 400 })]
const LOOK = { medians: new Map([['suite/code', 900]]), failed: new Map([['xcode/ios', 2126]]), outside: new Map([['Build iOS', 1800]]) }

const deepFreeze = o => { if (o && typeof o === 'object' && !Object.isFrozen(o)) { Object.freeze(o); for (const v of Object.values(o)) deepFreeze(v) } return o }

test('shadow variants never change the real admit, because, blocked or need', () => {
  const waiting = [job(1, 'xcode', { project: 'ios', label: 'Build iOS' }), job(2, 'suite'), job(3, 'light')]
  const ctx = { waiting, running: BUSY, reading: reading(40), verdict: 'light', estimates: EST, limits: LIM, now: NOW }
  const real = decide(ctx)
  const frozen = deepFreeze(structuredClone({ ...ctx, decision: real }))
  const list = shadowFor({ ...frozen, look: LOOK })
  assert.ok(list.length > 0)
  assert.deepEqual(decide(frozen), real)
  assert.deepEqual(frozen.decision, real)
})

test('shadow records what each variant would admit while memory holds the job behind a running Headroom job', () => {
  const waiting = [job(1, 'xcode', { project: 'ios', label: 'Build iOS' })]
  const ctx = { waiting, running: BUSY, reading: reading(42), verdict: 'light', estimates: EST, limits: LIM, now: NOW, look: LOOK }
  const real = decide(ctx)
  assert.equal(real.blocked[1], 'stuck')
  const list = shadowFor({ ...ctx, decision: real })
  assert.deepEqual(list.map(s => [s.variant, s.estMB, s.roomMB, s.realEstMB, s.kind]), [
    ['measured', 2126, 2160, 3000, 'stuck'],
    ['reserve0', 3000, 3360, 3000, 'stuck'],
  ])
  const suite = [job(2, 'suite')]
  const ctx2 = { ...ctx, waiting: suite, running: [job(9, 'light', { startedAt: NOW - 30000, footMB: 400 })], reading: reading(31) }
  const d2 = decide(ctx2)
  assert.equal(d2.blocked[2], 'queue')
  assert.deepEqual(shadowFor({ ...ctx2, decision: d2 }).map(s => [s.variant, s.estMB, s.roomMB]), [['median', 900, 1280], ['reserve0', 1500, 2480]])
})

test('one shadow record per job per variant, however often it polls', () => {
  const d = db('once')
  const waiting = [job(1, 'xcode', { project: 'ios', label: 'Build iOS' })]
  const ctx = { waiting, running: BUSY, reading: reading(42), verdict: 'light', estimates: EST, limits: LIM, look: LOOK }
  for (let i = 0; i < 5; i++) {
    const c = { ...ctx, now: NOW + i * 5000 }
    saveShadow(d, shadowFor({ ...c, decision: decide(c) }), NOW + i * 5000)
  }
  const rows = d.prepare('SELECT variant, at FROM shadow ORDER BY variant').all()
  assert.deepEqual(rows.map(r => [r.variant, r.at]), [['measured', NOW], ['reserve0', NOW]])
  const again = { ...ctx, waiting: [{ ...waiting[0], arrivedAt: NOW + 1 }], now: NOW + 60000 }
  saveShadow(d, shadowFor({ ...again, decision: decide(again) }), NOW + 60000)
  assert.equal(d.prepare('SELECT COUNT(*) AS n FROM shadow').get().n, 4)
  d.close()
})

test('shadowStep does nothing when no job waits on memory', () => {
  const d = db('idle')
  const ctx = { waiting: [job(1, 'light')], running: [], reading: reading(60), verdict: 'go', estimates: EST, limits: LIM, now: NOW }
  assert.equal(shadowStep(d, { ...ctx, decision: decide(ctx) }), 0)
  d.close()
})

test('memory history keeps 14 days and prunes older rows', () => {
  const d = db('hist')
  const day = 86400000
  saveMemory(d, NOW - 20 * day, { freePercent: 50, swapUsedMB: 100, swapouts: 1, pressureLevel: 1 })
  saveMemory(d, NOW - 13 * day, { freePercent: 40, swapUsedMB: 200, swapouts: 2, pageouts: 7, pressureLevel: 2 })
  saveMemory(d, NOW, { freePercent: 30, swapUsedMB: 300, swapouts: 3, pressureLevel: 1 })
  assert.deepEqual(d.prepare('SELECT at, free_pct, swap_mb, swapouts, pageouts, pressure FROM memhist ORDER BY at').all().map(r => ({ ...r })), [
    { at: NOW - 13 * day, free_pct: 40, swap_mb: 200, swapouts: 2, pageouts: 7, pressure: 2 },
    { at: NOW, free_pct: 30, swap_mb: 300, swapouts: 3, pageouts: null, pressure: 1 },
  ])
  d.close()
})

test('swap onsets: free % where swapouts start rising, gaps reset', () => {
  const rows = [
    { at: 0, free_pct: 40, swapouts: 100 }, { at: 30000, free_pct: 30, swapouts: 100 }, { at: 60000, free_pct: 20, swapouts: 150 },
    { at: 90000, free_pct: 18, swapouts: 160 }, { at: 120000, free_pct: 35, swapouts: 160 }, { at: 150000, free_pct: 25, swapouts: 170 },
    { at: 900000, free_pct: 10, swapouts: 180 }, { at: 930000, free_pct: 12, swap_mb: 1, swapouts: null }, { at: 960000, free_pct: 12, swap_mb: 2, swapouts: null },
  ]
  assert.deepEqual(swapOnsets(rows), { n: 3, p10: 12, median: 30, intervals: 6, growing: 4 })
  assert.deepEqual(windowState([{ free_pct: 30, swap_mb: 100, swapouts: 5, pressure: 1 }, { free_pct: 12, swap_mb: 400.25, swapouts: 9, pressure: 2 }]),
    { n: 2, minFree: 12, maxPressure: 2, swapGrewMB: 300.3, swapouts: 4 })
})

test('report: earlier starts, minutes saved, overruns and the Mac in that window', () => {
  const d = db('report')
  const job1 = { id: 7, arrived_at: NOW - 600000, type: 'xcode', project: 'ios', started_at: NOW, label: null }
  const job2 = { id: 8, arrived_at: NOW - 300000, type: 'suite', project: 'code', started_at: NOW + 120000 }
  record(d, job1, { status: 'done', endedAt: NOW + 300000, durationS: 300, peakMB: 2400, cpuS: 1, exitCode: 0 })
  record(d, job2, { status: 'done', endedAt: NOW + 180000, durationS: 60, peakMB: 800, cpuS: 1, exitCode: 0 })
  d.prepare("INSERT INTO jobs (id, state, type, heavy, pid, arrived_at, heartbeat) VALUES (9, 'waiting', 'xcode', 1, 1, ?, ?)").run(NOW - 1000, NOW)
  saveShadow(d, [
    { jobId: 7, arrivedAt: NOW - 600000, variant: 'measured', at: NOW - 540000, roomMB: 2200, estMB: 2126, realEstMB: 3000, type: 'xcode', project: 'ios', kind: 'stuck' },
    { jobId: 7, arrivedAt: NOW - 600000, variant: 'reserve0', at: NOW - 480000, roomMB: 3000, estMB: 3000, realEstMB: 3000, type: 'xcode', project: 'ios', kind: 'stuck' },
    { jobId: 8, arrivedAt: NOW - 300000, variant: 'median', at: NOW - 240000, roomMB: 1000, estMB: 900, realEstMB: 1500, type: 'suite', project: 'code', kind: 'queue' },
    { jobId: 9, arrivedAt: NOW - 1000, variant: 'median', at: NOW - 500, roomMB: 1000, estMB: 900, realEstMB: 1500, type: 'xcode', project: 'ios', kind: 'queue' },
    { jobId: 5, arrivedAt: NOW - 9000, variant: 'median', at: NOW - 8000, roomMB: 1000, estMB: 900, realEstMB: 1500, type: 'xcode', project: 'ios', kind: 'queue' },
  ], NOW)
  saveMemory(d, NOW - 540000, { freePercent: 28, swapUsedMB: 1000, swapouts: 10, pressureLevel: 1 })
  saveMemory(d, NOW - 400000, { freePercent: 17, swapUsedMB: 1500, swapouts: 90, pressureLevel: 2 })
  saveMemory(d, NOW - 240000, { freePercent: 20, swapUsedMB: 1600, swapouts: 95, pressureLevel: 2 })
  const r = shadowReport(d, defaults, NOW)
  const v = Object.fromEntries(r.variants.map(x => [x.variant, x]))
  assert.deepEqual([v.measured.jobs, v.measured.earlier, v.measured.savedMin, v.measured.overran], [1, 1, 9, 1])
  assert.deepEqual(v.measured.list[0].mac, { n: 3, minFree: 17, maxPressure: 2, swapGrewMB: 600, swapouts: 85 })
  assert.deepEqual([v.reserve0.jobs, v.reserve0.savedMin, v.reserve0.overran], [1, 8, 0])
  assert.deepEqual([v.median.jobs, v.median.earlier, v.median.savedMin, v.median.overran, v.median.waiting, v.median.gone], [3, 1, 6, 0, 1, 1])
  const text = shadowText(r)
  assert.match(text, /^variant\s+jobs\s+earlier\s+saved_min\s+overran\s+waiting\s+gone\nmeasured\s+1\s+1\s+9\s+1\s+0\s+0$/m)
  assert.match(text, /^measured\s+1\s+xcode\s+ios\s+2200\s+2126\s+2400\s+17\s+600\s+85\s+2$/m)
  assert.match(text, /^swap_onset/m)
  d.close()
})

test('measured lookup: outside peaks by command name, failed runs by type and project, medians', () => {
  const d = db('lookup')
  mkdirSync(path.join(dir, 'lookup', 'now'), { recursive: true })
  writeFileSync(path.join(dir, 'lookup', 'now', 'sess-1'), '1797251185 3942 Build iOS\t: =toolu_a - 0\n1797251195 3942 Build iOS\t: =toolu_b - 0\n1797251199 3942 Build iOS\t: =toolu_c - 0\n')
  const ins = d.prepare('INSERT INTO cmdpeaks (id, session, peak_mb, peak_cpu, seen_at, headroom) VALUES (?, ?, ?, 1, ?, ?)')
  ins.run('toolu_a', 'sess-1', 1700, NOW, 0)
  ins.run('toolu_b', 'sess-1', 1900, NOW, 0)
  ins.run('toolu_c', 'sess-1', 60, NOW, 1)
  for (const [peakMB, exitCode] of [[1000, 0], [1200, 0], [2000, 0], [2126, 65]]) record(d, { id: 1, arrived_at: NOW, type: 'xcode', project: 'ios', started_at: NOW }, { status: 'done', durationS: 1, peakMB, cpuS: 1, exitCode })
  const look = buildLookup(d, defaults)
  assert.equal(look.outside.get('Build iOS'), 1900)
  assert.equal(look.failed.get('xcode/ios'), 2126)
  assert.equal(look.medians.get('xcode/ios'), 1200)
  d.close()
})

test('wait lines reprint when the kind of reason changes, not its numbers; sizes in 0.1 GB', () => {
  const j = { id: 4, type: 'xcode', heavy: true, project: 'ios', arrivedAt: NOW }
  const ctx = (afterMB, because = 'x') => ({ waiting: [j], running: [], estimates: EST, now: NOW,
    decision: { admit: [], because: { 4: because }, blocked: { 4: 'stuck' }, need: { 4: { resource: 'memory', needMB: 3000, roomMB: afterMB, afterMB } } } })
  assert.equal(shownKey(j, ctx(1234)), shownKey(j, ctx(1249)))
  assert.equal(shownKey(j, ctx(1234, 'stuck: needs 3000 MB, room for 1234 MB even after Headroom jobs end')), shownKey(j, ctx(1500, 'stuck: needs 3000 MB, room for 1500 MB even after Headroom jobs end')))
  assert.equal(waitLines(j, ctx(1234))[0], 'headroom: stuck: needs 3.0 GB (guess), room 1.2 GB even after Headroom jobs end')
  const queued = b => ({ ...ctx(0), decision: { admit: [], because: { 4: b }, blocked: { 4: 'queue' }, need: {} } })
  assert.equal(shownKey(j, queued('needs 1500 MB, room for 1238 MB')), shownKey(j, queued('needs 1500 MB, room for 1241 MB')))
  assert.equal(shownKey(j, queued('needs 1500 MB, room for 1238 MB')), shownKey(j, queued('needs 1500 MB, room for 1338 MB')))
  assert.notEqual(shownKey(j, queued('needs 1500 MB, room for 1238 MB')), shownKey(j, queued('behind an earlier heavy job')))
  assert.notEqual(shownKey(j, ctx(1234, 'needs 1500 MB, room for 1238 MB')), shownKey(j, queued('needs 1500 MB, room for 1238 MB')))
  assert.equal(roundSizes('needs 1500 MB, room for 1238 MB'), 'needs 1.5 GB, room for 1.2 GB')
})

test('hook names a stuck wait with its need', () => {
  assert.equal(stuckText({ resource: 'memory', needMB: 3000, roomMB: 900, afterMB: 1234 }), 'stuck: needs 3.0 GB, room 1.2 GB even after Headroom jobs end')
  assert.equal(stuckText({ resource: 'disk', needMB: 60000, roomMB: 0, afterMB: -5 }), 'stuck: needs 60.0 GB disk, free above the floor 0.0 GB even after Headroom jobs end')
})

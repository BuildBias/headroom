import { readdirSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { baseRoom, charge, decide, estOf } from './admit.mjs'
import { median, percentile, projectKey } from './estimate.mjs'
import { plural } from './format.mjs'
import { NOW_DIR, parseNames } from './now.mjs'
import { runs, tx } from './store.mjs'
import { MEMORY_HISTORY, SHADOW } from './limits.mjs'

const MB = 2 ** 20
const DAY = 86400000
const HELD = new Set(['queue', 'mac', 'stuck'])
const FILE = /^[A-Za-z0-9_-]{1,64}$/
const round1 = v => (v == null ? null : Math.round(v * 10) / 10)

export const memoryHeld = d => Object.keys(d.need ?? {}).map(Number).filter(id => d.need[id].resource === 'memory' && HELD.has(d.blocked[id]))

function namesOf(dir) {
  const out = new Map()
  let files = []
  try { files = readdirSync(dir) } catch {}
  for (const f of files) {
    if (!FILE.test(f)) continue
    try { for (const r of parseNames(readFileSync(path.join(dir, f), 'utf8'))) if (r.u && r.name) out.set(r.u, r.name) } catch {}
  }
  return out
}

export function buildLookup(db, limits) {
  const medians = new Map(), failed = new Map(), outside = new Map()
  for (const [type, t] of Object.entries(runs(db, limits))) {
    for (const [p, r] of Object.entries(t.projects)) {
      const m = median(r.ok.map(x => x.peakMB))
      if (m != null) medians.set(projectKey(type, p), m)
    }
  }
  for (const r of db.prepare(`SELECT type, project, MAX(peak_mb) AS mb FROM ledger
    WHERE NOT (status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0) AND peak_mb > 0 GROUP BY type, project`).all())
    failed.set(projectKey(r.type, r.project), r.mb)
  const names = namesOf(path.join(db.dir, NOW_DIR))
  if (names.size) {
    for (const c of db.prepare('SELECT id, peak_mb AS mb FROM cmdpeaks WHERE headroom = 0 AND peak_mb > 0').all()) {
      const n = names.get(c.id)
      if (n) outside.set(n, Math.max(outside.get(n) ?? 0, c.mb))
    }
  }
  return { medians, failed, outside }
}

const cache = new Map()
export function lookupFor(db, limits, now = Date.now()) {
  const hit = cache.get(db.dir)
  if (hit && now - hit.at < SHADOW.lookupSeconds * 1000) return hit.look
  const look = buildLookup(db, limits)
  cache.set(db.dir, { at: now, look })
  return look
}

export function variantMem(v, j, e, look) {
  if (v.estimate === 'median') return e.source === 'measured' ? look.medians.get(projectKey(j.type, j.project)) ?? null : null
  if (v.estimate === 'measured') {
    if (e.source === 'measured') return null
    const peaks = [j.label ? look.outside.get(j.label) : null, look.failed.get(projectKey(j.type, j.project))].filter(x => x != null)
    return peaks.length ? Math.max(...peaks) : null
  }
  return null
}

export function variantDecide(v, { waiting, running, reading, verdict, estimates, limits, now, look }) {
  const lim = v.queue ? { ...limits, queue: { ...limits.queue, ...v.queue } } : limits
  const mem = new Map()
  let ests = estimates, w = waiting, r = running
  if (v.estimate) {
    ests = { ...estimates }
    const swap = j => {
      const e = estOf(estimates, j)
      const m = variantMem(v, j, e, look)
      if (m == null) return j
      const p = `\u0000shadow${j.id}`
      ests[projectKey(j.type, p)] = { ...e, memMB: m, source: 'measured' }
      mem.set(j.id, m)
      return { ...j, project: p }
    }
    w = waiting.map(swap)
    r = running.map(swap)
  }
  const decision = decide({ waiting: w, running: r, reading, verdict, estimates: ests, limits: lim, now })
  const memOf = j => mem.get(j.id) ?? estOf(estimates, j).memMB
  return { decision, memOf, limits: lim }
}

export function roomAt(id, { decision, memOf, limits }, { waiting, running, reading }) {
  let room = baseRoom(reading?.memory, limits.queue)
  if (room == null) return null
  for (const j of running) if (decision.running?.[j.id]?.counted) room -= charge(j, memOf(j))
  const byId = new Map(waiting.map(j => [j.id, j]))
  for (const a of decision.admit) {
    if (a === id) break
    room -= memOf(byId.get(a))
  }
  return Math.round(room)
}

export function onsetMB(rows, gapMs = MEMORY_HISTORY.gapSeconds * 1000) {
  const grows = (a, b) => b.at - a.at > gapMs || a.swapouts == null || b.swapouts == null || b.swapouts < a.swapouts ? null : b.swapouts > a.swapouts
  const n = rows.length
  if (n < 2 || grows(rows[n - 2], rows[n - 1]) !== true || rows[n - 2].avail_mb == null) return null
  if (n >= 3 && grows(rows[n - 3], rows[n - 2]) === true) return null
  return rows[n - 2].avail_mb
}

export function withFloor(m, onsets, since, windowS, low = null, settleS = MEMORY_HISTORY.settleSeconds) {
  const h = MEMORY_HISTORY, p = percentile(onsets, h.floorPercentile)
  const floor = p == null
    ? { floorMB: m.totalBytes ? Math.round(m.totalBytes / MB * h.floorFallbackPercent / 100) : null, floorBasis: `${h.floorFallbackPercent}% of memory, no swap onset yet` }
    : { floorMB: Math.round(p), floorBasis: `p${h.floorPercentile} of ${plural(onsets.length, 'swap onset')}` }
  const steady = m.availableMB == null ? {} : { steadyMB: low == null ? m.availableMB : Math.min(low, m.availableMB), steadyWindowS: settleS }
  return { ...m, ...floor, ...steady, swapping: since != null && m.swapouts != null && m.swapouts > since, swapWindowS: windowS }
}

export function shadowFor(ctx, variants = SHADOW.variants) {
  const held = memoryHeld(ctx.decision)
  if (!held.length) return []
  const out = []
  for (const v of variants) {
    const vd = variantDecide(v, ctx)
    for (const id of held) {
      if (!vd.decision.admit.includes(id)) continue
      const j = ctx.waiting.find(x => x.id === id)
      if (!j) continue
      out.push({
        jobId: id, arrivedAt: j.arrivedAt, variant: v.name, at: ctx.now, roomMB: roomAt(id, vd, ctx), estMB: round1(vd.memOf(j)),
        realEstMB: ctx.decision.need[id].needMB, type: j.type, project: j.project ?? null, kind: ctx.decision.blocked[id],
      })
    }
  }
  return out
}

export function saveShadow(db, list, now = Date.now(), keepMs = SHADOW.keepDays * DAY) {
  if (!list.length) return 0
  return tx(db, () => {
    const ins = db.prepare(`INSERT OR IGNORE INTO shadow (job_id, arrived_at, variant, at, room_mb, est_mb, real_est_mb, type, project, kind)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
    let n = 0
    for (const s of list) n += Number(ins.run(s.jobId, s.arrivedAt, s.variant, s.at, s.roomMB, s.estMB, s.realEstMB, s.type, s.project, s.kind).changes)
    db.prepare('DELETE FROM shadow WHERE at < ?').run(now - keepMs)
    return n
  })
}

export function shadowStep(db, ctx) {
  if (!memoryHeld(ctx.decision).length) return 0
  return saveShadow(db, shadowFor({ ...ctx, look: lookupFor(db, ctx.limits, ctx.now) }), ctx.now)
}

export function windowState(rows) {
  if (!rows.length) return { n: 0, minFree: null, maxPressure: null, swapGrewMB: null, swapouts: null }
  const vals = k => rows.map(r => r[k]).filter(v => v != null)
  const first = k => rows.find(r => r[k] != null)?.[k], last = k => rows.findLast(r => r[k] != null)?.[k]
  const delta = k => (first(k) == null || last(k) == null ? null : last(k) - first(k))
  const so = delta('swapouts')
  return {
    n: rows.length, minFree: vals('free_pct').length ? Math.min(...vals('free_pct')) : null, maxPressure: vals('pressure').length ? Math.max(...vals('pressure')) : null,
    swapGrewMB: round1(delta('swap_mb')), swapouts: so == null || so < 0 ? null : so,
  }
}

export function swapOnsets(rows, gapMs = MEMORY_HISTORY.gapSeconds * 1000) {
  const at = []
  let prevGrow = false, intervals = 0, growing = 0
  for (let i = 1; i < rows.length; i++) {
    const a = rows[i - 1], b = rows[i]
    if (b.at - a.at > gapMs) { prevGrow = false; continue }
    let grow
    if (a.swapouts != null && b.swapouts != null && b.swapouts >= a.swapouts) grow = b.swapouts > a.swapouts
    else if (a.swap_mb != null && b.swap_mb != null) grow = b.swap_mb > a.swap_mb
    else { prevGrow = false; continue }
    intervals++
    if (grow) growing++
    if (grow && !prevGrow && a.free_pct != null) at.push(a.free_pct)
    prevGrow = grow
  }
  return { n: at.length, p10: percentile(at, 10), median: median(at), intervals, growing }
}

export function shadowReport(db, limits, now = Date.now()) {
  const list = db.prepare(`SELECT s.job_id AS jobId, s.arrived_at AS arrivedAt, s.variant, s.at, s.room_mb AS roomMB, s.est_mb AS estMB, s.real_est_mb AS realEstMB,
    s.type, s.project, s.kind, l.id AS runId, l.started_at AS startedAt, l.duration_s AS durationS, l.peak_mb AS peakMB, l.status, l.exit_code AS exitCode
    FROM shadow s LEFT JOIN ledger l ON l.job_id = s.job_id AND l.job_arrived_at = s.arrived_at ORDER BY s.at`).all()
  const waiting = new Set(db.prepare('SELECT id, arrived_at FROM jobs').all().map(j => `${j.id}/${j.arrived_at}`))
  const mem = db.prepare('SELECT at, free_pct, swap_mb, swapouts, pageouts, pressure FROM memhist WHERE at >= ? AND at <= ? ORDER BY at')
  const names = [...new Set([...SHADOW.variants.map(v => v.name), ...list.map(s => s.variant)])]
  const variants = names.map(name => {
    const rows = list.filter(s => s.variant === name)
    const jobs = rows.map(s => {
      const start = s.startedAt ? Date.parse(s.startedAt) : null
      const state = start != null ? 'ran' : waiting.has(`${s.jobId}/${s.arrivedAt}`) ? 'waiting' : 'gone'
      const savedMin = start == null ? null : round1(Math.max(0, start - s.at) / 60000)
      const overran = start != null && s.peakMB != null && s.roomMB != null ? s.peakMB > s.roomMB : null
      const until = s.at + (s.durationS != null ? s.durationS * 1000 : 0)
      return { ...s, state, savedMin, overran, mac: start == null ? null : windowState(mem.all(s.at, until)) }
    })
    const ran = jobs.filter(j => j.state === 'ran')
    return {
      variant: name, jobs: jobs.length, earlier: ran.filter(j => j.savedMin > 0).length, savedMin: round1(ran.reduce((t, j) => t + (j.savedMin ?? 0), 0)),
      overran: ran.filter(j => j.overran).length, waiting: jobs.filter(j => j.state === 'waiting').length, gone: jobs.filter(j => j.state === 'gone').length, list: jobs,
    }
  })
  const hist = db.prepare('SELECT at, free_pct, swap_mb, swapouts, pressure FROM memhist ORDER BY at').all()
  return {
    since: hist[0]?.at ? new Date(hist[0].at).toISOString() : null, readings: hist.length, variants,
    swapOnset: { ...swapOnsets(hist), reserveFreePercent: limits.queue.reserveFreePercent },
  }
}

const cols = (rows, right = []) => {
  const w = rows[0].map((_, i) => Math.max(...rows.map(r => String(r[i]).length)))
  return rows.map(r => r.map((c, i) => (right.includes(i) ? String(c).padStart(w[i]) : String(c).padEnd(w[i]))).join('  ').trimEnd()).join('\n')
}
const dash = v => (v == null ? '-' : v)

export function shadowText(d) {
  const out = [cols([['variant', 'jobs', 'earlier', 'saved_min', 'overran', 'waiting', 'gone'],
    ...d.variants.map(v => [v.variant, v.jobs, v.earlier, v.savedMin, v.overran, v.waiting, v.gone])], [1, 2, 3, 4, 5, 6])]
  const over = d.variants.flatMap(v => v.list.filter(j => j.overran).map(j => ({ ...j, variant: v.variant })))
  if (over.length) {
    out.push('', cols([['overran', 'job', 'type', 'project', 'room_MB', 'est_MB', 'peak_MB', 'min_free%', 'swap+MB', 'swapouts+', 'pressure'],
      ...over.map(j => [j.variant, j.runId, j.type, dash(j.project), j.roomMB, j.estMB, j.peakMB, dash(j.mac?.minFree), dash(j.mac?.swapGrewMB), dash(j.mac?.swapouts), dash(j.mac?.maxPressure)])],
    [1, 4, 5, 6, 7, 8, 9, 10]))
  }
  const s = d.swapOnset
  out.push('', cols([['swap_onset', 'n', 'p10_free%', 'median_free%', 'growing', 'reserve%', 'readings', 'since'],
    ['', s.n, dash(s.p10), dash(s.median), `${s.growing}/${s.intervals}`, s.reserveFreePercent, d.readings, dash(d.since?.slice(0, 16))]], [1, 2, 3, 5, 6]))
  return out.join('\n')
}

import http from 'node:http'
import { readFileSync, statSync } from 'node:fs'
import path from 'node:path'
import { decide } from './admit.mjs'
import { adjust, slowdown } from './estimate.mjs'
import { alive, history, loadEstimates, open, queue, reading, rows, today } from './store.mjs'
import { agentList, leftAlive, memoryHolders, runningRow, waitingRows } from './board.mjs'
import { leftBehind } from './report.mjs'
import { keptFolders } from './residue.mjs'
import { roughSpan } from './format.mjs'
import { cut } from './procs.mjs'
import { active, noteJson, touch } from './notes.mjs'
import { SUB_ID, subwork } from './subwork.mjs'

export const CSP = "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'"
const FRESH_MS = 4000
const KEPT_MS = 60000
const HOUR = 3600000
const TOP = 8

const sid = s => (s ? String(s).slice(0, 8) : null)
const base = cut
const woke = dir => { try { return statSync(path.join(dir, 'wake')).mtimeMs } catch { return 0 } }
const procRow = p => ({ name: base(p.name), count: p.count, mb: p.mb, cpu: p.cpu })

function job(j) {
  const { id, type, label, project, session, forced, orphan, elapsedS, remainingS, quietSeconds, overdue, usualS, usualIsGuess, peakMB, heavy } = j
  return { id, state: j.state ?? 'running', type, label: label ?? null, project, session: sid(session), forced, orphan, elapsedS, remainingS, quietSeconds, overdue, usualS, usualIsGuess, peakMB, heavy: !!heavy }
}

function lastRuns(db) {
  return rows(db, '', [], TOP).map(r => ({
    id: r.id, type: r.type, label: r.label ?? null, project: r.project, endedAt: r.endedAt, status: r.status, exitCode: r.exitCode, signal: r.signal, stoppedBy: r.stoppedBy,
    forced: r.forced, overdue: r.overdue, tookS: r.durationS, usualS: r.estMinutes == null ? null : Math.round(r.estMinutes * 60),
    usualIsGuess: !r.estBasis || r.estBasis.startsWith('guess'), peakMB: r.peakMB, leftMB: leftBehind(r), instantFail: r.instantFail,
  }))
}

function keptSummary(db, limits) {
  const capped = { ...limits, queue: { ...limits.queue, walkSeconds: Math.min(0.5, limits.queue.walkSeconds) } }
  const list = keptFolders(db, capped)
  return { count: list.length, mb: Math.round(list.reduce((s, f) => s + (f.mb ?? 0), 0) * 10) / 10, atLeast: list.some(f => f.atLeast) }
}

export async function state(db, limits, types, { kept } = {}) {
  const lim = { ...limits, queue: { ...limits.queue, readingMaxAgeSeconds: Math.min(FRESH_MS / 1000, limits.queue.readingMaxAgeSeconds) } }
  const r = await reading(db, lim, { net: true })
  const now = Date.now()
  const q = queue(db)
  const live = j => alive(j.pid) || (j.state === 'running' && alive(j.childPid))
  const waiting = q.waiting.filter(j => alive(j.pid)), running = q.running.filter(live), finishing = q.finishing.filter(live)
  const estimates = adjust(loadEstimates(db, types, limits), slowdown(r.readings, limits.queue.maxSlowdown))
  const decision = decide({ waiting, running, reading: r.readings, verdict: r.verdict, estimates, limits, now })
  const st = { now, waiting, running, estimates, decision, reading: r }
  const p = r.readings.processes, lo = r.readings.leftovers
  const h = history(db, now - HOUR)
  let notes = []
  try {
    touch(db, now)
    notes = active(db, { everything: true, now }).map(n => noteJson(n, now))
  } catch {}
  const { memory = null, cpu = null, disk = null, battery = null, thermal = null, network = null, gpu = null } = r.readings
  return {
    at: r.at,
    now,
    verdict: r.verdict,
    reasons: r.reasons,
    limits: { stop: limits.stop, light: limits.light, queue: { pollSeconds: limits.queue.pollSeconds, overdueFactor: limits.queue.overdueFactor, overdueMinSeconds: limits.queue.overdueMinSeconds, tmpKeepHours: limits.queue.tmpKeepHours } },
    readings: { memory, cpu, disk, battery, thermal, network, gpu },
    errors: r.errors ?? {},
    notes,
    headroom: {
      running: [...running, ...finishing].map(j => job({ ...runningRow(j, st, limits.queue), state: j.state })),
      waiting: waitingRows(st).map(w => ({ id: w.id, position: w.position, type: w.type, label: w.label ?? null, project: w.project, session: sid(w.session), priority: w.priority, waitedS: w.waitedS, startsInS: w.startsInS, why: w.why, blocked: w.blocked, need: w.need, heavy: !!(waiting.find(x => x.id === w.id) || {}).heavy })),
      holders: memoryHolders(st, db.dir, [...waiting, ...running, ...finishing]),
      leftBehind: leftAlive(db, now).map(l => ({ id: l.id, type: l.type, label: l.label ?? null, project: l.project, session: sid(l.session), endedAt: l.endedAt, procs: l.procs.map(x => ({ name: base(x.name), pid: x.pid })) })),
      timesScaled: Object.values(estimates)[0]?.factor ?? 1,
    },
    processes: {
      byMemory: (p?.groups?.memory ?? []).slice(0, TOP).map(procRow),
      byCpu: (p?.groups?.cpu ?? []).slice(0, TOP).map(procRow),
      byNet: Array.isArray(p?.byNet) ? p.byNet.map(x => ({ name: base(x.name), count: x.count, inBps: x.inBps, outBps: x.outBps })) : null,
      leftovers: lo ? {
        spinningCount: lo.spinningCount, cores: lo.cores, loopCount: lo.loopCount, oldestS: lo.oldestS,
        longLived: (lo.longLived ?? []).map(x => ({ name: base(x.name), ageS: x.ageS, mb: x.mb })),
      } : null,
    },
    agents: agentList(r, db.dir, [...waiting, ...running, ...finishing], db),
    last: lastRuns(db),
    today: today(db, now),
    history: { at: h.map(x => x.at), memoryFree: h.map(x => x.memoryFree), loadPerCore: h.map(x => x.loadPerCore), freeGB: h.map(x => x.freeGB) },
    kept: kept ?? null,
  }
}

export function serve({ port, stay = false, limits, types, host = '127.0.0.1' }) {
  const page = readFileSync(new URL('./view.html', import.meta.url))
  const db = open()
  const idleS = Number(process.env.HEADROOM_VIEW_IDLE_SECONDS) || 900
  let hosts = new Set()
  let idle = null, cached = null, pending = null, kept = null
  const quit = () => {
    process.stdout.write(`headroom: view stopped after ${roughSpan(idleS)} without a request\n`)
    server.close()
    try { db.close() } catch {}
    process.exit(0)
  }
  const arm = () => {
    if (stay) return
    clearTimeout(idle)
    idle = setTimeout(quit, idleS * 1000)
  }
  const body = () => {
    const t = Date.now()
    if (cached && t - cached.t < FRESH_MS && woke(db.dir) < cached.t) return Promise.resolve(cached.body)
    pending ??= (async () => {
      try {
        if (!kept || t - kept.t >= KEPT_MS) kept = { t, v: keptSummary(db, limits) }
        const s = await state(db, limits, types, { kept: kept.v })
        cached = { t, body: JSON.stringify(s) }
        return cached.body
      } finally {
        pending = null
      }
    })()
    return pending
  }
  const server = http.createServer(async (req, res) => {
    const send = (code, type, data, extra = {}) => {
      res.writeHead(code, {
        'Content-Type': type, 'Content-Length': Buffer.byteLength(data), 'Cache-Control': 'no-store', 'Content-Security-Policy': CSP,
        'X-Content-Type-Options': 'nosniff', 'X-Frame-Options': 'DENY', 'Referrer-Policy': 'no-referrer', ...extra,
      })
      res.end(data)
    }
    const text = 'text/plain; charset=utf-8'
    if (!hosts.has(req.headers.host ?? '')) return send(403, text, 'wrong host\n')
    arm()
    if (req.method !== 'GET') return send(405, text, 'GET only\n', { Allow: 'GET' })
    const p = (req.url ?? '').split('?')[0]
    if (p === '/') return send(200, 'text/html; charset=utf-8', page)
    const json = 'application/json; charset=utf-8'
    if (p === '/api/subagent') {
      const id = new URLSearchParams((req.url ?? '').slice(p.length + 1)).get('id') ?? ''
      if (!SUB_ID.test(id)) return send(400, text, 'bad id\n')
      let w
      try {
        w = subwork(db, id)
      } catch {
        return send(500, json, JSON.stringify({ error: 'could not read the subagent' }))
      }
      return w ? send(200, json, JSON.stringify(w)) : send(404, text, 'not found\n')
    }
    if (p !== '/api/state') return send(404, text, 'not found\n')
    try {
      send(200, 'application/json; charset=utf-8', await body())
    } catch (e) {
      process.stderr.write(`headroom: view could not read the state: ${String(e?.message ?? e).split('\n')[0].slice(0, 160)}\n`)
      send(500, 'application/json; charset=utf-8', JSON.stringify({ error: 'could not read the state' }))
    }
  })
  server.on('error', e => {
    process.stderr.write(e.code === 'EADDRINUSE' ? `headroom: port ${port} is taken; try headroom view --port N\n` : `headroom: view could not start: ${e.message}\n`)
    process.exit(1)
  })
  server.listen(port, host, () => {
    const real = server.address().port
    hosts = new Set([`127.0.0.1:${real}`, `localhost:${real}`])
    process.stdout.write(`http://${host}:${real}/\n`)
    arm()
  })
  return server
}

import { agents } from './procs.mjs'
import { sessionFacts } from './sessions.mjs'
import { RECENT } from './limits.mjs'

const round1 = v => Math.round(v * 10) / 10
const DAY = 86400000
const HEADROOM_SLACK_MS = 5000

export function recordPeaks(db, rows, at, sessions = null, jobs = []) {
  const live = new Set(rows.map(r => r.pid))
  const list = sessions ?? sessionFacts(db.dir, { live: pid => live.has(pid), now: at })
  const seen = []
  agents(rows, jobs, { at, sessions: list, recent: (f, running) => { for (const c of running) if (c.id && c.count) seen.push({ ...c, sid: c.sid ?? f?.sid ?? null }) } })
  db.exec('BEGIN IMMEDIATE')
  try {
    const up = db.prepare(`INSERT INTO cmdpeaks (id, session, peak_mb, peak_cpu, seen_at, headroom) VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT (id) DO UPDATE SET peak_mb = MAX(peak_mb, excluded.peak_mb), peak_cpu = MAX(peak_cpu, excluded.peak_cpu), seen_at = excluded.seen_at, headroom = MAX(COALESCE(headroom, 0), excluded.headroom)`)
    for (const c of seen) up.run(c.id, c.sid, round1(c.mb), round1(c.cpu), at, c.headroom ? 1 : 0)
    db.prepare('DELETE FROM cmdpeaks WHERE seen_at < ?').run(at - DAY)
    db.exec('COMMIT')
  } catch (e) {
    db.exec('ROLLBACK')
    throw e
  }
  return seen.length
}

export function recentLookup(db, now = Date.now()) {
  const since = now - RECENT.hours * 3600000 - DAY
  let peaks = []
  try { peaks = db.prepare('SELECT id, peak_mb AS mb, peak_cpu AS cpu, seen_at AS seenAt FROM cmdpeaks WHERE seen_at >= ?').all(since) } catch {}
  const runs = db.prepare(`SELECT id, type, session, duration_s AS durationS, peak_mb AS peakMB, started_at AS startedAt, ended_at AS endedAt
    FROM ledger WHERE ended_at >= ? AND session IS NOT NULL`).all(new Date(since).toISOString())
    .map(r => ({ ...r, start: r.startedAt ? Date.parse(r.startedAt) : null, end: Date.parse(r.endedAt) }))
  return { peaks: new Map(peaks.map(p => [p.id, p])), runs }
}

function headroomRun(runs, sid, startedAt, endedAt) {
  const fits = runs.filter(r => r.session === sid && r.end >= startedAt && r.end <= endedAt + HEADROOM_SLACK_MS && (r.start == null || r.start >= startedAt - HEADROOM_SLACK_MS))
  return fits.sort((a, b) => b.end - a.end)[0] ?? null
}

export function recentOf(f, running, look, now = Date.now()) {
  const out = { main: [], subs: new Map() }
  if (!f) return out
  const live = new Set(running.map(c => c.id).filter(Boolean))
  const items = []
  const done = new Set()
  for (const r of f.records) {
    if (!r.u || live.has(r.u) || done.has(r.u)) continue
    const startedAt = r.t * 1000
    const p = look.peaks.get(r.u) ?? null
    let endedAt, tookS, failed = false
    if (r.bg) {
      if (!p) continue
      endedAt = p.seenAt
      tookS = (endedAt - startedAt) / 1000
    } else {
      const e = f.ends.get(r.u)
      if (!e) continue
      endedAt = e.t * 1000
      failed = e.event === 'PostToolUseFailure'
      tookS = e.durationMs != null ? e.durationMs / 1000 : (endedAt - startedAt) / 1000
    }
    if (now - endedAt > RECENT.hours * 3600000) continue
    done.add(r.u)
    const run = headroomRun(look.runs, f.sid, startedAt, endedAt)
    const item = {
      id: r.u, name: r.name ?? null, startedAt, endedAt, tookS: round1(Math.max(0, run?.durationS ?? tookS)), failed,
      peakMB: run?.peakMB ?? p?.mb ?? null, peakCpu: p?.cpu ?? null, headroom: run ? { jobId: run.id, type: run.type } : null,
    }
    items.push({ agentId: r.agentId ?? null, item })
  }
  items.sort((a, b) => b.item.endedAt - a.item.endedAt || b.item.startedAt - a.item.startedAt)
  for (const { agentId, item } of items) {
    if (!agentId) {
      if (out.main.length < RECENT.main) out.main.push(item)
      continue
    }
    const list = out.subs.get(agentId) ?? []
    if (list.length < RECENT.sub) list.push(item)
    out.subs.set(agentId, list)
  }
  return out
}

export function recentFn(db, now = Date.now()) {
  const look = recentLookup(db, now)
  return (f, running) => recentOf(f, running, look, now)
}

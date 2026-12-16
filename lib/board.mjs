import { expectedWait, inLine, standingText } from './admit.mjs'
import { estimateOf } from './estimate.mjs'
import { overdueOf } from './report.mjs'
import { alive, rows } from './store.mjs'
import { agents, sessionLine } from './procs.mjs'
import { sessionFacts } from './sessions.mjs'
import { recentFn } from './recent.mjs'
import { attachNotes } from './subwork.mjs'
import { holdersFor, memoryHeld } from './holders.mjs'

export function agentList(r, dir, jobs, db = null) {
  const list = r.readings.agentProcs ?? []
  const at = Date.parse(r.at)
  const live = new Set(list.map(x => x.pid))
  let recent = null
  if (db) try { recent = recentFn(db, Date.now()) } catch {}
  return attachNotes(db, agents(list, jobs, { at, sessions: sessionFacts(dir, { live: pid => live.has(pid), now: at }), recent }))
}

export function sessionRows(list) {
  return list.map(a => ({
    kind: a.kind, pid: a.pid, session: a.session, title: a.title, project: a.project, idle: a.idle, waiting: a.waiting,
    commands: a.commands.length + a.subagents.reduce((n, s) => n + s.commands.length, 0), subagents: a.subagents.length,
    quiet: a.subagents.filter(s => s.quiet).length, loops: a.loops.count, line: sessionLine(a),
  }))
}

export function leftAlive(db, now) {
  const since = new Date(now - 86400000).toISOString()
  return rows(db, 'WHERE left_alive > 0 AND ended_at >= ?', [since]).map(r => ({
    id: r.id, type: r.type, label: r.label, project: r.project, session: r.session, endedAt: r.endedAt, procs: (r.leftProcs ?? []).filter(p => alive(p.pid)),
  })).filter(r => r.procs.length)
}

export function runningRow(j, { now, estimates, decision }, q) {
  const e = estimateOf(estimates, j.type, j.project) ?? {}
  const elapsedS = Math.round((now - j.startedAt) / 1000)
  const o = overdueOf(elapsedS, (e.minutes ?? 0) * 60, e.source !== 'measured', q)
  const s = decision?.running?.[j.id]
  return {
    id: j.id, type: j.type, project: j.project, session: j.session, label: j.label, heavy: !!j.heavy, forced: j.force, orphan: j.orphan,
    elapsedS, remainingS: s?.state === 'running' ? Math.round(s.leftS) : null, quietSeconds: j.quietS,
    overdue: o.overdue, usualS: Math.round(o.usualS), usualIsGuess: o.guess, peakMB: j.peakMB ?? null, footMB: j.footMB ?? null,
    standing: s?.state ?? null, counted: s?.counted ?? null, overS: s?.overS ?? null, standingText: s ? standingText(s) : null,
  }
}

export function waitingRows(st) {
  const { now, waiting, running, estimates, decision } = st
  return [...waiting].sort(inLine).map((j, i) => {
    const w = expectedWait(j, { waiting, running, estimates, decision, now })
    return {
      id: j.id, position: i + 1, type: j.type, project: j.project, session: j.session, label: j.label, priority: j.priority,
      waitedS: Math.round((now - j.arrivedAt) / 1000), startsInS: w == null ? null : Math.round(w), why: decision.because[j.id] ?? null,
      blocked: decision.blocked[j.id] ?? null, need: decision.need?.[j.id] ?? null,
    }
  })
}

export function memoryHolders(st, dir, jobs = [...st.waiting, ...st.running]) {
  if (!memoryHeld(st.decision)) return []
  try { return holdersFor(st.reading, jobs, dir) } catch { return [] }
}

export function boardData(st, db, limits) {
  const r = st.reading
  return {
    holders: memoryHolders(st, db.dir),
    verdict: r.verdict,
    reasons: r.reasons,
    running: st.running.map(j => runningRow(j, st, limits.queue)),
    leftBehind: leftAlive(db, st.now),
    waiting: waitingRows(st),
    timesScaled: Object.values(st.estimates)[0]?.factor ?? 1,
  }
}

import { AGENTS, cut, pickSession } from './procs.mjs'
import { sessionFacts } from './sessions.mjs'
import { HOLDERS } from './limits.mjs'

export function memHolders({ groups = [], rows = [], jobs = [], sessions = [], top = HOLDERS.top } = {}) {
  const byPid = new Map(rows.map(r => [r.pid, r]))
  const kids = new Map()
  for (const r of rows) if (r.ppid !== r.pid) kids.set(r.ppid, [...(kids.get(r.ppid) ?? []), r.pid])
  const headroom = new Set()
  const todo = jobs.flatMap(j => [j.pid, j.childPid]).filter(p => p && byPid.has(p))
  while (todo.length) {
    const p = todo.pop()
    if (headroom.has(p)) continue
    headroom.add(p)
    todo.push(...(kids.get(p) ?? []))
  }
  const kind = r => (r ? AGENTS[cut(r.name)] : undefined)
  const roots = new Map(rows.filter(r => kind(r) && kind(byPid.get(r.ppid)) !== kind(r)).map(r => [r.pid, r]))
  const sessionOf = new Map()
  for (const root of roots.values()) {
    const chain = new Set(), next = [root]
    while (next.length) {
      const r = next.pop()
      if (chain.has(r.pid)) continue
      chain.add(r.pid)
      next.push(...(kids.get(r.pid) ?? []).map(p => byPid.get(p)).filter(c => kind(c) === kind(root)))
    }
    const f = pickSession(sessions, chain)
    sessionOf.set(root.pid, f ? { session: f.sid.slice(0, 8), project: f.project ?? null } : { session: null, project: null })
  }
  const headroomMB = new Map(), owned = new Map(), ownedMB = new Map()
  for (const r of rows) {
    const name = cut(r.name).replace(/^-/, '')
    if (headroom.has(r.pid)) { headroomMB.set(name, (headroomMB.get(name) ?? 0) + (r.rssMB ?? 0)); continue }
    let q = r
    for (let hop = 0; q && !roots.has(q.pid) && hop < 64; hop++) q = byPid.get(q.ppid)
    const s = q ? sessionOf.get(q.pid) : { session: null, project: null }
    const key = `${name}\0${s.session ?? ''}`
    const h = owned.get(key) ?? { name, mb: 0, ...s }
    h.mb += r.rssMB ?? 0
    owned.set(key, h)
    ownedMB.set(name, (ownedMB.get(name) ?? 0) + (r.rssMB ?? 0))
  }
  const total = new Map()
  for (const g of groups) {
    const name = cut(g.name).replace(/^-/, '')
    total.set(name, (total.get(name) ?? 0) + (g.mb ?? 0))
  }
  const out = [...owned.values()]
  for (const [name, mb] of total) {
    const rest = mb - (headroomMB.get(name) ?? 0) - (ownedMB.get(name) ?? 0)
    if (rest > 0) out.push({ name, mb: rest, session: null, project: null })
  }
  return out.filter(h => h.mb > 0).sort((a, b) => b.mb - a.mb || a.name.localeCompare(b.name)).slice(0, top)
}

let cache = null

export function holdersFor(result, jobs, dir) {
  const key = `${result?.at}\0${dir}\0${jobs.map(j => `${j.pid}:${j.childPid}`).join(',')}`
  if (cache?.key === key) return cache.list
  const r = result?.readings ?? {}
  const rows = Array.isArray(r.agentProcs) ? r.agentProcs : []
  const live = new Set(rows.map(x => x.pid))
  const at = Date.parse(result?.at) || Date.now()
  const sessions = rows.length ? sessionFacts(dir, { live: pid => live.has(pid), now: at }) : []
  const list = memHolders({ groups: r.processes?.groups?.memory ?? [], rows, jobs, sessions })
  cache = { key, list }
  return list
}

export const memoryHeld = decision => Object.values(decision?.need ?? {}).some(n => n.resource === 'memory')

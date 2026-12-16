import { appendFileSync, mkdirSync, readdirSync, readFileSync, unlinkSync, writeFileSync } from 'node:fs'
import path from 'node:path'
import { MEMORY_HISTORY } from './limits.mjs'
import { NOW_DIR, parseNames } from './now.mjs'
import { EVENTS_DIR, parseEvents } from './sessions.mjs'
import { size, span } from './format.mjs'

export const TELL_DIR = 'tell'
export const OWNED_DIR = 'owned'
const SID = /^[A-Za-z0-9_-]{1,64}$/
const AGENT = /^[A-Za-z0-9_-]{1,80}$/
const read = f => { try { return readFileSync(f, 'utf8') } catch { return null } }
const list = d => { try { return readdirSync(d) } catch { return [] } }

export const validSid = s => (typeof s === 'string' && SID.test(s) ? s : null)

export function chain(rows, from) {
  const byPid = new Map(rows.map(r => [r.pid, r]))
  const out = []
  for (let p = from; p > 1 && byPid.has(p) && out.length < 64; p = byPid.get(p).ppid) out.push({ pid: p, start: byPid.get(p).start ?? null })
  return out
}

export function ownerOf(records, links, sid) {
  let best = null
  for (let i = 1; i < links.length; i++) {
    const mine = records.filter(r => r.ppid === links[i].pid && (sid == null || r.sid === sid))
    if (!mine.length) continue
    const by = links[i - 1].start == null ? Infinity : links[i - 1].start / 1000 + 1
    for (const r of mine) if (r.t <= by && (!best || r.t > best.t || (r.t === best.t && r.i > best.i))) best = r
    break
  }
  if (!best) return { sid, agent: null, bg: null }
  return { sid: sid ?? best.sid, agent: best.agentId ?? null, bg: best.bg ?? null }
}

export function records(dir, sid) {
  const nowDir = path.join(dir, NOW_DIR)
  const files = sid ? [sid] : list(nowDir).filter(f => SID.test(f))
  return files.flatMap(f => parseNames(read(path.join(nowDir, f))).map(r => ({ ...r, sid: f })))
}

export function find(session, dir, rows, pid = process.pid, env = process.env) {
  const sid = validSid(session) ?? validSid(env.CLAUDE_CODE_SESSION_ID || null)
  if (!rows) return { sid, agent: null, bg: null }
  return ownerOf(records(dir, sid), chain(rows, pid), sid)
}

const ownedFile = (dir, j) => (validSid(j.session) && j.id != null ? path.join(dir, OWNED_DIR, `${j.session}.${j.id}`) : null)
export const told = j => j.bg !== 0 && validSid(j.session) != null

export function own(dir, j) {
  const f = told(j) && ownedFile(dir, j)
  if (!f) return
  try {
    mkdirSync(path.join(dir, OWNED_DIR), { recursive: true })
    writeFileSync(f, `${process.pid} ${Math.floor((Date.now() - process.uptime() * 1000) / 1000)}\n`)
  } catch {}
}

export function disown(dir, j) {
  const f = ownedFile(dir, j)
  if (f) try { unlinkSync(f) } catch {}
}

export const stopped = (dir, sid, agent) => parseEvents(read(path.join(dir, EVENTS_DIR, sid))).some(e => e.event === 'SubagentStop' && e.agentId === agent)

export function target(dir, sid, agent) {
  const name = typeof agent === 'string' && AGENT.test(agent) && !stopped(dir, sid, agent) ? `${sid}@${agent}` : sid
  return path.join(dir, TELL_DIR, name)
}

export const clean = line => line.replace(/["\\\u0000-\u001f\u007f\u2028\u2029]/g, "'")

export const who = j => `your ${j.type}${typeof j.label === 'string' && j.label ? ` '${clean(j.label).slice(0, 60)}'` : ''} in ${j.project ?? '?'}`

export function job(db, j, kind, line, now = Date.now()) {
  const sid = validSid(j.session)
  if (!told(j) || !sid) return false
  try {
    db.exec('CREATE TABLE IF NOT EXISTS jobtold (job_id INTEGER NOT NULL, arrived_at INTEGER NOT NULL, kind TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (job_id, arrived_at, kind));')
    if (!db.prepare('INSERT OR IGNORE INTO jobtold (job_id, arrived_at, kind, at) VALUES (?, ?, ?, ?)').run(j.id, j.arrived_at, kind, now).changes) return false
    db.prepare('DELETE FROM jobtold WHERE at < ?').run(now - MEMORY_HISTORY.keepDays * 86400000)
    const f = target(db.dir, sid, j.agent)
    mkdirSync(path.dirname(f), { recursive: true })
    appendFileSync(f, clean(line) + '\n')
    return true
  } catch {
    return false
  }
}

export const finishedLine = (j, r) =>
  `headroom: ${who(j)} finished: exit ${r.exitCode}${r.signal ? ` (${r.signal})` : ''}, took ${span(r.durationS)}, peak ${size(r.peakMB)}, waited ${span(r.waitedS)}${r.stoppedBy ? `, stopped by ${r.stoppedBy}` : ''}`

import { closeSync, fstatSync, openSync, readSync } from 'node:fs'
import { cutText, loadSessions } from './sessions.mjs'

export const SUB_ID = /^[a-z0-9]{6,40}$/
export const BRIEF_MAX = 4000
export const REPORT_MAX = 12000
export const NOTES_KEEP = 30
export const NOTE_MAX = 300
export const KEEP_ROWS = 200
export const HEAD_BYTES = 32768
const HEAD_MAX = 262144
export const FIRST_TAIL = 524288
export const CHUNK = 4194304
export const EVERY_MS = 3000
export const QUIET_MS = 600000
const HANDBACK = 'SubagentHandback'

const DROP = new RegExp(`[${[[0x00, 0x08], [0x0b, 0x1f], [0x7f, 0x9f], [0x200e, 0x200f], [0x202a, 0x202e], [0x2066, 0x2069], [0x2028, 0x2029]].map(([a, b]) => `${String.fromCharCode(a)}-${String.fromCharCode(b)}`).join('')}]`, 'g')

export function tidy(text, max) {
  const t = String(text ?? '').replace(/\r\n?/g, '\n').replace(DROP, '').trim()
  if (!t) return null
  const chars = [...t]
  return chars.length > max ? chars.slice(0, max - 1).join('').trimEnd() + '…' : t
}

function texts(content) {
  if (typeof content === 'string') return [content]
  if (!Array.isArray(content)) return []
  return content.filter(b => b && typeof b === 'object' && b.type === 'text' && typeof b.text === 'string').map(b => b.text)
}

function lines(buf, from = 0) {
  const out = []
  let at = from
  for (;;) {
    const nl = buf.indexOf(10, at)
    if (nl < 0) break
    out.push(buf.subarray(at, nl).toString('utf8'))
    at = nl + 1
  }
  return { list: out, used: at }
}

function parse(line) {
  try {
    const v = JSON.parse(line)
    return v && typeof v === 'object' && !Array.isArray(v) ? v : null
  } catch {
    return null
  }
}

export function briefOf(list) {
  for (const l of list) {
    const o = parse(l)
    if (o?.type !== 'user' || o.isMeta) continue
    const t = texts(o.message?.content).join('\n\n')
    if (t.trim()) return tidy(t, BRIEF_MAX)
  }
  return null
}

export function fold(acc, list) {
  for (const l of list) {
    const o = parse(l)
    if (o?.type !== 'assistant' || !o.message || typeof o.message !== 'object') continue
    const c = o.message.content
    for (const t of texts(c)) {
      const note = cutText(t, NOTE_MAX)
      if (!note) continue
      acc.notes.push(note)
      acc.last = t
    }
    if (!Array.isArray(c)) continue
    for (const b of c) if (b && b.type === 'tool_use' && b.name === HANDBACK && typeof b.input?.message === 'string' && b.input.message.trim()) acc.handback = b.input.message
  }
  if (acc.notes.length > NOTES_KEEP) acc.notes = acc.notes.slice(-NOTES_KEEP)
  return acc
}

function readAt(fd, start, n) {
  const buf = Buffer.alloc(n)
  let got = 0
  while (got < n) {
    const k = readSync(fd, buf, got, n - got, start + got)
    if (!k) break
    got += k
  }
  return buf.subarray(0, got)
}

export function readWork(file, prev = null) {
  let fd
  try {
    fd = openSync(file, 'r')
    const st = fstatSync(fd)
    const size = st.size, ino = Number(st.ino)
    const keep = prev && prev.ino === ino && size >= prev.offset
    const acc = { brief: keep ? prev.brief : null, notes: keep ? [...prev.notes] : [], last: null, handback: null, report: keep ? prev.report : null, done: keep ? !!prev.done : false }
    let start = keep ? prev.offset : 0
    if (!keep) {
      let head = readAt(fd, 0, Math.min(size, HEAD_BYTES))
      if (head.indexOf(10) < 0 && size > head.length) head = readAt(fd, 0, Math.min(size, HEAD_MAX))
      acc.brief = briefOf(lines(head).list)
      start = Math.max(0, size - FIRST_TAIL)
    }
    let jumped = !keep && start > 0
    if (size - start > CHUNK) {
      start = size - CHUNK
      jumped = true
    }
    const buf = readAt(fd, start, size - start)
    let from = 0
    if (jumped) {
      const nl = buf.indexOf(10)
      from = nl < 0 ? buf.length : nl + 1
    }
    const { list, used } = lines(buf, from)
    fold(acc, list)
    if (acc.handback != null) {
      acc.report = tidy(acc.handback, REPORT_MAX)
      acc.done = true
    } else if (acc.last != null && !acc.done) acc.report = tidy(acc.last, REPORT_MAX)
    return { brief: acc.brief, notes: acc.notes, report: acc.report, done: acc.done, offset: start + used, ino, size, read: size - start }
  } catch {
    return null
  } finally {
    if (fd != null) try { closeSync(fd) } catch {}
  }
}

const COLS = 'agent_id, session, description, agent_type, model, effort, brief, notes, report, handed, started_at, ended_at, updated_at, checked_at, byte_offset, ino, mtime'

export function saveWork(db, rows, now) {
  const up = db.prepare(`INSERT INTO subwork (${COLS}) VALUES (${COLS.split(',').map(() => '?').join(', ')})
    ON CONFLICT (agent_id) DO UPDATE SET ${COLS.split(', ').slice(1).map(c => `${c} = excluded.${c}`).join(', ')}`)
  db.exec('BEGIN IMMEDIATE')
  try {
    for (const r of rows) up.run(...[r.id, r.session, r.description, r.agentType, r.model, r.effort, r.brief, JSON.stringify(r.notes ?? []), r.report, r.done ? 1 : 0,
      r.startedAt, r.endedAt, r.updatedAt ?? now, r.checkedAt, r.offset ?? 0, r.ino, r.mtime].map(v => v ?? null))
    db.prepare('UPDATE subwork SET ended_at = mtime WHERE ended_at IS NULL AND mtime < ?').run(now - QUIET_MS)
    db.prepare('DELETE FROM subwork WHERE agent_id NOT IN (SELECT agent_id FROM subwork ORDER BY updated_at DESC, agent_id LIMIT ?)').run(KEEP_ROWS)
    db.exec('COMMIT')
  } catch (e) {
    db.exec('ROLLBACK')
    throw e
  }
}

export function collect(db, sessions, now = Date.now()) {
  const get = db.prepare('SELECT brief, notes, report, handed, started_at AS startedAt, ended_at AS endedAt, updated_at AS updatedAt, checked_at AS checkedAt, byte_offset AS offset, ino, mtime FROM subwork WHERE agent_id = ?')
  const out = []
  for (const s of sessions) {
    if (!s.subs?.size) continue
    const stops = new Map(), starts = new Map()
    for (const e of s.events ?? []) {
      if (e.event === 'SubagentStop' && e.agentId) stops.set(e.agentId, e.t * 1000)
      if (e.event === 'SubagentStart' && e.agentId) starts.set(e.agentId, e.t * 1000)
    }
    for (const [id, f] of s.subs) {
      if (!SUB_ID.test(id) || !f.file) continue
      const p = get.get(id)
      if (p && now - (p.checkedAt ?? 0) < EVERY_MS) continue
      const prev = p ? { ...p, notes: safeList(p.notes), done: !!p.handed } : null
      const stopAt = stops.get(id) ?? (f.finished ? f.mtimeMs : null)
      const changed = !p || p.mtime !== f.mtimeMs
      const w = changed ? readWork(f.file, prev) : null
      if (changed && !w) continue
      const v = w ?? { ...prev }
      const ended = stopAt != null || !!v.done || now - f.mtimeMs >= QUIET_MS
      if (p && !changed && (p.endedAt != null) === ended) continue
      const endedAt = !ended ? null : !changed && p?.endedAt != null ? p.endedAt : stopAt ?? f.mtimeMs
      out.push({
        id, session: s.sid, description: f.description ?? null, agentType: f.agentType ?? null, model: f.model ?? null, effort: f.effort ?? null,
        brief: v.brief ?? null, notes: v.notes ?? [], report: v.report ?? null, done: !!v.done,
        startedAt: starts.get(id) ?? p?.startedAt ?? f.startMs ?? null, endedAt,
        updatedAt: changed || !p ? now : p.updatedAt, checkedAt: now, offset: v.offset ?? 0, ino: v.ino ?? null, mtime: f.mtimeMs,
      })
    }
  }
  return out
}

const safeList = t => {
  try {
    const v = JSON.parse(t ?? '[]')
    return Array.isArray(v) ? v.filter(x => typeof x === 'string') : []
  } catch {
    return []
  }
}

export function refreshSubwork(db, { live = () => true, now = Date.now(), root } = {}) {
  const sessions = loadSessions(db.dir, { live, now, ...(root ? { root } : {}) })
  const rows = collect(db, sessions, now)
  saveWork(db, rows, now)
  return rows.length
}

export function notesFor(db, ids) {
  const out = new Map()
  const list = [...new Set(ids)].filter(id => SUB_ID.test(id))
  if (!list.length) return out
  try {
    const rows = db.prepare(`SELECT agent_id AS id, notes FROM subwork WHERE agent_id IN (${list.map(() => '?').join(', ')})`).all(...list)
    for (const r of rows) {
      const n = safeList(r.notes)
      out.set(r.id, { note: n.at(-1) ?? null, notesCount: n.length })
    }
  } catch {}
  return out
}

export function attachNotes(db, agentsList) {
  const subs = agentsList.flatMap(a => a.subagents ?? [])
  const m = db ? notesFor(db, subs.map(s => s.id)) : new Map()
  for (const s of subs) Object.assign(s, m.get(s.id) ?? { note: null, notesCount: 0 })
  return agentsList
}

export function subwork(db, id) {
  if (!SUB_ID.test(String(id ?? ''))) return null
  const r = db.prepare(`SELECT description, agent_type AS agentType, model, effort, brief, notes, report, started_at AS startedAt, ended_at AS endedAt
    FROM subwork WHERE agent_id = ?`).get(id)
  if (!r) return null
  return { ...r, notes: safeList(r.notes), report: r.endedAt == null ? null : r.report }
}

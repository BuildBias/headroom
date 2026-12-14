import { closeSync, fstatSync, openSync, readFileSync, readSync, readdirSync, rmSync, statSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { cleanText } from './notes.mjs'
import { NOW_DIR, decode, parseNames } from './now.mjs'

export const EVENTS_DIR = 'events'
export const SESSIONS_DIR = 'sessions'
export const TITLE_LEN = 60
export const SUB_RECENT_MS = 600000
export const QUIET_S = 180
export const STALE_S = 15
const KEEP_MS = 86400000
const ENDED_GRACE_MS = 60000
const FILE = /^[A-Za-z0-9_-]{1,64}$/
const AGENT_FILE = /^agent-([A-Za-z0-9_-]{1,80})\.jsonl$/
const EVENT = /^(\d{1,12}) (\d{1,10}) (PostToolUse|PostToolUseFailure|SubagentStart|SubagentStop|Notification|SessionEnd)\t:((?: [a-z]=[A-Za-z0-9_.:-]{1,80})*)$/
const KEYS = { u: 'toolUseId', a: 'agentId', t: 'agentType', n: 'notification', d: 'durationMs', f: 'failed' }
export const WAITING = { permission_prompt: 'permission', idle_prompt: 'idle', elicitation_dialog: 'input', agent_needs_input: 'input' }

export const projectsRoot = () => process.env.HEADROOM_CLAUDE_PROJECTS || path.join(os.homedir(), '.claude', 'projects')

export function parseEvents(text) {
  const out = []
  String(text ?? '').split('\n').forEach((l, i) => {
    const m = l.match(EVENT)
    if (!m) return
    const e = { t: +m[1], ppid: +m[2], event: m[3], i }
    for (const kv of m[4].trim().split(' ').filter(Boolean)) {
      const k = KEYS[kv[0]]
      const v = kv.slice(2)
      if (!k) continue
      e[k] = k === 'durationMs' ? +v : k === 'failed' ? v === '1' : v
    }
    out.push(e)
  })
  return out
}

export function parseSession(text) {
  const [line] = String(text ?? '').split('\n')
  const [ppid, transcript, cwd] = line.split('\t')
  if (!/^\d{1,10}$/.test(ppid ?? '') || !transcript) return null
  return { ppid: +ppid, transcript: decode(transcript), cwd: cwd ? decode(cwd) : null }
}

export function cutText(text, max) {
  const chars = [...cleanText(text).replace(/\s+/g, ' ')]
  if (!chars.length) return null
  return chars.length > max ? chars.slice(0, max - 1).join('').trimEnd() + '…' : chars.join('')
}

function small(file, max = 65536) {
  let fd
  try {
    fd = openSync(file, 'r')
    const n = fstatSync(fd).size
    if (n > max) return null
    const buf = Buffer.alloc(n)
    readSync(fd, buf, 0, n, 0)
    return buf.toString('utf8')
  } catch {
    return null
  } finally {
    if (fd != null) try { closeSync(fd) } catch {}
  }
}

function json(file) {
  try {
    const v = JSON.parse(small(file) ?? 'null')
    return v && typeof v === 'object' && !Array.isArray(v) ? v : null
  } catch {
    return null
  }
}

const str = (v, max) => (typeof v === 'string' ? cutText(v, max) : null)
const mtime = f => { try { return statSync(f).mtimeMs } catch { return null } }

export function folderOf(sid, transcript, root, cache = {}) {
  const tries = []
  if (transcript && path.basename(transcript) === `${sid}.jsonl`) {
    const f = transcript.slice(0, -6)
    if (f.startsWith(root + path.sep)) tries.push(f)
  }
  try { for (const p of (cache.projects ??= readdirSync(root))) tries.push(path.join(root, p, sid)) } catch {}
  for (const f of tries) {
    try { if (statSync(f).isDirectory()) return f } catch {}
  }
  return null
}

export function readFiles(folder, wanted, now = Date.now()) {
  const out = { title: null, subs: new Map() }
  if (!folder) return out
  out.title = str(json(path.join(folder, 'custom-title.json'))?.customTitle, TITLE_LEN)
  const sub = path.join(folder, 'subagents')
  let names = []
  try { names = readdirSync(sub) } catch {}
  for (const n of names) {
    const id = n.match(AGENT_FILE)?.[1]
    if (!id) continue
    const m = mtime(path.join(sub, n))
    if (m == null || (now - m > SUB_RECENT_MS && !wanted.has(id))) continue
    const meta = json(path.join(sub, `agent-${id}.meta.json`)) ?? {}
    out.subs.set(id, {
      mtimeMs: m, startMs: mtime(path.join(sub, `agent-${id}.meta.json`)), file: path.join(sub, n), finished: meta.finished === true,
      description: str(meta.description, 80), agentType: str(meta.agentType, 40), model: str(meta.model, 40), effort: str(meta.effort, 20),
    })
  }
  return out
}

function readDir(dir, parse) {
  const out = new Map()
  let files = []
  try { files = readdirSync(dir) } catch {}
  for (const f of files) {
    if (!FILE.test(f)) continue
    const file = path.join(dir, f)
    try { out.set(f, { list: parse(readFileSync(file, 'utf8')), mtimeMs: statSync(file).mtimeMs }) } catch {}
  }
  return out
}

export function loadSessions(stateDir, { live = () => true, root = projectsRoot(), now = Date.now() } = {}) {
  const recs = readDir(path.join(stateDir, NOW_DIR), parseNames)
  const evs = readDir(path.join(stateDir, EVENTS_DIR), parseEvents)
  const files = readDir(path.join(stateDir, SESSIONS_DIR), parseSession)
  const cache = {}
  const out = []
  for (const sid of new Set([...recs.keys(), ...evs.keys(), ...files.keys()])) {
    const records = (recs.get(sid)?.list ?? []).map(r => ({ ...r, sid }))
    const events = evs.get(sid)?.list ?? []
    const file = files.get(sid)?.list ?? null
    const ppids = new Set([...records.map(r => r.ppid), ...events.map(e => e.ppid), ...(file ? [file.ppid] : [])])
    const s = { sid, records, events, file, ppids: [...ppids], title: null, subs: new Map() }
    if ([...ppids].some(live)) {
      const wanted = new Set([...records.map(r => r.agentId), ...events.map(e => e.agentId)].filter(Boolean))
      Object.assign(s, readFiles(folderOf(sid, file?.transcript, root, cache), wanted, now))
    }
    out.push(s)
  }
  return out
}

const after = (x, y) => x.t > y.t || (x.t === y.t && (x.i ?? 0) > (y.i ?? 0))

export function facts(s, nowMs = Date.now()) {
  const atS = nowMs / 1000
  const ev = s.events
  const last = ev.at(-1)
  const lastRec = s.records.at(-1)
  const ended = !!last && last.event === 'SessionEnd' && (!lastRec || lastRec.t <= last.t)
  const ends = new Map()
  for (const e of ev) if ((e.event === 'PostToolUse' || e.event === 'PostToolUseFailure') && e.toolUseId) ends.set(e.toolUseId, e)
  const started = new Map(), stopped = new Set()
  for (const e of ev) {
    if (e.event === 'SubagentStart' && e.agentId) started.set(e.agentId, e)
    if (e.event === 'SubagentStop' && e.agentId) stopped.add(e.agentId)
  }
  let waiting = null
  const note = [...ev].reverse().find(e => e.event === 'Notification' && WAITING[e.notification])
  if (note && !ended) {
    const later = ev.some(e => e !== note && after(e, note)) || s.records.some(r => r.t > note.t)
    if (!later) waiting = { kind: WAITING[note.notification], ageS: Math.max(0, Math.round(atS - note.t)) }
  }
  const idleSince = ev.filter(e => e.event === 'Notification' && e.notification === 'idle_prompt').map(e => e.t)
  const subs = []
  if (!ended) {
    const ids = new Set([...[...started.keys()].filter(id => !stopped.has(id)),
      ...[...s.subs].filter(([id, f]) => !stopped.has(id) && nowMs - f.mtimeMs <= SUB_RECENT_MS).map(([id]) => id)])
    for (const id of ids) subs.push(subFacts(id, s.subs.get(id), started.get(id), nowMs))
    subs.sort((a, b) => (a.startedS ?? 0) - (b.startedS ?? 0) || a.id.localeCompare(b.id))
  }
  const times = [...s.records.map(r => r.t), ...ev.map(e => e.t)]
  return {
    sid: s.sid, ppids: s.ppids, records: s.records, title: s.title ?? null, project: s.file?.cwd ? path.basename(s.file.cwd) || null : null, ended, waiting, subagents: subs,
    ends, stopped, idleSince, firstEventT: ev.length ? ev[0].t : null, lastT: times.length ? Math.max(...times) : null,
    subFacts: id => subFacts(id, s.subs.get(id), started.get(id), nowMs),
  }
}

function subFacts(id, f, start, nowMs) {
  const startMs = start ? start.t * 1000 : f?.startMs ?? null
  return {
    id, description: f?.description ?? null, agentType: f?.agentType ?? start?.agentType ?? null, model: f?.model ?? null, effort: f?.effort ?? null,
    lastActiveS: f?.mtimeMs == null ? null : Math.max(0, Math.round((nowMs - f.mtimeMs) / 1000)), startedS: startMs == null ? null : Math.round(startMs / 1000),
  }
}

export function stale(rec, f, records, atS) {
  if (atS - rec.t <= STALE_S) return false
  if (f.ended) return true
  if (rec.agentId && f.stopped.has(rec.agentId)) return true
  if (f.idleSince.some(t => t > rec.t)) return true
  return records.some(r => r !== rec && r.u && (r.agentId ?? null) === (rec.agentId ?? null) && after(r, rec) && f.ends.has(r.u))
}

export function pruneSessions(stateDir, live, now = Date.now()) {
  const dirs = [NOW_DIR, EVENTS_DIR, SESSIONS_DIR].map(d => path.join(stateDir, d))
  const by = new Map()
  for (const d of dirs) {
    let files = []
    try { files = readdirSync(d) } catch {}
    for (const f of files) if (FILE.test(f)) by.set(f, [...(by.get(f) ?? []), path.join(d, f)])
  }
  let removed = 0
  for (const [, list] of by) {
    try {
      const texts = list.map(f => ({ f, d: path.dirname(f), text: readFileSync(f, 'utf8'), m: statSync(f).mtimeMs }))
      const recs = texts.filter(x => x.d === dirs[0]).flatMap(x => parseNames(x.text))
      const evs = texts.filter(x => x.d === dirs[1]).flatMap(x => parseEvents(x.text))
      const file = texts.filter(x => x.d === dirs[2]).map(x => parseSession(x.text)).find(Boolean)
      const last = evs.at(-1)
      const ended = last?.event === 'SessionEnd' && !recs.some(r => r.t > last.t) && now - last.t * 1000 > ENDED_GRACE_MS
      const old = texts.every(x => now - x.m >= KEEP_MS)
      const alive = [...recs.map(r => r.ppid), ...evs.map(e => e.ppid), ...(file ? [file.ppid] : [])].some(live)
      if (!ended && !(old && !alive)) continue
      for (const { f } of texts) rmSync(f, { force: true })
      removed += texts.length
    } catch {}
  }
  return removed
}

export function sessionFacts(stateDir, { live, root, now = Date.now() } = {}) {
  try {
    return loadSessions(stateDir, { live, root, now }).map(s => facts(s, now))
  } catch {
    return []
  }
}

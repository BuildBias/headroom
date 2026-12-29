import { execFileSync } from 'node:child_process'
import { mkdirSync, readdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { parseCounter, parseVmStat, readAll } from './read.mjs'
import { AGENTS } from './procs.mjs'
import { judge } from './verdict.mjs'
import { estimates } from './estimate.mjs'
import { expire as expireNotes, writeFile as writeNotes } from './notes.mjs'
import { pruneSessions } from './sessions.mjs'
import { recordPeaks } from './recent.mjs'
import { refreshSubwork } from './subwork.mjs'
import { MEMORY_HISTORY } from './limits.mjs'
import { OWNED_DIR, disown, job as tellJob, who } from './tell.mjs'
import { stateDir } from './paths.mjs'
import { onsetMB, withFloor } from './shadow.mjs'

const emit = process.emitWarning
process.emitWarning = (w, ...a) => (/SQLite/.test(String(w?.message ?? w)) ? undefined : emit.call(process, w, ...a))
const { DatabaseSync } = await import('node:sqlite').catch(() => ({}))
process.emitWarning = emit

const SCHEMA = `
CREATE TABLE IF NOT EXISTS jobs (
  id INTEGER PRIMARY KEY, state TEXT NOT NULL, type TEXT NOT NULL, heavy INTEGER NOT NULL, label TEXT, project TEXT, session TEXT,
  cmd TEXT, priority INTEGER NOT NULL DEFAULT 0, forced INTEGER NOT NULL DEFAULT 0, pid INTEGER NOT NULL, child_pid INTEGER,
  arrived_at INTEGER NOT NULL, started_at INTEGER, heartbeat INTEGER NOT NULL, free_before REAL, peak_mb REAL, cpu_s REAL);
CREATE TABLE IF NOT EXISTS ledger (
  id INTEGER PRIMARY KEY, type TEXT NOT NULL, label TEXT, project TEXT, session TEXT, cmd TEXT, forced INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL, waited_s REAL, duration_s REAL, peak_mb REAL, cpu_s REAL, disk_mb REAL, exit_code INTEGER,
  started_at TEXT, ended_at TEXT);
CREATE INDEX IF NOT EXISTS ledger_type ON ledger (type, id);
CREATE TABLE IF NOT EXISTS readings (at INTEGER PRIMARY KEY, free_gb REAL, memory_free REAL, verdict TEXT, reasons TEXT);
CREATE TABLE IF NOT EXISTS latest (id INTEGER PRIMARY KEY, at INTEGER NOT NULL, claimed INTEGER, data TEXT);
CREATE TABLE IF NOT EXISTS notes (id INTEGER PRIMARY KEY, project TEXT, session TEXT, text TEXT NOT NULL, created_at INTEGER NOT NULL, expires_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS hints (id INTEGER PRIMARY KEY, session TEXT, key TEXT NOT NULL, description TEXT NOT NULL, at INTEGER NOT NULL);
CREATE INDEX IF NOT EXISTS hints_key ON hints (key, at);
CREATE TABLE IF NOT EXISTS cmdpeaks (id TEXT PRIMARY KEY, session TEXT, peak_mb REAL, peak_cpu REAL, seen_at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS subwork (
  agent_id TEXT PRIMARY KEY, session TEXT, description TEXT, agent_type TEXT, model TEXT, effort TEXT, brief TEXT, notes TEXT, report TEXT,
  handed INTEGER NOT NULL DEFAULT 0, started_at INTEGER, ended_at INTEGER, updated_at INTEGER NOT NULL, checked_at INTEGER, byte_offset INTEGER NOT NULL DEFAULT 0,
  ino INTEGER, mtime REAL);
CREATE INDEX IF NOT EXISTS subwork_updated ON subwork (updated_at);
CREATE TABLE IF NOT EXISTS memhist (at INTEGER PRIMARY KEY, free_pct REAL, swap_mb REAL, swapouts INTEGER, pageouts INTEGER, pressure INTEGER);
CREATE TABLE IF NOT EXISTS shadow (
  job_id INTEGER NOT NULL, arrived_at INTEGER NOT NULL, variant TEXT NOT NULL, at INTEGER NOT NULL, room_mb REAL, est_mb REAL, real_est_mb REAL,
  type TEXT, project TEXT, kind TEXT, PRIMARY KEY (job_id, arrived_at, variant));
CREATE INDEX IF NOT EXISTS shadow_at ON shadow (at);
CREATE TABLE IF NOT EXISTS commands (id INTEGER PRIMARY KEY, key TEXT NOT NULL UNIQUE, dir TEXT NOT NULL, command TEXT NOT NULL);`

const ADDED = {
  jobs: { tmp_dir: 'TEXT', quiet_s: 'REAL', queue_wait_s: 'REAL', pid_start: 'REAL', child_start: 'REAL', beat_every: 'REAL', beat_gap: 'REAL', foot_mb: 'REAL', agent: 'TEXT', bg: 'INTEGER', cmd_key: 'TEXT', ports: 'TEXT' },
  readings: { load_per_core: 'REAL' },
  ledger: {
    disk_peak_mb: 'REAL', disk_peak_swap_mb: 'REAL', swap_grew_mb: 'REAL', tmp_left_mb: 'REAL', tmp_files: 'INTEGER', tmp_at_least: 'INTEGER',
    tmp_state: 'TEXT', tmp_path: 'TEXT', cwd_grew_mb: 'REAL', watch_grew: 'TEXT', load_start: 'REAL', load_avg: 'REAL', cores_used: 'REAL',
    quiet_max_s: 'REAL', signal: 'TEXT', pgid: 'INTEGER', est_minutes: 'REAL', est_mem_mb: 'REAL', est_basis: 'TEXT', measure_ms: 'TEXT',
    left_alive: 'INTEGER', left_procs: 'TEXT', overdue: 'INTEGER', stopped_by: 'TEXT', instant_fail: 'INTEGER', job_id: 'INTEGER', job_arrived_at: 'INTEGER',
    mem_basis: 'TEXT', cmd_key: 'TEXT', server: 'INTEGER',
  },
  memhist: { avail_mb: 'REAL', onset_mb: 'REAL' },
  cmdpeaks: { headroom: 'INTEGER' },
  commands: { server: 'INTEGER' },
}

const FIELDS = {
  diskPeakMB: 'disk_peak_mb', diskPeakSwapMB: 'disk_peak_swap_mb', swapGrewMB: 'swap_grew_mb', tmpLeftMB: 'tmp_left_mb', tmpFiles: 'tmp_files',
  tmpAtLeast: 'tmp_at_least', tmpState: 'tmp_state', tmpPath: 'tmp_path', cwdGrewMB: 'cwd_grew_mb', watchGrew: 'watch_grew', loadStart: 'load_start',
  loadAvg: 'load_avg', coresUsed: 'cores_used', quietMaxS: 'quiet_max_s', signal: 'signal', pgid: 'pgid', estMinutes: 'est_minutes',
  estMemMB: 'est_mem_mb', estBasis: 'est_basis', measureMs: 'measure_ms', leftAlive: 'left_alive', leftProcs: 'left_procs', overdue: 'overdue', stoppedBy: 'stopped_by',
  instantFail: 'instant_fail', jobId: 'job_id', jobArrivedAt: 'job_arrived_at', memBasis: 'mem_basis', cmdKey: 'cmd_key',
}

function addColumns(db) {
  for (const [table, cols] of Object.entries(ADDED)) {
    const have = new Set(db.prepare(`PRAGMA table_info(${table})`).all().map(c => c.name))
    for (const [name, kind] of Object.entries(cols)) {
      if (have.has(name)) continue
      try {
        db.exec(`ALTER TABLE ${table} ADD COLUMN ${name} ${kind}`)
      } catch (e) {
        if (!/duplicate column/.test(e.message)) throw e
      }
    }
  }
}

export { stateDir }
export const tmpRoot = () => process.env.HEADROOM_TMP_ROOT || path.join(os.tmpdir(), 'headroom')
export const legacyTmpRoot = dir => path.join(dir, 'tmp')

export const BUSY_MS = 5000
export const BEAT_K = 2

export function open(dir = stateDir(), busyMs = BUSY_MS) {
  if (!DatabaseSync) throw new Error('node:sqlite is not available in this Node')
  mkdirSync(dir, { recursive: true })
  const db = new DatabaseSync(path.join(dir, 'headroom.db'))
  db.exec(`PRAGMA busy_timeout = ${busyMs}`)
  db.exec('PRAGMA journal_mode = WAL')
  db.exec('PRAGMA synchronous = NORMAL')
  db.exec(SCHEMA)
  addColumns(db)
  db.dir = dir
  return db
}

export function tx(db, fn) {
  db.exec('BEGIN IMMEDIATE')
  try {
    const r = fn()
    db.exec('COMMIT')
    return r
  } catch (e) {
    db.exec('ROLLBACK')
    throw e
  }
}

export const verdictLine = ({ verdict, reasons }) => verdict + (reasons.length ? `: ${reasons.join('; ')}` : '')

function writeLast(dir, result) {
  const file = path.join(dir, 'last.txt'), tmp = `${file}.${process.pid}`
  writeFileSync(tmp, `${result.at} ${verdictLine(result)}\n`)
  renameSync(tmp, file)
}

async function takeReading(dir, net) {
  const fake = process.env.HEADROOM_FAKE_READING
  if (!fake) return readAll({ dir, net })
  const j = JSON.parse(readFileSync(fake, 'utf8'))
  return { readings: j.readings ?? j, errors: j.errors ?? {} }
}

export function saveMemory(db, t, m, keepMs = MEMORY_HISTORY.keepDays * 86400000) {
  if (!m) return
  tx(db, () => {
    const prev = db.prepare('SELECT at, swapouts, avail_mb FROM memhist WHERE at < ? ORDER BY at DESC LIMIT 2').all(t).reverse()
    const onset = onsetMB([...prev, { at: t, swapouts: m.swapouts ?? null, avail_mb: m.availableMB ?? null }])
    db.prepare('INSERT OR REPLACE INTO memhist (at, free_pct, swap_mb, swapouts, pageouts, pressure, avail_mb, onset_mb) VALUES (?, ?, ?, ?, ?, ?, ?, ?)')
      .run(t, m.freePercent ?? null, m.swapUsedMB ?? null, m.swapouts ?? null, m.pageouts ?? null, m.pressureLevel ?? null, m.availableMB ?? null, onset)
    db.prepare('DELETE FROM memhist WHERE at < ?').run(t - keepMs)
  })
}

export function sampleMemory(db, t, every) {
  const last = db.prepare('SELECT MAX(at) AS at FROM memhist').get()?.at
  if (last != null && t - last < every) return
  let m
  if (process.env.HEADROOM_FAKE_READING) {
    const j = JSON.parse(readFileSync(process.env.HEADROOM_FAKE_READING, 'utf8'))
    m = (j.readings ?? j).memory
  } else {
    const text = execFileSync('/usr/bin/vm_stat', { encoding: 'utf8', timeout: 3000 })
    m = { ...parseVmStat(text), swapouts: parseCounter(text, 'Swapouts'), pageouts: parseCounter(text, 'Pageouts') }
  }
  saveMemory(db, t, m)
}

export function memoryFacts(db, m, limits, t) {
  const q = limits.queue, windowMs = (q.readingMaxAgeSeconds + q.pollSeconds) * 1000
  const onsets = db.prepare('SELECT onset_mb FROM memhist WHERE onset_mb IS NOT NULL AND at >= ?').all(t - MEMORY_HISTORY.keepDays * 86400000).map(r => r.onset_mb)
  const since = db.prepare('SELECT swapouts FROM memhist WHERE at >= ? AND at < ? AND swapouts IS NOT NULL ORDER BY at LIMIT 1').get(t - windowMs, t)
  const settleS = MEMORY_HISTORY.settleSeconds
  const low = db.prepare('SELECT MIN(avail_mb) AS mb FROM memhist WHERE at >= ? AND at < ? AND avail_mb IS NOT NULL').get(t - settleS * 1000, t)?.mb ?? null
  return withFloor(m, onsets, since?.swapouts ?? null, windowMs / 1000, low, settleS)
}

export const latest = db => {
  const row = db.prepare('SELECT at, data FROM latest WHERE id = 1').get()
  return row?.data && row.data !== 'null' ? JSON.parse(row.data) : null
}

export async function reading(db, limits, { fresh = false, net = false } = {}) {
  const q = limits.queue
  const fits = d => !net || !d.readings?.processes || 'byNet' in d.readings.processes
  if (!fresh) {
    const hit = tx(db, () => {
      const now = Date.now()
      const row = db.prepare('SELECT at, claimed, data FROM latest WHERE id = 1').get()
      const data = row?.data && row.data !== 'null' ? JSON.parse(row.data) : null
      if (data && fits(data) && now - row.at < q.readingMaxAgeSeconds * 1000) return data
      if (data && fits(data) && row.claimed && now - row.claimed < 10000) return data
      db.prepare('INSERT INTO latest (id, at, claimed, data) VALUES (1, 0, ?, NULL) ON CONFLICT (id) DO UPDATE SET claimed = excluded.claimed').run(now)
      return null
    })
    if (hit) return hit
  }
  const { readings, errors } = await takeReading(db.dir, net)
  const t = Date.now()
  if (readings.memory) try { readings.memory = memoryFacts(db, readings.memory, limits, t) } catch {}
  const history = db.prepare('SELECT at, free_gb AS freeGB FROM readings WHERE at >= ?').all(t - 600000)
  const result = { at: new Date(t).toISOString(), readings, ...judge(readings, limits, { history, now: t }) }
  if (Object.keys(errors).length) result.errors = errors
  tx(db, () => {
    db.prepare('INSERT INTO latest (id, at, claimed, data) VALUES (1, ?, NULL, ?) ON CONFLICT (id) DO UPDATE SET at = excluded.at, claimed = NULL, data = excluded.data').run(t, JSON.stringify(result))
    const last = db.prepare('SELECT MAX(at) AS at FROM readings').get().at
    if (last == null || t - last >= q.historyEverySeconds * 1000)
      db.prepare('INSERT OR REPLACE INTO readings (at, free_gb, memory_free, load_per_core, verdict, reasons) VALUES (?, ?, ?, ?, ?, ?)')
        .run(t, readings.disk?.freeGB ?? null, readings.memory?.freePercent ?? null, readings.cpu?.perCore ?? null, result.verdict, result.reasons.join('; '))
    db.prepare('DELETE FROM readings WHERE at < ?').run(t - q.historyKeepHours * 3600000)
  })
  try { saveMemory(db, t, readings.memory) } catch {}
  writeLast(db.dir, result)
  try {
    expireNotes(db, t)
    writeNotes(db, t)
  } catch {}
  try {
    if (Array.isArray(readings.agentProcs)) {
      const live = new Set(readings.agentProcs.filter(r => AGENTS[r.name]).map(r => r.pid))
      pruneSessions(db.dir, pid => live.has(pid), t)
    }
  } catch {}
  try {
    if (Array.isArray(readings.agentProcs)) {
      const all = queue(db)
      recordPeaks(db, readings.agentProcs, t, null, [...all.waiting, ...all.running, ...all.finishing])
    }
  } catch {}
  try {
    if (Array.isArray(readings.agentProcs)) {
      const live = new Set(readings.agentProcs.map(r => r.pid))
      refreshSubwork(db, { live: pid => live.has(pid), now: t })
    }
  } catch {}
  return result
}

export function alive(pid) {
  if (!pid) return false
  try {
    process.kill(pid, 0)
    return true
  } catch (e) {
    return e.code === 'EPERM'
  }
}

export function record(db, job, { status, endedAt = Date.now(), durationS, peakMB, cpuS, diskMB = null, exitCode = null, ...rest }) {
  const more = { jobId: job.id ?? null, jobArrivedAt: job.arrived_at ?? null, ...rest }
  const extra = Object.entries(FIELDS).filter(([k]) => more[k] !== undefined)
  const value = v => (v === true ? 1 : v === false ? 0 : v !== null && typeof v === 'object' ? JSON.stringify(v) : v)
  return Number(db.prepare(`INSERT INTO ledger (type, label, project, session, cmd, forced, status, waited_s, duration_s, peak_mb, cpu_s, disk_mb, exit_code, started_at, ended_at${extra.map(([, c]) => `, ${c}`).join('')})
    VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?${', ?'.repeat(extra.length)})`).run(
    job.type, job.label ?? null, job.project ?? null, job.session ?? null, job.cmd ?? null, job.forced ? 1 : 0, status,
    job.started_at ? (job.started_at - job.arrived_at) / 1000 : null, durationS ?? null, peakMB ?? null, cpuS ?? null, diskMB,
    exitCode, job.started_at ? new Date(job.started_at).toISOString() : null, new Date(endedAt).toISOString(), ...extra.map(([k]) => value(more[k] ?? null))).lastInsertRowid)
}

export const supervised = j => alive(j.pid) || (j.pidStart == null && j.state === 'running' && alive(j.childPid))

export function beatLimit(j) {
  if (j.beatEvery == null) return null
  return BEAT_K * Math.max(j.beatGap ?? 0, j.beatEvery + BUSY_MS)
}

export function beatAge(j, now) {
  const limit = beatLimit(j)
  return limit == null || j.heartbeat == null || now - j.heartbeat <= limit ? null : (now - j.heartbeat) / 1000
}

export function beat(db, id, now, every, set = '', args = []) {
  db.prepare(`UPDATE jobs SET beat_gap = CASE WHEN ? - heartbeat <= ? * MAX(COALESCE(beat_gap, 0), COALESCE(beat_every, ?) + ?) THEN MAX(COALESCE(beat_gap, 0), ? - heartbeat) ELSE beat_gap END,
    heartbeat = ?, beat_every = ?${set} WHERE id = ?`).run(now, BEAT_K, every, BUSY_MS, now, now, every, ...args, id)
}

export function sweep(db, now = Date.now()) {
  const gone = []
  const all = db.prepare('SELECT * FROM jobs').all()
  const ids = new Set(all.map(j => String(j.id)))
  const owned = path.join(db.dir, OWNED_DIR)
  let files = []
  try { files = readdirSync(owned) } catch {}
  for (const f of files) if (!ids.has(f.split('.').at(-1))) try { unlinkSync(path.join(owned, f)) } catch {}
  for (const j of all) {
    if (supervised(asJob(j))) continue
    if (j.state === 'running' || j.state === 'finishing') {
      record(db, j, {
        status: 'lost', endedAt: now, durationS: j.started_at ? (now - j.started_at) / 1000 : null, peakMB: j.peak_mb, cpuS: j.cpu_s,
        pgid: j.child_pid, tmpPath: j.tmp_dir, tmpState: j.tmp_dir ? 'kept (run lost)' : null,
      })
      tellJob(db, j, 'lost', `headroom: ${who(j)} was lost: its headroom run ended without recording it; its processes may still run (headroom board)`)
    }
    disown(db.dir, j)
    db.prepare('DELETE FROM jobs WHERE id = ?').run(j.id)
    gone.push(j.id)
  }
  return gone
}

const asJob = j => ({
  id: j.id, state: j.state, type: j.type, heavy: !!j.heavy, label: j.label, project: j.project, session: j.session, priority: j.priority,
  force: !!j.forced, pid: j.pid, arrivedAt: j.arrived_at, startedAt: j.started_at, heartbeat: j.heartbeat, orphan: !alive(j.pid),
  quietS: j.quiet_s ?? null, queueWaitedS: j.queue_wait_s ?? 0, tmpDir: j.tmp_dir ?? null, childPid: j.child_pid ?? null, peakMB: j.peak_mb ?? null,
  footMB: j.foot_mb ?? null, pidStart: j.pid_start ?? null, childStart: j.child_start ?? null, beatEvery: j.beat_every ?? null, beatGap: j.beat_gap ?? null,
})

export function queue(db) {
  const all = db.prepare('SELECT * FROM jobs ORDER BY id').all().map(asJob)
  return { waiting: all.filter(j => j.state === 'waiting'), running: all.filter(j => j.state === 'running'), finishing: all.filter(j => j.state === 'finishing') }
}

export const history = (db, since) =>
  db.prepare('SELECT at, memory_free AS memoryFree, load_per_core AS loadPerCore, free_gb AS freeGB FROM readings WHERE at >= ? ORDER BY at').all(since)

export function runs(db, limits) {
  const by = {}
  const slot = (type, project) => ((by[type] ??= { projects: {} }).projects[project ?? ''] ??= { ok: [], n: 0, failed: 0 })
  const rows = db.prepare(`SELECT type, project, duration_s AS durationS, peak_mb AS peakMB, mem_basis AS memBasis, cpu_s AS cpuS, disk_peak_mb AS diskPeakMB, disk_peak_swap_mb AS diskPeakSwapMB,
    load_avg AS loadAvg FROM ledger WHERE status = 'done' AND exit_code = 0 AND COALESCE(instant_fail, 0) = 0 ORDER BY id DESC`).all()
  for (const { project, ...r } of rows) {
    const s = slot(r.type, project)
    s.n++
    if (s.ok.length < limits.queue.measuredLastRuns) s.ok.push(r)
  }
  for (const r of db.prepare("SELECT type, project, COUNT(*) AS n FROM ledger WHERE status = 'done' AND exit_code != 0 AND COALESCE(instant_fail, 0) = 0 GROUP BY type, project").all()) slot(r.type, r.project).failed = r.n
  return by
}

export const loadEstimates = (db, types, limits) => estimates(types, runs(db, limits), { calm: limits.queue.calmLoadPerCore })

export const instantFails = (db, project, since) =>
  db.prepare('SELECT id, session, type, ended_at AS endedAt FROM ledger WHERE instant_fail = 1 AND project IS ? AND ended_at >= ? ORDER BY id').all(project ?? null, new Date(since).toISOString())

export function today(db, now = Date.now()) {
  const day = new Date(now)
  day.setHours(0, 0, 0, 0)
  const r = db.prepare(`SELECT COUNT(*) AS runs, COALESCE(SUM(waited_s), 0) AS waitedS, COALESCE(SUM(waited_s >= 1), 0) AS queued,
    COALESCE(SUM(status = 'done' AND exit_code != 0 AND COALESCE(instant_fail, 0) = 0), 0) AS failed, COALESCE(SUM(instant_fail = 1), 0) AS failedFast,
    COALESCE(SUM(status = 'lost'), 0) AS lost, COALESCE(SUM(CASE WHEN tmp_state LIKE 'kept%' THEN tmp_left_mb ELSE 0 END), 0) AS tmpKeptMB
    FROM ledger WHERE ended_at >= ?`).get(day.toISOString())
  return { since: day.toISOString(), ...r, waitedS: Math.round(r.waitedS), tmpKeptMB: Math.round(r.tmpKeptMB * 10) / 10 }
}

export const ROW = `id, type, label, project, session, cmd, forced, status, exit_code AS exitCode, signal, waited_s AS waitedS, duration_s AS durationS,
  peak_mb AS peakMB, cpu_s AS cpuS, cores_used AS coresUsed, load_start AS loadStart, load_avg AS loadAvg, disk_peak_mb AS diskPeakMB,
  disk_peak_swap_mb AS diskPeakSwapMB, swap_grew_mb AS swapGrewMB, tmp_left_mb AS tmpLeftMB, tmp_files AS tmpFiles, tmp_at_least AS tmpAtLeast,
  tmp_state AS tmpState, tmp_path AS tmpPath, cwd_grew_mb AS cwdGrewMB, watch_grew AS watchGrew, quiet_max_s AS quietMaxS, pgid,
  est_minutes AS estMinutes, est_mem_mb AS estMemMB, est_basis AS estBasis, measure_ms AS measureMs,
  left_alive AS leftAlive, left_procs AS leftProcs, overdue, stopped_by AS stoppedBy, instant_fail AS instantFail, started_at AS startedAt, ended_at AS endedAt`

export function rows(db, where = '', args = [], limit = -1) {
  return db.prepare(`SELECT ${ROW} FROM ledger ${where} ORDER BY id DESC LIMIT ?`).all(...args, limit).map(r => ({
    ...r, forced: !!r.forced, tmpAtLeast: r.tmpAtLeast == null ? null : !!r.tmpAtLeast,
    watchGrew: r.watchGrew ? JSON.parse(r.watchGrew) : null, leftProcs: r.leftProcs ? JSON.parse(r.leftProcs) : null, overdue: r.overdue == null ? null : !!r.overdue, measureMs: r.measureMs ? JSON.parse(r.measureMs) : null,
    instantFail: !!r.instantFail,
  }))
}

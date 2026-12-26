import { execFile, spawn } from 'node:child_process'
import { mkdirSync, readFileSync, rmSync } from 'node:fs'
const fakeFreeGB = f => { const j = JSON.parse(readFileSync(f, 'utf8')); return (j.readings ?? j).disk?.freeGB ?? null }
import os from 'node:os'
import path from 'node:path'
import { readDisk } from './read.mjs'
import { decide, estOf, expectedWait, inLine, remaining, standingText } from './admit.mjs'
import { adjust, estimateOf, slowdown } from './estimate.mjs'
import { alive, beat, instantFails, loadEstimates, open, queue, reading, record, sampleMemory, sweep, tmpRoot, tx } from './store.mjs'
import { du, quietFor, swapMB, walk } from './measure.mjs'
import { endLines, isInstant, overdueOf, overdueText } from './report.mjs'
import { expire } from './residue.mjs'
import { active, noteLines, touch } from './notes.mjs'
import { gb, roughSpan, size, span, who } from './format.mjs'
import { holdersFor } from './holders.mjs'
import { findHint, keyOf } from './hints.mjs'
import { shadowStep } from './shadow.mjs'
import { disown, find, finishedLine, job as tellJob, own, who as tellWho } from './tell.mjs'

export { span }
export const SIGNALS = ['SIGINT', 'SIGTERM', 'SIGHUP']
const sleep = ms => new Promise(r => setTimeout(r, ms))
const sigNum = s => os.constants.signals[s] ?? 0
const brief = e => String(e?.message ?? e).split('\n')[0].slice(0, 160)
const warn = line => process.stderr.write(line + '\n')

export function parseTime(t) {
  const [d, rest] = t.includes('-') ? t.split('-') : [0, t]
  return +d * 86400 + rest.split(':').reverse().reduce((s, v, i) => s + +v * 60 ** i, 0)
}

export function psRows(psText, now = Date.now()) {
  const [head = '', ...lines] = String(psText ?? '').split('\n')
  const cols = head.trim().split(/\s+/)
  const fixed = cols.at(-1) === 'COMM' ? cols.length - 1 : cols.length
  return lines.map(l => l.trim().split(/\s+/)).filter(r => r.length >= fixed && /^\d+$/.test(r[0])).map(r => {
    const v = Object.fromEntries(cols.slice(0, fixed).map((c, i) => [c, r[i]]))
    const comm = r.slice(fixed)
    return {
      pid: +v.PID, ppid: +v.PPID, pgid: +v.PGID, rss: +v.RSS, cpu: parseTime(v.TIME ?? '0:00'),
      start: v.ELAPSED == null ? null : now - parseTime(v.ELAPSED) * 1000, name: comm.length ? path.basename(comm.join(' ')) : '?',
    }
  })
}

function known(rows, members) {
  const byPid = new Map(rows.map(r => [r.pid, r]))
  const out = []
  for (const [pid, start] of members instanceof Map ? members : [...members].map(p => [p, null])) {
    const r = byPid.get(pid)
    if (r && (start == null || r.start == null || Math.abs(r.start - start) < 3000)) out.push(pid)
    else if (members instanceof Map) members.delete(pid)
  }
  return out
}

export function tree(rows, root, members = new Map()) {
  const present = new Set(rows.map(r => r.pid))
  const kids = new Map()
  for (const r of rows) kids.set(r.ppid, [...(kids.get(r.ppid) ?? []), r.pid])
  const out = new Set(), todo = [root, ...known(rows, members)].filter(p => p != null && present.has(p))
  while (todo.length) {
    const p = todo.pop()
    if (out.has(p) || p <= 1 || p === process.pid) continue
    out.add(p)
    todo.push(...(kids.get(p) ?? []))
  }
  return out
}

export function stillAlive(psText, root, members = new Map()) {
  const rows = psRows(psText)
  const t = tree(rows, root, members)
  return rows.filter(r => r.pid !== root && t.has(r.pid)).map(r => ({ pid: r.pid, name: r.name }))
}

export function treeUsage(psText, root, seen = new Map(), members = new Map(), now = Date.now()) {
  const rows = psRows(psText, now)
  const t = tree(rows, root, members)
  let rss = 0
  for (const r of rows) {
    if (!t.has(r.pid)) continue
    rss += r.rss
    if (!members.has(r.pid)) members.set(r.pid, r.start)
    seen.set(r.pid, Math.max(seen.get(r.pid) ?? 0, r.cpu))
  }
  return { rssMB: Math.round(rss / 1024), cpuS: Math.round([...seen.values()].reduce((a, b) => a + b, 0) * 100) / 100 }
}

const ps = () => new Promise(resolve =>
  execFile('/bin/ps', ['-Ao', 'pid,ppid,pgid,rss,time,etime,comm'], { timeout: 3000, maxBuffer: 8 << 20, env: { ...process.env, LC_ALL: 'C' } }, (e, out) => resolve(e ? null : out)))

export const slowNote = estimates => {
  const f = Object.values(estimates)[0]?.factor ?? 1
  return f > 1 ? `, times scaled for a Mac ${f.toFixed(1)}x overbooked` : ''
}

export function heldBy(job, { waiting, running, estimates, decision, now }) {
  if (decision.blocked[job.id] === 'mac') return "held by the Mac's state, not by other jobs"
  if (decision.blocked[job.id] === 'stuck') return 'stuck, too big even after Headroom jobs end'
  const ahead = [...waiting].sort(inLine).filter(w => w.id !== job.id && inLine(w, job) < 0)
  const parts = [...running.map(r => `running ${who(r, decision.running?.[r.id] ? standingText(decision.running[r.id]) : `about ${span(remaining(r, estimates, now))} left`)}`), ...ahead.map(w => `waiting ${who(w)}`)]
  if (!parts.length) return "held by Headroom's queue rules"
  return `behind other Headroom jobs: ${parts.slice(0, 3).join(', ')}${parts.length > 3 ? ` and ${parts.length - 3} more` : ''}`
}

export function waitLine(job, ctx) {
  const { waiting, estimates, decision } = ctx
  const pos = [...waiting].sort(inLine).findIndex(w => w.id === job.id) + 1
  const why = roundSizes(decision.because[job.id] ?? 'deciding')
  const wait = expectedWait(job, ctx)
  const next = why === 'the Mac says stop' ? 'it starts by itself once that clears (--max-wait N gives up)' : 'it starts by itself (--force after "run" starts it now, --max-wait N gives up)'
  return `headroom: waiting, ${pos} of ${waiting.length} in line, ${heldBy(job, ctx)}: ${why}; estimated wait ${wait == null ? 'unknown' : span(wait)}${wait ? slowNote(estimates) : ''}; ${next}`
}

export const holderText = h => `${h.name} ${size(h.mb)}${h.session ? ` (session ${h.session})` : ''}`
export const roundSizes = text => String(text ?? '').replace(/(\d+) MB/g, (_, n) => gb(+n))

export const shownKey = (job, { decision }) => `${decision.blocked[job.id] ?? ''} ${String(decision.because[job.id] ?? '').replace(/\d+(?:\.\d+)?/g, '#')}`

function stuckLines(job, ctx, n, held = []) {
  const basis = estOf(ctx.estimates, job).basis ?? 'guess'
  const disk = n.resource === 'disk'
  return [
    `headroom: stuck: needs ${gb(n.needMB)}${disk ? ' disk' : ''} (${basis}), ${disk ? 'free above the floor' : 'room'} ${gb(n.afterMB)} even after Headroom jobs end`,
    ...held,
    `headroom: options: stop this, rerun with --force after "run"; ${disk ? 'free disk space' : 'use fewer workers; stop your own leftovers'}`,
  ]
}

export function waitLines(job, ctx, holders = []) {
  const n = ctx.decision.need?.[job.id]
  const held = n?.resource === 'memory' && holders.length ? [`headroom: held by: ${holders.map(holderText).join(', ')}`] : []
  if (ctx.decision.blocked[job.id] !== 'stuck' || !n) return [waitLine(job, ctx), ...held]
  return stuckLines(job, ctx, n, held)
}

export async function step(db, limits, types, me, admit = true, every = 0) {
  const r = await reading(db, limits)
  let seen = null
  const st = tx(db, () => {
    const now = Date.now()
    if (me != null) beat(db, me, now, every)
    sweep(db, now)
    const { waiting, running } = queue(db)
    const estimates = adjust(loadEstimates(db, types, limits), slowdown(r.readings, limits.queue.maxSlowdown))
    const decision = decide({ waiting, running, reading: r.readings, verdict: r.verdict, estimates, limits, now })
    seen = { waiting, running, reading: r.readings, verdict: r.verdict, estimates, limits, now, decision }
    if (admit) for (const id of decision.admit) db.prepare("UPDATE jobs SET state = 'running', started_at = ? WHERE id = ? AND state = 'waiting'").run(now, id)
    const mine = me == null ? null : db.prepare('SELECT state FROM jobs WHERE id = ?').get(me)
    return { now, ...(admit && decision.admit.length ? queue(db) : { waiting, running }), estimates, decision, reading: r, state: mine?.state ?? null }
  })
  if (admit && seen) try { shadowStep(db, seen) } catch {}
  return st
}

function direct(argv) {
  return new Promise(resolve => {
    let child, hits = 0, settled = false
    const fwd = sig => { hits++; try { child?.kill(hits > 1 ? 'SIGKILL' : sig) } catch {} }
    const end = code => {
      if (settled) return
      settled = true
      for (const s of SIGNALS) process.off(s, fwd)
      resolve(code)
    }
    for (const s of SIGNALS) process.on(s, fwd)
    try {
      child = spawn(argv[0], argv.slice(1), { stdio: 'inherit' })
    } catch (e) {
      warn(`headroom: could not start ${argv[0]}: ${e.code ?? brief(e)} (check the command name and PATH)`)
      return end(127)
    }
    child.on('error', e => { warn(`headroom: could not start ${argv[0]}: ${e.code ?? brief(e)} (check the command name and PATH)`); end(127) })
    child.on('exit', (c, s) => end(c ?? 128 + sigNum(s)))
  })
}

async function failOpen(reason, argv, leave) {
  leave?.()
  warn(`headroom: not measuring this run (${reason}); running the command anyway`)
  const code = await direct(argv)
  leave?.()
  return code
}

export async function run(limits, types, o) {
  const note = o.quiet ? () => {} : warn
  let db = null, id = null
  const leave = () => {
    try { if (db && id != null) db.prepare('DELETE FROM jobs WHERE id = ?').run(id) } catch {}
    if (db && id != null) disown(db.dir, { id, session: o.session })
  }
  const quit = sig => {
    leave()
    warn(`headroom: stopped by ${sig} sent to headroom run while it waited (for example a command timeout); the command never started`)
    process.exit(128 + sigNum(sig))
  }
  const release = () => { for (const s of SIGNALS) process.off(s, quit) }
  for (const s of SIGNALS) process.on(s, quit)
  let res
  try {
    if (o.broken) throw o.broken
    try {
      db = open()
    } catch (e) {
      res = { failOpen: `Headroom's state database could not be opened: ${brief(e)}` }
    }
    if (db) {
      let rows = null
      try { rows = psRows(await ps()) } catch {}
      const owner = find(o.session, db.dir, rows)
      o = { ...o, session: owner.sid, agent: owner.agent, bg: owner.bg }
    }
    if (db) try { expire(db, limits) } catch {}
    if (db && o.label == null) try {
      const name = findHint(db, keyOf(o.argv), { session: o.session, mine: process.env.CLAUDE_CODE_SESSION_ID ?? null })
      if (name) o = { ...o, label: name }
    } catch {}
    if (db && !o.quiet) try {
      touch(db)
      for (const l of noteLines(active(db, { project: path.basename(process.cwd()), notSession: o.session }), 3)) warn(`headroom: ${l}`)
    } catch {}
    if (db) res = await queueUp(db, limits, types, o, note, i => { id = i })
  } catch (e) {
    res = { failOpen: `Headroom failed while queueing: ${brief(e)}` }
  }
  if (res.code != null || res.failOpen) release()
  if (res.code != null) return res.code
  if (res.failOpen) return failOpen(res.failOpen, o.argv, leave)
  return supervise(db, limits, res.id, o, estimateOf(res.st.estimates, o.type.name, path.basename(process.cwd())), note, leave, release)
}

async function queueUp(db, limits, types, { type, argv, label, priority = 0, maxWait = null, force = false, session = null, agent = null, bg = null }, note, setId) {
  const q = limits.queue
  const arrived = Date.now()
  const bgv = bg == null ? null : bg ? 1 : 0
  const id = Number(db.prepare(`INSERT INTO jobs (state, type, heavy, label, project, session, agent, bg, cmd, priority, forced, pid, arrived_at, heartbeat)
    VALUES ('waiting', ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`).run(type.name, type.heavy ? 1 : 0, label ?? null, path.basename(process.cwd()), session, agent, bgv,
    argv.join(' ').slice(0, 512), priority, force ? 1 : 0, process.pid, arrived, arrived).lastInsertRowid)
  setId(id)
  own(db.dir, { id, session, bg: bgv })
  let shown = 0, polled = arrived, lastWhy = null, lastKey = null
  for (;;) {
    const st = await step(db, limits, types, id, true, (Number(process.env.HEADROOM_POLL_SECONDS) || q.pollSeconds) * 1000)
    if (st.state === 'running') {
      const w = (Date.now() - arrived) / 1000
      if (shown && w >= 2) warn(`headroom: starting after ${span(w)} waiting${lastWhy ? ` (was held: ${lastWhy})` : ''}`)
      return { id, st }
    }
    if (st.state == null) return { failOpen: 'its place in the queue disappeared, removed by another Headroom process' }
    if (st.decision.blocked[id] === 'queue') {
      try { db.prepare('UPDATE jobs SET queue_wait_s = COALESCE(queue_wait_s, 0) + ? WHERE id = ?').run((st.now - polled) / 1000, id) } catch {}
    }
    polled = st.now
    const me = st.waiting.find(w => w.id === id)
    const waited = (Date.now() - arrived) / 1000
    if (maxWait != null && waited >= maxWait) {
      let row = null
      try { row = db.prepare('SELECT * FROM jobs WHERE id = ?').get(id) } catch {}
      try { db.prepare('DELETE FROM jobs WHERE id = ?').run(id) } catch {}
      if (row) {
        tellJob(db, row, 'gaveup', `headroom: ${tellWho(row)} gave up after ${span(waited)} waiting (--max-wait ${maxWait}) without running: ${roundSizes(st.decision.because[id] ?? 'not admitted')}`)
        disown(db.dir, row)
      }
      warn(`headroom: gave up after ${span(waited)} (--max-wait ${maxWait}) without running the command, ${heldBy(me, st)}: ${st.decision.because[id] ?? 'not admitted'}; exit 75: try again later, raise --max-wait, or add --force after "run"`)
      return { code: 75 }
    }
    const why = st.decision.because[id] ?? null
    const key = shownKey(me, st)
    if (!shown || key !== lastKey || st.now - shown >= q.statusEverySeconds * 1000) {
      let holders = []
      if (st.decision.need?.[id]?.resource === 'memory') try { holders = holdersFor(st.reading, [...st.waiting, ...st.running], db.dir) } catch {}
      for (const l of waitLines(me, st, holders)) warn(l)
      shown = st.now
      lastWhy = why
      lastKey = key
    }
    const pollMs = (Number(process.env.HEADROOM_POLL_SECONDS) || q.pollSeconds) * 1000
    await sleep(maxWait == null ? pollMs : Math.max(10, Math.min(pollMs, maxWait * 1000 - (Date.now() - arrived))))
  }
}

function makeTmp(db, id) {
  const root = tmpRoot()
  try {
    mkdirSync(root, { recursive: true })
    for (let i = 0; ; i++) {
      const dir = path.join(root, `j${id}-${Math.random().toString(36).slice(2, 5)}`)
      try {
        mkdirSync(dir)
      } catch (e) {
        if (e.code === 'EEXIST' && i < 5) continue
        throw e
      }
      db.prepare('UPDATE jobs SET tmp_dir = ? WHERE id = ?').run(dir, id)
      return dir
    }
  } catch (e) {
    warn(`headroom: could not make a temp folder for this run (Headroom's own problem), so TMPDIR is left as it was: ${brief(e)}`)
    try { db.prepare('UPDATE jobs SET tmp_dir = NULL WHERE id = ?').run(id) } catch {}
    return null
  }
}

async function supervise(db, limits, id, o, estimate, note, leave, release) {
  const { type, argv, keepTmp, ownTmp } = o
  const q = limits.queue
  const cwd = process.cwd()
  let job, tmp, watch, before
  try {
    watch = limits.watch.map(w => ({ name: w, dir: path.resolve(cwd, w) }))
    job = db.prepare('SELECT * FROM jobs WHERE id = ?').get(id)
    if (!job) throw new Error('its place in the queue disappeared, removed by another Headroom process')
    tmp = ownTmp ? makeTmp(db, id) : null
    before = await Promise.all([du(cwd, q.duSeconds), ...watch.map(w => du(w.dir, q.duSeconds))])
  } catch (e) {
    if (tmp) try { rmSync(tmp, { recursive: true, force: true }) } catch {}
    release()
    return failOpen(`Headroom failed before starting the command: ${brief(e)}`, argv, leave)
  }
  let recordError = null
  const guard = fn => { try { return fn() } catch (e) { recordError ??= e } }
  const cores = os.cpus().length || 1
  const free0 = guard(() => readDisk().freeBytes) ?? null, swap0 = swapMB()
  const loadStart = os.loadavg()[0] / cores
  const start = Date.now()
  const seen = new Map(), samples = [], members = new Map()
  let peak = 0, cpuS = 0, timer = null, done = false, exited = false
  let minFree = free0, swapAtPeak = 0, loadSum = loadStart, loadN = 1, quietMax = 0, warned = false, late = false, stalls = 0
  const usualS = (estimate?.usualMinutes ?? estimate?.minutes ?? 0) * 60
  const guessed = !estimate || estimate.source === 'guess'
  const env = tmp ? { ...process.env, TMPDIR: tmp + '/' } : process.env
  let child = null, spawnError = null
  release()
  try {
    child = spawn(argv[0], argv.slice(1), { stdio: 'inherit', env })
  } catch (e) {
    spawnError = e
  }
  guard(() => db.prepare('UPDATE jobs SET child_pid = ?, free_before = ? WHERE id = ?').run(child?.pid ?? null, free0, id))
  const disk = () => {
    try {
      const f = readDisk().freeBytes
      if (minFree == null || f < minFree) {
        minFree = f
        const s = swapMB()
        swapAtPeak = s == null || swap0 == null ? null : Math.max(0, s - swap0)
      }
    } catch {}
  }
  const sample = async () => {
    try {
      const out = child?.pid && !done ? await ps() : null
      if (done) return
      const now = Date.now()
      if (out) {
        const u = treeUsage(out, exited ? null : child.pid, seen, members, now)
        peak = Math.max(peak, u.rssMB)
        cpuS = Math.max(cpuS, u.cpuS)
        samples.push({ t: now, cpuS })
        while (samples.length > 2 && cpuS - samples[1].cpuS >= 1) samples.shift()
      }
      disk()
      try { sampleMemory(db, now, q.sampleSeconds * 1000) } catch {}
      loadSum += os.loadavg()[0] / cores
      loadN++
      const quiet = quietFor(samples)
      quietMax = Math.max(quietMax, quiet)
      const stalled = quiet >= q.stallSeconds
      if (stalled && !warned) {
        stalls++
        warn(`headroom: this command used almost no CPU for ${roughSpan(quiet)}: it may be stalled or waiting on something; Headroom leaves it running`)
        tellJob(db, job, `stalled${stalls}`, `headroom: ${tellWho(job)} used almost no CPU for ${roughSpan(quiet)}: it may be stalled; slot freed, Headroom leaves it running`)
      }
      if (!stalled && warned) tellJob(db, job, `resumed${stalls}`, `headroom: ${tellWho(job)} uses CPU again; slot taken again`)
      warned = stalled
      const ov = overdueOf((now - start) / 1000, usualS * Math.min(q.maxSlowdown, Math.max(1, os.loadavg()[0] / cores)), guessed, q)
      if (ov.overdue && !late) {
        warn(`headroom: this command is ${overdueText(ov)}; Headroom leaves it running`)
        tellJob(db, job, 'overdue', `headroom: ${tellWho(job)} is ${overdueText(ov)}; slot freed, Headroom leaves it running`)
      }
      late ||= ov.overdue
      try { beat(db, id, now, q.sampleSeconds * 1000, ', peak_mb = ?, cpu_s = ?, quiet_s = ?', [peak, cpuS, stalled ? Math.round(quiet) : null]) } catch {}
    } catch (e) {
      recordError ??= e
    } finally {
      if (!done) timer = setTimeout(sample, q.sampleSeconds * 1000)
    }
  }
  const treeNow = async () => {
    const out = await ps()
    return out ? tree(psRows(out), exited ? null : child.pid, members) : new Set(exited ? [] : [child.pid])
  }
  const killTree = async () => {
    for (const p of await treeNow()) try { process.kill(p, 'SIGKILL') } catch {}
    if (!exited) try { child.kill('SIGKILL') } catch {}
  }
  let stopSig = null, stopping = null, hits = 0
  const onSignal = sig => {
    hits++
    if (hits > 1) { stopping = Promise.all([stopping, killTree()]); return }
    stopSig = sig
    try { if (!exited) child.kill(sig) } catch {}
    stopping = (async () => {
      const until = Date.now() + (q.stopGraceSeconds ?? 10) * 1000
      while (Date.now() < until) {
        await sleep(300)
        if (exited && !(await treeNow()).size) return
      }
      await killTree()
    })().catch(() => {})
  }
  let code, signal, why
  if (!child) [code, signal, why] = [127, null, `could not start ${argv[0]}: ${spawnError.code ?? brief(spawnError)} (check the command name and PATH; nothing ran)`]
  else {
    timer = setTimeout(sample, 250)
    for (const s of SIGNALS) process.on(s, onSignal)
    ;[code, signal, why] = await new Promise(resolve => {
      let settled = false
      const end = v => { if (!settled) { settled = true; exited = true; resolve(v) } }
      child.on('error', e => end([127, null, `could not start ${argv[0]}: ${e.code ?? brief(e)} (check the command name and PATH; nothing ran)`]))
      child.on('exit', (c, s) => end([c ?? 128 + sigNum(s), s, null]))
    })
  }
  done = true
  clearTimeout(timer)
  const durationS = (Date.now() - start) / 1000
  if (stopping) await stopping
  if (stopSig) warn(`headroom: stopped by ${stopSig} sent to headroom run (for example a command timeout); the command was stopped too`)
  if (why) warn(`headroom: ${why}`)
  try {
    guard(() => db.prepare("UPDATE jobs SET state = 'finishing' WHERE id = ?").run(id))
    try { beat(db, id, Date.now(), Math.max(q.duSeconds * (1 + watch.length), q.walkSeconds) * 1000) } catch {}
    const finalPs = child?.pid ? await ps() : null
    const left = finalPs ? stillAlive(finalPs, child.pid, members) : [...members.keys()].filter(p => p !== child?.pid && alive(p)).map(pid => ({ pid, name: '?' }))
    disk()
    const swapEnd = swapMB()
    const stats = {
      status: 'done', durationS, peakMB: peak, cpuS, exitCode: code, signal, pgid: child?.pid ?? null, stoppedBy: stopSig,
      diskPeakMB: free0 == null || minFree == null ? null : Math.max(0, Math.round((free0 - minFree) / 1e6)), diskPeakSwapMB: swapAtPeak,
      swapGrewMB: swapEnd == null || swap0 == null ? null : swapEnd - swap0,
      loadStart: Math.round(loadStart * 100) / 100, loadAvg: Math.round((loadSum / loadN) * 100) / 100,
      coresUsed: durationS > 0 ? Math.round((cpuS / durationS) * 10) / 10 : null, quietMaxS: Math.round(quietMax),
      estMinutes: estimate?.usualMinutes ?? estimate?.minutes ?? null, estMemMB: estimate?.memMB ?? null, estBasis: estimate?.basis ?? null,
      leftAlive: left.length, leftProcs: left.length ? left : null, overdue: late,
    }
    stats.instantFail = isInstant(stats, q)
    const measured = { duBefore: before[0].ms }
    if (tmp) {
      const w = walk(tmp, { maxEntries: q.walkMaxEntries, maxMs: q.walkSeconds * 1000 })
      measured.walk = w.ms
      let state = left.length ? 'kept, still in use' : keepTmp ? 'kept (--keep-tmp)' : w.files || w.atLeast ? 'kept' : 'removed'
      if (state === 'removed') {
        try { rmSync(tmp, { recursive: true, force: true }) } catch (e) { state = `kept, could not remove (${e.code ?? brief(e)})` }
      }
      Object.assign(stats, { tmpLeftMB: w.mb, tmpFiles: w.files, tmpAtLeast: w.atLeast, tmpState: state, tmpPath: tmp })
    }
    const after = await Promise.all([du(cwd, q.duSeconds), ...watch.map(w => du(w.dir, q.duSeconds))])
    measured.duAfter = after[0].ms
    const grew = i => (before[i].mb == null || after[i].mb == null ? null : Math.round((after[i].mb - before[i].mb) * 10) / 10)
    stats.cwdGrewMB = grew(0)
    if (watch.length) stats.watchGrew = Object.fromEntries(watch.map((w, i) => [w.name, grew(i + 1)]))
    stats.measureMs = measured
    job.started_at = start
    const runId = guard(() => tx(db, () => {
      const n = record(db, job, stats)
      db.prepare('DELETE FROM jobs WHERE id = ?').run(id)
      return n
    }))
    let freeGB = null, instantOthers = null
    try { freeGB = process.env.HEADROOM_FAKE_READING ? fakeFreeGB(process.env.HEADROOM_FAKE_READING) : readDisk().freeGB } catch {}
    if (stats.instantFail) try {
      instantOthers = instantFails(db, job.project, Date.now() - q.instantFailWindowMinutes * 60000).filter(o => o.id !== runId && !(job.session && o.session === job.session))
    } catch {}
    const row = { ...stats, type: type.name, waitedS: (job.started_at - job.arrived_at) / 1000, instantOthers }
    for (const l of endLines(row, { freeGB, limits })) (l.startsWith('headroom: attention') ? warn : note)(l)
    tellJob(db, job, 'finished', finishedLine(job, row))
    disown(db.dir, job)
  } catch (e) {
    recordError ??= e
  } finally {
    for (const s of SIGNALS) process.off(s, onSignal)
  }
  if (recordError) {
    leave()
    warn(`headroom: could not record the run: ${brief(recordError)} (Headroom's own problem; the command's output and exit code are unaffected)`)
  }
  return code
}

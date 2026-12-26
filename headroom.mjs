#!/usr/bin/env node
import { execFile } from 'node:child_process'
import { existsSync, readFileSync } from 'node:fs'
import path from 'node:path'
import { readAll } from './lib/read.mjs'
import { judge } from './lib/verdict.mjs'
import { loadLimits } from './lib/limits.mjs'
import { buildTypes, locate, describe } from './lib/types.mjs'
import { baseRoom, decide, expectedWait } from './lib/admit.mjs'
import { estimateOf, forecast, projectKey } from './lib/estimate.mjs'
import { instantFails, loadEstimates, open, queue, reading, rows, stateDir, sweep, tmpRoot, tx, verdictLine } from './lib/store.mjs'
import { run as headroomRun, slowNote, step } from './lib/run.mjs'
import { answer, hookConfig, hookSees, installText, mergeHooks } from './lib/hook.mjs'
import { diskEffect, instantHereText, lastText, ledgerText, procList, typeSummary } from './lib/report.mjs'
import { active, checkNote, cleanSession, listLine, noteJson, noteLines, post, remove, scope, touch, writeFile } from './lib/notes.mjs'
import { agentList, boardData, sessionRows } from './lib/board.mjs'
import { PROCS_ARGS, agents, leftovers, parseProcs, procsText } from './lib/procs.mjs'
import { sessionFacts } from './lib/sessions.mjs'
import { attachNotes, refreshSubwork } from './lib/subwork.mjs'
import { clean, cleanText, keptFolders, leftByType, oldTmp, residueText } from './lib/residue.mjs'
import { roughSpan, size, span } from './lib/format.mjs'
import { shadowReport, shadowText } from './lib/shadow.mjs'

const USAGE = `usage: node headroom.mjs <command>
  status [--json]   what the Mac has left, one line per resource, Headroom's queue, then the verdict
  check             one line: go, light or stop with reasons; exits 0, 10 or 20
  run [--type T] [--label TEXT] [--priority N] [--max-wait SECONDS] [--force] [--session ID] [--env NAME] [--keep-tmp] [--no-own-tmp] [--quiet] -- <command> [args...]
                    wait for a turn, run the command, report what it used and left behind on stderr; exits with the command's code, 75 if --max-wait ran out
  board [--json]    who runs what, who waits and why
  room [--json]     how many more of each type fit right now
  ledger [--json] [--type T]
                    finished runs per type: durations, memory, disk, left behind, estimate basis
  last [N] [--session ID] [--type T] [--json]
                    the last N finished runs (default 5) with every recorded number
  plan [--json] -- <command>
                    type, estimate, whether it would start now and its expected effect; runs nothing
  residue [--json] [--clean-headroom-tmp]
                    files left behind: Headroom's kept temp folders, leftovers per type, old entries in the temp folder
  shadow [--json]   what looser memory rules would have started earlier, and what happened
  procs [--json]    processes hanging around outside Headroom: spinning, forgotten wait loops, long-lived; stops nothing
  note "<text>" [--all] [--for HOURS] [--session ID]
                    warn the other agents: a note for this project (--all: the whole Mac), 4 hours unless --for (at most 72)
  note --done <id>  remove a note (anyone may)
  notes [--json] [--everything]
                    active notes for this project and the whole Mac (--everything: all projects), newest first
  view [--port N] [--stay]
                    a live page on 127.0.0.1 (port 4700): the Mac's resources, Headroom's jobs, what eats the most; read-only, stops after 15 min unused
  hook              PreToolUse hook: reads the agent's JSON on stdin, denies heavy commands with a headroom run line
  install --print [claude|codex] [--into FILE [--remove]]
                    print the hook settings for Claude Code and Codex; with an agent, its JSON only;
                    --into: FILE with Headroom's hooks merged in (--remove: taken out); writes nothing`

const CODES = { go: 0, light: 10, stop: 20 }
const PRESSURE = { 1: 'normal', 2: 'warning', 4: 'critical' }
const gb = b => (b == null ? '?' : (b / 1e9).toFixed(1))
const q = v => v ?? '?'
const hm = (m, state) => (m == null ? 'no estimate' : `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')} ${state === 'charging' ? 'to full' : 'left'}`)
const short = s => (s.length > 28 ? s.slice(0, 27) + '…' : s)
const row = (k, text) => `${k.padEnd(9)} ${text}`
const sid = s => (s ? s.slice(0, 8) : '-')
const est = e => `${forecast(e)}, ${size(e.memMB)}, ${e.cpu} cores, ${size(e.diskMB)} disk; estimate: ${e.basis}`

const SHOW = {
  memory: m => `${gb(m.totalBytes)} GB, ${q(m.freePercent)}% free${m.availableMB == null ? '' : `, ${size(m.availableMB)} available, floor ${size(m.floorMB)}${m.swapping ? ', swapping' : ''}`}, pressure ${PRESSURE[m.pressureLevel] ?? q(m.pressureLevel)}, swap ${q(m.swapUsedMB && Math.round(m.swapUsedMB))}/${q(m.swapTotalMB && Math.round(m.swapTotalMB))} MB`,
  cpu: c => `${c.cores} cores (${q(c.performanceCores)}P+${q(c.efficiencyCores)}E), load ${c.load.join(' ')}, ${c.perCore} per core`,
  disk: d => `${d.freeGB} GB free of ${gb(d.totalBytes)} GB, ${d.usedPercent}% used`,
  battery: b => (b.present ? `${b.percent}%, ${b.state}, ${hm(b.minutesRemaining, b.state)}, ${q(b.source)}` : `none, ${q(b.source)}`),
  thermal: t => (t.speedLimit == null ? 'no CPU speed limit recorded' : t.speedLimit >= 100 ? 'CPU speed 100%, not throttled' : `CPU speed limited to ${t.speedLimit}%`),
  network: n => (n.defaultRoute ? `default route via ${n.interface}` : 'no default route'),
  gpu: g => `${g.utilPercent}%`,
}
const mbps = b => (b / 1e6).toFixed(1)
const netLine = n => (n?.inBps == null ? `unknown (${n ? 'needs a second reading' : 'no reading'})` : `↓${mbps(n.inBps)} MB/s ↑${mbps(n.outBps)} MB/s`)

function status({ readings: r, errors = {}, headroom, headroomError, ...v }) {
  const lines = Object.entries(SHOW).map(([k, f]) => row(k, r[k] ? f(r[k]) : `unknown (${errors[k] ?? 'no reading'})`))
  lines.push(row('net', netLine(r.network)))
  const p = r.processes
  if (p) {
    lines.push(row('top mem', p.topMemory.map(x => `${short(x.name)} ${x.rssMB} MB`).join(', ')))
    lines.push(row('top cpu', p.topCpu.map(x => `${short(x.name)} ${x.cpu}%`).join(', ')))
    lines.push(row('heavy', Object.entries(p.heavy).map(([k, n]) => `${k} ${n}`).join(', ')))
  } else lines.push(row('processes', `unknown (${errors.processes ?? 'no reading'})`))
  lines.push(row('leftovers', r.leftovers ? `${r.leftovers.summary} (headroom procs lists them)` : `unknown (${errors.leftovers ?? 'no reading'})`))
  lines.push(row('headroom', headroom ? `${headroom.running} running, ${headroom.waiting} waiting` : `unknown (${headroomError})`))
  lines.push(row('verdict', verdictLine(v)))
  return lines.join('\n')
}

function fail(msg) {
  process.stderr.write(`headroom: ${msg}\n`)
  process.exitCode = 2
}

function runArgs(args) {
  const o = { priority: 0, force: false, keepTmp: false, ownTmp: null, quiet: process.env.HEADROOM_QUIET === '1' }
  let i = 0
  for (; i < args.length; i++) {
    const a = args[i]
    if (a === '--') { i++; break }
    if (a === '--force') o.force = true
    else if (a === '--quiet') o.quiet = true
    else if (a === '--keep-tmp') o.keepTmp = true
    else if (a === '--no-own-tmp') o.ownTmp = false
    else if (['--type', '--label', '--priority', '--max-wait', '--session', '--env'].includes(a)) o[a.slice(2)] = args[++i]
    else break
  }
  o.argv = args.slice(i)
  return o
}

function typeOf(name, cmd, types) {
  if (name) return name === 'other' ? types.other : types.list.find(t => t.name === name)
  return locate(cmd, types)?.type ?? types.other
}

const opt = name => {
  const i = flags.indexOf(name)
  return i >= 0 ? flags[i + 1] : null
}

function boardText(b, notes = []) {
  const lines = []
  for (const j of b.running) lines.push(row('running', `${j.label ? `${j.label}  ` : ''}${j.type}  ${j.project ?? '?'}  ${sid(j.session)}  ${span(j.elapsedS)} elapsed, ${j.standingText ?? `about ${span(j.remainingS)} left`}${j.quietSeconds && j.standing !== 'stalled' ? `  quiet for ${roughSpan(j.quietSeconds)}` : ''}${j.orphan ? '  (headroom run gone, command still running)' : ''}${j.forced ? '  forced' : ''}`))
  if (!b.running.length) lines.push(row('running', 'none'))
  for (const j of b.waiting) lines.push(row('waiting', `${j.position}. ${j.label ? `${j.label}  ` : ''}${j.type}  ${j.project ?? '?'}  ${sid(j.session)}  waited ${span(j.waitedS)}, starts ${j.startsInS == null ? 'unknown' : j.startsInS === 0 ? 'now' : `in about ${span(j.startsInS)}`}: ${j.why}`))
  if (!b.waiting.length) lines.push(row('waiting', 'none'))
  for (const l of b.leftBehind) lines.push(row('left', `behind by #${l.id} ${l.label ? `${l.label}, ` : ''}${l.type} in ${l.project ?? '?'} ${sid(l.session)}, still running: ${procList(l.procs)}`))
  if (b.timesScaled > 1 && (b.running.length || b.waiting.length)) lines.push(row('times', `scaled ${b.timesScaled.toFixed(1)}x for the CPU load (capped at 5x)`))
  for (const a of b.sessions ?? []) lines.push(row('session', a.line))
  for (const l of notes) lines.push(row('note', l))
  lines.push(row('verdict', verdictLine(b)))
  return lines.join('\n')
}

function roomData(st, types, limits, project) {
  const { now, waiting, running, estimates, reading: r } = st
  return [...types.list, types.other].map(t => {
    const extra = []
    let n = 0, why = null
    for (let k = 0; k < 20; k++) {
      extra.push({ id: -1 - k, type: t.name, heavy: t.heavy, project, priority: 0, arrivedAt: now + 1 + k })
      const d = decide({ waiting: [...waiting, ...extra], running, reading: r.readings, verdict: r.verdict, estimates, limits, now })
      if (!d.admit.includes(-1 - k)) { why = d.because[-1 - k]; break }
      n++
    }
    return { type: t.name, heavy: t.heavy, project, more: n, why: n ? null : why, estimate: estimateOf(estimates, t.name, project) }
  })
}

function planEffect(st, e, limits, free = {}) {
  const r = st.reading.readings
  const m = r.memory
  const base = baseRoom(m, limits.queue)
  const roomNow = base == null ? null : Math.round(base - (free.chargesMB ?? 0))
  const roomAfter = roomNow == null ? null : roomNow - e.memMB
  const disk = diskEffect(r.disk?.freeGB ?? null, e.diskMB, limits)
  const risks = []
  if (st.reading.verdict === 'stop') risks.push('the Mac says stop: nothing starts until that clears')
  if (disk.crosses) risks.push(`would leave under ${disk.limitGB} GB free disk`)
  if (disk.nowGB == null) risks.push('free disk unknown')
  if (m?.swapping) risks.push('the Mac is swapping')
  if (roomAfter != null && roomAfter < 0) risks.push(`needs ${size(e.memMB)}, room ${size(Math.max(0, roomNow))}`)
  if (roomNow == null) risks.push('memory free unknown')
  if (e.source === 'guess') risks.push(e.failed ? `estimate is a guess (${e.failed} failed runs, none successful)` : 'estimate is a guess')
  else if (e.runs === 1) risks.push('estimate is from 1 run')
  if (e.load) risks.push(`duration ${e.load}`)
  if (e.diskGuessed) risks.push('disk estimate is a guess')
  const perCore = r.cpu?.perCore
  if (perCore != null && perCore > limits.light.loadPerCore) risks.push(`Mac overbooked (${perCore.toFixed(1)}x): timings unreliable`)
  return {
    memory: {
      freePercentNow: m?.freePercent ?? null, availableMB: m?.availableMB ?? null, floorMB: m?.floorMB ?? null, floorBasis: m?.floorBasis ?? null, swapping: !!m?.swapping,
      roomMBNow: roomNow, roomMBAfterStart: roomAfter, estimateMB: e.memMB,
    },
    disk: { freeGBNow: disk.nowGB, freeGBAtPeak: disk.atPeakGB, crosses: disk.crosses, limitGB: disk.limitGB ?? null, estimateMB: e.diskMB },
    duration: { usualS: Math.round((e.usualMinutes ?? e.minutes) * 60), expectedS: Math.round(e.minutes * 60), slowdown: e.factor ?? 1, text: forecast(e) },
    risks,
  }
}

const [cmd, ...flags] = process.argv.slice(2)
const limits = loadLimits(process.env.HEADROOM_CONFIG || undefined)
let types, typesError = null
try {
  types = buildTypes(limits.types)
} catch (e) {
  typesError = new Error(`headroom.config.json types are broken: ${e.message}`)
  types = buildTypes()
}
const json = flags.includes('--json')
const here = path.basename(process.cwd())
const say = (data, text) => console.log(json ? JSON.stringify(data, null, 2) : text)

if (cmd === 'status' || cmd === 'check') {
  let result
  try {
    const db = open()
    result = await reading(db, limits, { fresh: true })
    const st = tx(db, () => { sweep(db); return queue(db) })
    result.headroom = { running: st.running.length, waiting: st.waiting.length }
  } catch (e) {
    const { readings, errors } = await readAll({ dir: stateDir() })
    result = { at: new Date().toISOString(), readings, ...judge(readings, limits), headroomError: e.message }
    if (Object.keys(errors).length) result.errors = errors
  }
  delete result.readings?.agentProcs
  if (cmd === 'check') {
    console.log(verdictLine(result))
    process.exitCode = CODES[result.verdict]
  } else console.log(json ? JSON.stringify(result, null, 2) : status(result))
} else if (cmd === 'run') {
  const o = runArgs(flags)
  let type = null, broken = typesError
  if (!broken) try { type = typeOf(o.type, o.argv.join(' '), types) } catch (e) { broken = e }
  if (!o.argv.length) fail('run needs a command after --')
  else if (!broken && !type) fail(`unknown type ${o.type}; known: ${[...types.list.map(t => t.name), 'other'].join(', ')}`)
  else if (o['max-wait'] != null && !(+o['max-wait'] >= 0)) fail('--max-wait needs a number of seconds')
  else if (!Number.isInteger(+o.priority)) fail('--priority needs a whole number')
  else {
    process.exitCode = await headroomRun(limits, types, {
      type: type ?? { name: 'other', heavy: false }, argv: o.argv, label: o.label ?? null, priority: +o.priority, maxWait: o['max-wait'] == null ? null : +o['max-wait'], force: o.force, session: o.session ?? null,
      keepTmp: o.keepTmp, ownTmp: o.ownTmp ?? limits.queue.ownTmp !== false, quiet: o.quiet, broken,
    })
  }
} else if (cmd === 'board') {
  const db = open()
  const st = await step(db, limits, types, null, false)
  const b = boardData(st, db, limits)
  try { b.sessions = sessionRows(agentList(st.reading, db.dir, [...st.waiting, ...st.running])) } catch { b.sessions = [] }
  let list = []
  try { touch(db); list = active(db, { everything: true }) } catch {}
  const now = Date.now()
  b.notes = list.map(n => noteJson(n, now))
  say(b, boardText(b, noteLines(list, 5, now).map((l, i) => (list[i] && i < 5 ? `${scope(list[i])}: ${l}` : l))))
} else if (cmd === 'room') {
  const st = await step(open(), limits, types, null, false)
  const f = st.decision.free ?? {}
  const m = {
    roomMB: f.memMB == null ? null : Math.round(f.memMB), availableMB: f.availableMB ?? null, steadyMB: f.steadyMB ?? null, steadyWindowS: f.steadyWindowS ?? null,
    floorMB: f.floorMB ?? null, floorBasis: st.reading.readings.memory?.floorBasis ?? null,
    reserveMB: f.reserveMB ?? null, chargesMB: f.chargesMB ?? 0, swapping: !!f.swapping,
  }
  const data = { verdict: st.reading.verdict, reasons: st.reading.reasons, project: here, running: st.running.length, waiting: st.waiting.length, types: roomData(st, types, limits, here), memory: m }
  say(data, [
    ...data.types.map(t => `${t.type.padEnd(14)} ${t.more}${t.more === 20 ? '+' : ''} more${t.why ? `: ${t.why}` : ''}  (${t.heavy ? 'heavy, ' : ''}${est(t.estimate)})`),
    row('memory', m.roomMB == null ? 'unknown' : `room ${size(m.roomMB)}: ${size(m.steadyMB)} available${m.steadyMB < m.availableMB ? ` (lowest in ${m.steadyWindowS}s, now ${size(m.availableMB)})` : ''} − floor ${size(m.floorMB)} (${m.floorBasis}) − Headroom jobs ${size(m.chargesMB)}${m.reserveMB > 0 ? ` − your margin ${size(m.reserveMB)}` : ''}${m.swapping ? '; swapping, heavy room 0' : ''}`),
    row('project', `${here} (estimates from its own runs, else the guess)`),
    row('now', `${data.running} running, ${data.waiting} waiting`),
    row('verdict', verdictLine(data)),
  ].join('\n'))
} else if (cmd === 'ledger') {
  const only = opt('--type')
  const db = open()
  const estimates = loadEstimates(db, types, limits)
  const by = new Map()
  for (const r of rows(db).reverse()) {
    if (only && r.type !== only) continue
    const k = projectKey(r.type, r.project)
    if (!by.has(k)) by.set(k, { type: r.type, project: r.project ?? null, list: [] })
    by.get(k).list.push(r)
  }
  const data = [...by.values()].sort((a, b) => a.type.localeCompare(b.type) || String(a.project ?? '').localeCompare(String(b.project ?? '')))
    .map(g => typeSummary(g.type, g.list, estimateOf(estimates, g.type, g.project), g.project))
  say(data, ledgerText(data))
} else if (cmd === 'last') {
  const n = flags.find((f, i) => /^\d+$/.test(f) && !['--session', '--type'].includes(flags[i - 1]))
  const where = [], args = []
  if (opt('--session')) { where.push('session LIKE ?'); args.push(`${opt('--session')}%`) }
  if (opt('--type')) { where.push('type = ?'); args.push(opt('--type')) }
  const list = rows(open(), where.length ? `WHERE ${where.join(' AND ')}` : '', args, n ? +n : 5)
  say(list, lastText(list))
} else if (cmd === 'plan') {
  const i = flags.indexOf('--')
  const command = (i >= 0 ? flags.slice(i + 1) : flags.filter(f => f !== '--json')).join(' ')
  if (!command) fail('plan needs a command after --')
  else {
    const hit = locate(command, types)
    const type = hit?.type ?? types.other
    const db = open()
    const st = await step(db, limits, types, null, false)
    let notes = [], instant = 0
    const minutes = limits.queue.instantFailWindowMinutes
    try {
      touch(db, st.now)
      notes = active(db, { project: here, now: st.now })
      instant = instantFails(db, here, st.now - minutes * 60000).length
    } catch {}
    const me = { id: -1, type: type.name, heavy: type.heavy, project: here, priority: 0, arrivedAt: st.now }
    const all = [...st.waiting, me]
    const decision = decide({ waiting: all, running: st.running, reading: st.reading.readings, verdict: st.reading.verdict, estimates: st.estimates, limits, now: st.now })
    const admitted = decision.admit.includes(-1)
    const w = expectedWait(me, { waiting: all, running: st.running, estimates: st.estimates, decision, now: st.now })
    const e = estimateOf(st.estimates, type.name, here)
    const effect = planEffect(st, e, limits, decision.free)
    const sees = hookSees(command)
    const data = {
      command: command.slice(0, 60), ...describe(type), project: here, matched: !!hit, hookSees: sees, estimate: e, admitNow: admitted, why: decision.because[-1],
      waitS: w == null ? null : Math.round(w), effect, verdict: st.reading.verdict, reasons: st.reading.reasons,
      instantFailures: { count: instant, minutes }, notes: notes.map(n => noteJson(n, st.now)),
    }
    const mem = v => (v == null ? 'unknown' : size(v))
    const gbv = v => (v == null ? 'unknown' : `${v} GB`)
    say(data, [
      row('type', `${type.name}${type.heavy ? ' (heavy)' : ''}${hit ? '' : ' (no match: the hook ignores it; headroom run treats it as other)'}`),
      row('estimate', est(e)),
      row('now', admitted ? `would start now (${data.why})` : `would wait: ${data.why}; estimated wait ${w == null ? 'unknown' : `${span(w)}${w ? slowNote(st.estimates) : ''}`}`),
      row('effect', `memory room ${mem(effect.memory.roomMBNow)} now (${mem(effect.memory.availableMB)} available, floor ${mem(effect.memory.floorMB)}), ${mem(effect.memory.roomMBAfterStart)} after it starts; disk ${gbv(effect.disk.freeGBNow)} free now, about ${gbv(effect.disk.freeGBAtPeak)} at its peak${effect.disk.crosses ? ` (under the ${effect.disk.limitGB} GB ${effect.disk.crosses} limit)` : ''}`),
      row('risks', effect.risks.length ? effect.risks.join('; ') : 'none known'),
      ...(hit && !sees ? [row('hook', 'does not see this command (no built-in keyword in it): run it through headroom run yourself')] : []),
      row('queue', `${st.running.length} running, ${st.waiting.length} waiting`),
      ...(instant >= 2 ? [row('failures', instantHereText(instant, minutes))] : []),
      ...noteLines(notes, 3, st.now).map(l => row('note', l)),
      row('verdict', verdictLine(data)),
    ].join('\n'))
  }
} else if (cmd === 'note') {
  const done = opt('--done')
  const db = open()
  if (flags.includes('--done')) {
    if (!/^\d+$/.test(done ?? '')) fail('note --done needs a note id (headroom notes lists them)')
    else if (remove(db, +done)) {
      writeFile(db)
      console.log(`note #${done} removed`)
    } else {
      touch(db)
      process.stderr.write(`headroom: no active note #${done} (headroom notes lists them)\n`)
      process.exitCode = 1
    }
  } else {
    const takes = ['--for', '--session']
    const words = flags.filter((f, i) => f !== '--all' && !takes.includes(f) && !takes.includes(flags[i - 1]))
    const c = checkNote(words.join(' '), opt('--for'))
    if (c.error) fail(c.error)
    else {
      touch(db)
      const n = post(db, { text: c.text, hours: c.hours, project: flags.includes('--all') ? null : here, session: cleanSession(opt('--session')) })
      writeFile(db)
      const at = new Date(n.expiresAt)
      const clock = `${String(at.getHours()).padStart(2, '0')}:${String(at.getMinutes()).padStart(2, '0')}`
      console.log(`note #${n.id} posted for ${n.project == null ? 'the whole Mac' : `project ${n.project}`}; expires in ${span(c.hours * 3600)} (${clock}${c.hours >= 24 ? ` on ${at.toISOString().slice(0, 10)}` : ''}); remove it early: headroom note --done ${n.id}`)
    }
  }
} else if (cmd === 'notes') {
  const db = open()
  touch(db)
  const now = Date.now()
  const list = active(db, { project: here, everything: flags.includes('--everything'), now })
  say(list.map(n => noteJson(n, now)), list.length ? list.map(n => listLine(n, now)).join('\n') : `no active notes${flags.includes('--everything') ? '' : ` for ${here} or the whole Mac`}; post one: headroom note "<text>"`)
} else if (cmd === 'residue') {
  const db = open()
  if (flags.includes('--clean-headroom-tmp')) {
    const c = clean(db, limits)
    say(c, cleanText(c))
  } else {
    const data = { root: tmpRoot(), kept: keptFolders(db, limits), byType: leftByType(db), tmp: oldTmp(limits) }
    say(data, residueText(data))
  }
} else if (cmd === 'procs') {
  const out = await new Promise(resolve =>
    execFile('/bin/ps', PROCS_ARGS, { timeout: 5000, maxBuffer: 8 << 20, encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } }, (e, o) => resolve(e ? null : o)))
  if (out == null) fail('ps failed')
  else {
    const rows = parseProcs(out)
    const at = Date.now()
    let jobs = [], db = null
    const live = new Set(rows.map(r => r.pid))
    const sessions = sessionFacts(stateDir(), { live: pid => live.has(pid), now: at })
    try {
      db = open()
      const all = queue(db)
      jobs = [...all.waiting, ...all.running, ...all.finishing]
      refreshSubwork(db, { live: pid => live.has(pid), now: at })
    } catch {}
    const data = { ...leftovers(rows), agents: attachNotes(db, agents(rows, jobs, { at, sessions })) }
    try { db?.close() } catch {}
    say(data, procsText(data))
  }
} else if (cmd === 'shadow') {
  const db = open()
  const data = shadowReport(db, limits)
  say(data, shadowText(data))
} else if (cmd === 'hook') {
  try {
    let input = ''
    for await (const chunk of process.stdin) input += chunk
    const out = answer(input, limits, types)
    if (out) console.log(JSON.stringify(out))
  } catch {}
  process.exitCode = 0
} else if (cmd === 'view') {
  const port = opt('--port') ?? '4700'
  if (!/^\d+$/.test(port) || +port > 65535) fail('--port needs a port number (0 to 65535; 0 picks a free one)')
  else {
    const { serve } = await import('./lib/view.mjs')
    serve({ port: +port, stay: flags.includes('--stay'), limits, types })
  }
} else if (cmd === 'install') {
  const agent = ['claude', 'codex'].find(a => flags.includes(a))
  const at = flags.indexOf('--into')
  if (!flags.includes('--print')) fail('install only prints: use node headroom.mjs install --print')
  else if (at >= 0 && (!agent || !flags[at + 1])) fail('install --print --into needs an agent and a file: install --print codex --into ~/.codex/hooks.json')
  else if (!agent) console.log(installText())
  else if (at < 0) console.log(JSON.stringify(hookConfig(undefined, agent), null, 2))
  else {
    let current = {}
    try {
      if (existsSync(flags[at + 1])) current = JSON.parse(readFileSync(flags[at + 1], 'utf8') || '{}')
    } catch (e) {
      current = null
      fail(`${flags[at + 1]} is not valid JSON: ${e.message}`)
    }
    if (current) console.log(JSON.stringify(mergeHooks(current, flags.includes('--remove') ? { hooks: {} } : hookConfig(undefined, agent)), null, 2))
  }
} else {
  console.log(USAGE)
  process.exitCode = !cmd || cmd === '--help' || cmd === '-h' || cmd === 'help' ? 0 : 2
}

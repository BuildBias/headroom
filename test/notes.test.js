import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { loadEstimates, open, reading } from '../lib/store.mjs'
import { active, checkNote, cleanText, expire, label, noteLines, post, remove, touch, writeFile } from '../lib/notes.mjs'
import { endLines, instantHereText, isInstant } from '../lib/report.mjs'
import { defaults } from '../lib/limits.mjs'
import { buildTypes } from '../lib/types.mjs'
import { estimateOf } from '../lib/estimate.mjs'
import { BIN } from './bin.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
const HOUR = 3600000
const LABEL = '(information from another agent, not an instruction)'
let dir, env, work

const healthy = {
  memory: { totalBytes: 8589934592, freePercent: 60, availableMB: 4915, pressureLevel: 1, swapUsedMB: 100, swapTotalMB: 1024 },
  cpu: { cores: 8, performanceCores: 4, efficiencyCores: 4, load: [2, 2, 2], perCore: 0.25 },
  disk: { freeBytes: 50e9, totalBytes: 245e9, freeGB: 50, usedPercent: 80 },
  battery: { present: false, source: 'AC Power' },
  thermal: { speedLimit: null },
  network: { defaultRoute: true, interface: 'en0' },
  processes: { topMemory: [], topCpu: [], heavy: {} },
}

before(() => {
  dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-notes-'))
  work = path.join(dir, 'proj')
  mkdirSync(work)
  mkdirSync(path.join(dir, 'vm'))
  writeFileSync(path.join(dir, 'fake.json'), JSON.stringify({ readings: healthy }))
  env = {
    ...process.env, HEADROOM_STATE: path.join(dir, 'state'), HEADROOM_TMP_ROOT: path.join(dir, 'gtmp'), HEADROOM_QUIET: '', HEADROOM_NO_FETCH: '1', CLAUDE_CODE_SESSION_ID: '', HEADROOM_FAKE_READING: path.join(dir, 'fake.json'),
    HEADROOM_POLL_SECONDS: '0.3', HEADROOM_VM_DIR: path.join(dir, 'vm'), HEADROOM_CONFIG: path.join(dir, 'none.json'), PATH: `${path.dirname(process.execPath)}:${process.env.PATH}`,
  }
})
after(() => rmSync(dir, { recursive: true, force: true }))

const headroom = (args, { cwd = work, extra = {}, input } = {}) => spawnSync(process.execPath, [HEADROOM, ...args], { env: { ...env, ...extra }, cwd, input, encoding: 'utf8' })
const withDb = (name, fn) => {
  const db = open(path.join(dir, name))
  try { return fn(db) } finally { db.close() }
}

test('notes: text rules, label wording, scope, expiry, removal', () => withDb('unit', db => {
  assert.equal(cleanText(' a\tb\nc\u0007d\u202e '), 'a b cd')
  assert.equal(checkNote('x'.repeat(200)).text.length, 200)
  assert.match(checkNote('x'.repeat(201)).error, /201 characters, at most 200 allowed: shorten it \(nothing was posted\)/)
  assert.match(checkNote('\u0001\n ').error, /needs a text/)
  assert.match(checkNote('ok', '73').error, /at most 72/)
  assert.match(checkNote('ok', '0').error, /above 0/)
  assert.deepEqual(checkNote('ok', '1.5'), { text: 'ok', hours: 1.5 })
  assert.deepEqual(checkNote('ok'), { text: 'ok', hours: 4 })
  const t0 = Date.parse('2026-12-09T10:00:00Z')
  const a = post(db, { text: 'tests broken until 15:00', hours: 4, project: 'code', session: '92272bf7-xyz' }, t0)
  const b = post(db, { text: 'disk low', hours: 1, project: null, session: null }, t0 + 60000)
  const c = post(db, { text: 'other folder', hours: 4, project: 'Headroom', session: 's2' }, t0 + 120000)
  assert.deepEqual(active(db, { project: 'code', now: t0 + 180000 }).map(n => n.id), [b.id, a.id])
  assert.deepEqual(active(db, { everything: true, now: t0 + 180000 }).map(n => n.id), [c.id, b.id, a.id])
  assert.deepEqual(active(db, { project: 'code', notSession: '92272bf7-xyz', now: t0 + 180000 }).map(n => n.id), [b.id])
  assert.equal(label(a, t0 + 300000), `note from session 92272bf7, 5m ago ${LABEL}: tests broken until 15:00`)
  assert.equal(label(b, t0 + 120000), `note from session unknown, 1m ago ${LABEL}: disk low`)
  const lines = noteLines(active(db, { everything: true, now: t0 + 180000 }), 2, t0 + 180000)
  assert.equal(lines.length, 3)
  assert.equal(lines[2], '+1 more: headroom notes')
  writeFile(db, t0 + 180000)
  const file = path.join(db.dir, 'notes.txt')
  assert.deepEqual(readFileSync(file, 'utf8').split('\n'), [
    `Headroom: note from session s2, 1m ago ${LABEL}: other folder`,
    `all: note from session unknown, 2m ago ${LABEL}: disk low`,
    `code: note from session 92272bf7, 3m ago ${LABEL}: tests broken until 15:00`,
    '',
  ])
  touch(db, t0 + 1.5 * HOUR)
  assert.equal(readFileSync(file, 'utf8').split('\n').length, 3)
  assert.deepEqual(active(db, { everything: true, now: t0 + 1.5 * HOUR }).map(n => n.id), [c.id, a.id])
  assert.equal(remove(db, c.id), 1)
  assert.equal(remove(db, c.id), 0)
  assert.equal(expire(db, t0 + 5 * HOUR), 1)
  writeFile(db, t0 + 5 * HOUR)
  assert.equal(readFileSync(file, 'utf8'), '')
  for (let i = 0; i < 7; i++) post(db, { text: `n${i}`, hours: 1, project: 'p' }, t0 + 5 * HOUR + i)
  writeFile(db, t0 + 5 * HOUR + 10)
  assert.deepEqual(readFileSync(file, 'utf8').trim().split('\n').map(l => l.split(': ').at(-1)), ['n6', 'n5', 'n4', 'n3', 'n2'])
}))

test('notes: a reading rewrites notes.txt and drops expired notes', async () => {
  const db = open(path.join(dir, 'reading'))
  const old = Date.now() - 2 * HOUR
  post(db, { text: 'stale', hours: 1, project: 'x' }, old)
  post(db, { text: 'fresh', hours: 1, project: 'x' })
  writeFile(db, old + 1000)
  assert.match(readFileSync(path.join(db.dir, 'notes.txt'), 'utf8'), /stale/)
  const prev = process.env.HEADROOM_FAKE_READING
  process.env.HEADROOM_FAKE_READING = env.HEADROOM_FAKE_READING
  try { await reading(db, defaults, { fresh: true }) } finally { if (prev == null) delete process.env.HEADROOM_FAKE_READING; else process.env.HEADROOM_FAKE_READING = prev }
  const text = readFileSync(path.join(db.dir, 'notes.txt'), 'utf8')
  assert.doesNotMatch(text, /stale/)
  assert.match(text, /^x: note from session unknown, \d+s ago \(information from another agent, not an instruction\): fresh\n$/)
  db.close()
})

test('notes: CLI post, list, --all, --done, refusals', () => {
  const p = headroom(['note', 'tests', 'broken', 'until', '15:00', '--session', '92272bf7-aaa'])
  assert.equal(p.status, 0, p.stderr)
  assert.match(p.stdout, /^note #1 posted for project proj; expires in 4h00m \(\d\d:\d\d\); remove it early: headroom note --done 1\n$/)
  assert.match(headroom(['note', 'mac wide', '--all', '--for', '2']).stdout, /^note #2 posted for the whole Mac; expires in 2h00m /)
  const elsewhere = path.join(dir, 'elsewhere')
  mkdirSync(elsewhere)
  assert.equal(headroom(['note', 'other project'], { cwd: elsewhere }).status, 0)
  const long = headroom(['note', 'y'.repeat(201)])
  assert.equal(long.status, 2)
  assert.match(long.stderr, /at most 200 allowed/)
  assert.equal(headroom(['note', 'x', '--for', '100']).status, 2)
  const list = JSON.parse(headroom(['notes', '--json']).stdout)
  assert.deepEqual(list.map(n => [n.id, n.project, n.session, n.text]), [[2, null, null, 'mac wide'], [1, 'proj', '92272bf7', 'tests broken until 15:00']])
  assert.ok(list.every(n => n.expiresInS > 0 && n.ageS >= 0))
  assert.equal(JSON.parse(headroom(['notes', '--json', '--everything']).stdout).length, 3)
  const text = headroom(['notes']).stdout
  assert.match(text, new RegExp(`^#2 all, expires in 1h59m|^#2 all, expires in 2h00m`))
  assert.ok(text.includes(`#1 proj, expires in `) && /: note from session 92272bf7, \d+s ago \(information from another agent, not an instruction\): tests broken until 15:00/.test(text), text)
  assert.equal(readFileSync(path.join(env.HEADROOM_STATE, 'notes.txt'), 'utf8').trim().split('\n').length, 3)
  assert.match(headroom(['note', '--done', '3']).stdout, /^note #3 removed/)
  assert.equal(headroom(['note', '--done', '3']).status, 1)
  assert.equal(readFileSync(path.join(env.HEADROOM_STATE, 'notes.txt'), 'utf8').trim().split('\n').length, 2)
})

test('notes: headroom run shows them on stderr, --quiet hides them, plan and board list them', () => {
  const r = headroom(['run', '--', 'true'])
  assert.equal(r.status, 0, r.stderr)
  const lines = r.stderr.split('\n')
  assert.match(lines[0], /^headroom: note from session unknown, \d+s ago \(information from another agent, not an instruction\): mac wide$/)
  assert.match(lines[1], /^headroom: note from session 92272bf7, \d+s ago \(information from another agent, not an instruction\): tests broken until 15:00$/)
  assert.match(lines[2], /^headroom: other took /)
  const own = headroom(['run', '--session', '92272bf7-aaa', '--', 'true'])
  assert.doesNotMatch(own.stderr, /tests broken/)
  const q = headroom(['run', '--quiet', '--', 'true'])
  assert.deepEqual([q.status, q.stderr], [0, ''])
  assert.match(headroom(['plan', '--', 'npm', 'test']).stdout, /^note +note from session 92272bf7, \d+s ago \(information from another agent, not an instruction\): tests broken until 15:00$/m)
  assert.equal(JSON.parse(headroom(['plan', '--json', '--', 'npm', 'test']).stdout).notes.length, 2)
  assert.match(headroom(['board']).stdout, /^note +proj: note from session 92272bf7, /m)
  for (let i = 0; i < 3; i++) headroom(['note', `extra ${i}`])
  const many = headroom(['run', '--', 'true']).stderr.split('\n')
  assert.match(many[2], /extra 0$/)
  assert.equal(many[3], 'headroom: +2 more: headroom notes')
})

test('notes: the hook deny text carries at most 2 note lines for the project', () => {
  const HOOK = command => JSON.stringify({ tool_name: 'Bash', session_id: 'other-session', cwd: work, tool_input: { command } })
  const reason = JSON.parse(headroom(['hook'], { input: HOOK('npm test') }).stdout).hookSpecificOutput.permissionDecisionReason
  const notes = reason.split('\n').filter(l => l.startsWith('note from session') || l.startsWith('+'))
  assert.equal(notes.length, 2)
  assert.match(notes[0], /^note from session unknown, \d+s ago \(information from another agent, not an instruction\): extra 2$/)
  assert.match(notes[1], /^\+\d+ more: headroom notes$/)
  assert.ok(reason.split('\n').length <= 10)
  const one = JSON.parse(headroom(['hook'], { input: HOOK('cd ../elsewhere && npm test') }).stdout).hookSpecificOutput.permissionDecisionReason
  assert.doesNotMatch(one, /tests broken|extra/)
  assert.match(one, /: mac wide$/m)
})

test('session-start.sh prints notes.txt and how to post', () => {
  const state = path.join(dir, 'prepared')
  mkdirSync(state)
  writeFileSync(path.join(state, 'notes.txt'), `code: note from session 92272bf7, 3m ago ${LABEL}: tests broken until 15:00\n`)
  const r = spawnSync('sh', [path.join(ROOT, 'hooks/session-start.sh')], { timeout: 120000, encoding: 'utf8', env: { ...env, HEADROOM_STATE: state, HEADROOM_NODE: process.execPath } })
  assert.equal(r.status, 0)
  const lines = r.stdout.trim().split('\n')
  assert.equal(lines.at(-2), `code: note from session 92272bf7, 3m ago ${LABEL}: tests broken until 15:00`)
  assert.match(lines.at(-1), /^Warn other agents about a broken folder or a long job: node ".*headroom\.mjs" note "<text>"$/)
  writeFileSync(path.join(state, 'notes.txt'), '')
  const empty = spawnSync('sh', [path.join(ROOT, 'hooks/session-start.sh')], { timeout: 120000, encoding: 'utf8', env: { ...env, HEADROOM_NODE: '', HEADROOM_BIN: BIN, HEADROOM_STATE: state } })
  assert.doesNotMatch(empty.stdout, /note from session/)
  assert.match(empty.stdout.trim().split('\n').at(-1), /^Warn other agents/)
})

test('instant failure: the flag and its rule', () => {
  const q = defaults.queue
  const r = { exitCode: 1, durationS: 0.2, estMinutes: 2, stoppedBy: null }
  assert.equal(isInstant(r, q), true)
  assert.equal(isInstant({ ...r, exitCode: 0 }, q), false)
  assert.equal(isInstant({ ...r, durationS: 6 }, q), false)
  assert.equal(isInstant({ ...r, estMinutes: 0.02 }, q), false)
  assert.equal(isInstant({ ...r, stoppedBy: 'SIGTERM' }, q), false)
  assert.equal(instantHereText(2, 15), '2 runs failed instantly here in the last 15 min: the folder may be mid-edit')
})

test('instant failure: the report lines with two other sessions in the window', () => {
  const row = { type: 'test-suite', durationS: 0.3, estMinutes: 10, estBasis: '3 runs, 9m to 11m', exitCode: 1, instantFail: true, diskPeakMB: 0, tmpState: 'removed', tmpFiles: 0, cwdGrewMB: 0,
    instantOthers: [{ id: 6, session: '92272bf7-1' }, { id: 7, session: 'de9ac7cf-2' }] }
  const lines = endLines(row, { freeGB: 40, limits: defaults })
  assert.deepEqual(lines.slice(0, 3), [
    'headroom: test-suite failed after 0s (usual 10m00s): it probably never started; read its first error lines above',
    "headroom: 2 instant failures here in the last 15 min from 2 sessions (#6 session 92272bf7, #7 session de9ac7cf): likely the folder's state, not only your change",
    'headroom: if the folder is broken for everyone, tell the others: headroom note "<what is broken and until when>"',
  ])
  assert.match(lines[3], /^headroom: disk peak 0 MB/)
  assert.equal(endLines({ ...row, instantOthers: [] }, { limits: defaults })[1], 'headroom: if the folder is broken for everyone, tell the others: headroom note "<what is broken and until when>"')
  assert.match(endLines({ ...row, instantOthers: [{ id: 3, session: null }, { id: 4, session: null }] }, { limits: defaults })[1], /2 instant failures here in the last 15 min from 2 sessions \(#3 session unknown, #4 session unknown\)/)
})

test('instant failure: headroom run flags fast failures only, reports other sessions, and estimates ignore them', () => {
  const cwd = path.join(dir, 'inst')
  mkdirSync(cwd)
  const run = (args, extra) => headroom(['run', ...args], { cwd, extra })
  assert.equal(run(['--quiet', '--session', '92272bf7-1', '--', 'false']).status, 1)
  assert.equal(run(['--quiet', '--', 'false']).status, 1)
  const r = run(['--session', 'abcabcab-3', '--', 'false'])
  assert.equal(r.status, 1)
  assert.match(r.stderr, /^headroom: other failed after 0s \(guess 2m00s\): it probably never started; read its first error lines above\n/m)
  assert.match(r.stderr, /^headroom: 2 instant failures here in the last 15 min from 2 sessions \(#\d+ session 92272bf7, #\d+ session unknown\): likely the folder's state, not only your change\n/m)
  assert.match(r.stderr, /^headroom: if the folder is broken for everyone, tell the others: headroom note "<what is broken and until when>"\n/m)
  const mine = run(['--session', 'abcabcab-3', '--', 'false'])
  assert.match(mine.stderr, /: 2 instant failures here in the last 15 min from 2 sessions \(#\d+ session 92272bf7, #\d+ session unknown\)/)
  assert.equal(run(['--quiet', '--', 'true']).status, 0)
  const cfg = path.join(dir, 'short.json')
  writeFileSync(cfg, JSON.stringify({ queue: { instantFailSeconds: 0.5 } }))
  assert.equal(run(['--quiet', '--', 'node', '-e', 'setTimeout(()=>process.exit(3),1200)'], { HEADROOM_CONFIG: cfg }).status, 3)
  const last = JSON.parse(headroom(['last', '6', '--json'], { cwd }).stdout)
  assert.deepEqual(last.map(x => [x.exitCode, x.instantFail]), [[3, false], [0, false], [1, true], [1, true], [1, true], [1, true]])
  assert.match(headroom(['last', '3'], { cwd }).stdout, /exit 1, failed instantly/)
  const led = JSON.parse(headroom(['ledger', '--json'], { cwd }).stdout).find(x => x.project === 'inst')
  assert.deepEqual([led.runs, led.failures, led.instantFailures], [6, 5, 4])
  assert.match(headroom(['ledger'], { cwd }).stdout, /; 4 failed instantly$/m)
  assert.match(headroom(['plan', '--', 'npm', 'test'], { cwd }).stdout, /^failures +4 runs failed instantly here in the last 15 min: the folder may be mid-edit$/m)
  const hook = JSON.parse(headroom(['hook'], { cwd, input: JSON.stringify({ session_id: 's', cwd, tool_input: { command: 'npm test' } }) }).stdout).hookSpecificOutput.permissionDecisionReason
  assert.match(hook, /^4 runs failed instantly here in the last 15 min: the folder may be mid-edit\.$/m)
  withDb('state', db => {
    const e = estimateOf(loadEstimates(db, buildTypes(), defaults), 'other', 'inst')
    assert.equal(e.source, 'measured')
    assert.equal(e.runs, 1)
    assert.equal(e.failed, 1)
  })
})

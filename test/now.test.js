import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, utimesSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { decode, nameOf, parseNames, pruneNames, readNames } from '../lib/now.mjs'
import { agents, pairUp, parseProcs, procsText, leftovers } from '../lib/procs.mjs'
import { BIN } from './bin.mjs'
import { NAMED_AT, NAMED_JOBS, NAMED_LINES, NAMED_PS } from './cases.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const PRETOOL = path.join(ROOT, 'hooks/pretool.sh')
const SID = '0b6f1c2e-1234-4cde-9abc-1234567890ab'
let dir

before(() => { dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-now-')) })
after(() => rmSync(dir, { recursive: true, force: true }))

const fresh = name => {
  const state = path.join(dir, name)
  mkdirSync(state, { recursive: true })
  return state
}
const INPUT = (command, description, sid = SID) => JSON.stringify({
  session_id: sid, transcript_path: '/x/t.jsonl', cwd: '/tmp', permission_mode: 'default', hook_event_name: 'PreToolUse', tool_name: 'Bash',
  tool_input: description === undefined ? { command } : { command, description }, tool_use_id: 'toolu_1',
})
const hook = (input, state, extra = {}) => spawnSync('/bin/sh', [PRETOOL], { timeout: 120000, input, encoding: 'utf8', env: { ...process.env, HEADROOM_STATE: state, HEADROOM_NODE: '', HEADROOM_BIN: BIN, ...extra } })
const lines = (state, sid = SID) => readFileSync(path.join(state, 'now', sid), 'utf8').split('\n').filter(Boolean)

test('pretool.sh records time, agent pid and description of a plain command, and nothing of the command', () => {
  const state = fresh('plain')
  const t0 = Math.floor(Date.now() / 1000)
  const r = hook(INPUT('ls -la SECRET_PATH_X', 'List files'), state)
  const t1 = Math.floor(Date.now() / 1000)
  assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
  const [line, ...rest] = lines(state)
  assert.deepEqual(rest, [])
  const m = line.match(/^(\d+) (\d+) List files\t: =toolu_1 - 0 [0-9.]+$/)
  assert.ok(m, line)
  assert.ok(+m[1] >= t0 && +m[1] <= t1, line)
  assert.equal(+m[2], process.pid)
  assert.deepEqual(parseNames(line + '\n'), [{ t: +m[1], ppid: process.pid, name: 'List files', i: 0, u: 'toolu_1', agentId: null, bg: false }])
  assert.doesNotMatch(readFileSync(path.join(state, 'now', SID), 'utf8'), /SECRET|ls -la/)
  assert.equal(hook(INPUT('cat x', undefined), state).status, 0)
  assert.match(lines(state).at(-1), /^\d+ \d+ \t: =toolu_1 - 0 [0-9.]+$/)
  assert.equal(parseNames(lines(state).at(-1)).at(0).name, null)
})

test('pretool.sh keeps nasty descriptions on one line, cut, and they decode back', () => {
  const state = fresh('nasty')
  const text = 'Say "hi" \\ back\\slash\nnew line\ttab é中😀 ' + 'x'.repeat(300)
  const escaped = INPUT('ls', text).replace('é', '\\u00e9').replace('中', '\\u4e2d')
  for (const input of [INPUT('ls', text), escaped, INPUT('echo ,"description":"fake"', 'Real one'), JSON.stringify({ session_id: SID, tool_input: { description: 'First "key"', command: 'x' } })]) {
    assert.deepEqual([hook(input, state).status], [0])
  }
  const raw = lines(state)
  assert.equal(raw.length, 4)
  for (const l of raw) {
    assert.doesNotMatch(l.replace(/\t: =\S+ \S+ [01](?: [0-9.]+)?$/, ''), /[\x00-\x1f\x7f]/)
    assert.ok([...l.replace(/^\d+ \d+ /, '').replace(/\t: =\S+ \S+ [01](?: [0-9.]+)?$/, '')].length <= 80, l)
  }
  const names = readNames(path.join(state, 'now')).map(n => n.name)
  assert.match(names[0], /^Say "hi" \\ back\\slash new line tab é中😀 x+$/)
  assert.match(names[1], /^Say "hi" \\ back\\slash new line tab é中😀 x+$/)
  assert.ok([...names[1]].length < [...names[0]].length)
  assert.deepEqual(names.slice(2), ['Real one', 'First "key"'])
  assert.equal(decode('a\\"b\\\\c\\u00e9\\u00'), 'a"b\\cé')
  assert.equal(decode('ends with \\'), 'ends with ')
  assert.equal(nameOf('y'.repeat(100)), 'y'.repeat(79) + '…')
  assert.equal(nameOf('  '), null)
})

test('pretool.sh trims its file to the last 100 lines once it passes 16 KB', () => {
  const state = fresh('trim')
  for (let i = 0; i < 200; i++) hook(INPUT('ls', `Call number ${i} ` + 'y'.repeat(60)), state)
  const all = lines(state)
  const size = readFileSync(path.join(state, 'now', SID)).length
  assert.ok(all.length >= 20 && all.length < 200, `${all.length} lines`)
  assert.ok(size < 24576, `${size} bytes`)
  assert.match(all.at(-1), / Call number 199 y+\t: =toolu_1 - 0 [0-9.]+$/)
  const n = all.map(l => +l.match(/Call number (\d+)/)[1])
  assert.deepEqual(n, n.map((_, k) => 200 - n.length + k))
})

test('pretool.sh fails silently: no session, bad session, empty or broken input, state not writable', () => {
  const state = fresh('fail')
  for (const input of [INPUT('ls', 'No session').replace(/"session_id":"[^"]*",/, ''), INPUT('ls', 'Bad', '../../etc/x'), INPUT('ls', 'Long', 'a'.repeat(65)), '', 'not json "session_id":"', '{"session_id":"abc","tool_input":{"description":"unterminated']) {
    const r = hook(input, state)
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''], input.slice(0, 40))
  }
  assert.ok(!existsSync(path.join(state, 'now')))
  const ro = fresh('ro')
  chmodSync(ro, 0o555)
  try {
    for (const input of [INPUT('ls', 'List'), INPUT('npm test', 'Tests')]) {
      const r = hook(input, ro)
      assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
    }
    const marker = path.join(dir, 'marker'), fake = path.join(dir, 'fake-node.sh')
    writeFileSync(fake, `#!/bin/sh\necho x >> "${marker}"\n`)
    chmodSync(fake, 0o755)
    assert.equal(hook(INPUT('npm test', 'Tests'), ro, { HEADROOM_NODE: fake }).status, 0)
    assert.ok(existsSync(marker))
    assert.deepEqual(readdirSync(ro), [])
  } finally {
    chmodSync(ro, 0o755)
  }
  const missing = hook(INPUT('ls', 'List'), path.join(dir, 'nope', 'state'))
  assert.deepEqual([missing.status, missing.stdout, missing.stderr], [0, '', ''])
})

test('pairUp: closest in time order, denied lines skipped, same-second commands keep their order', () => {
  const r = (t, i, name) => ({ t, i, name })
  const p = pairUp([r(100, 0, 'A'), r(100, 1, 'B')], [{ pid: 11, start: 100.6 }, { pid: 10, start: 100.3 }])
  assert.deepEqual([p.get(10).name, p.get(11).name], ['A', 'B'])
  const q = pairUp([r(100, 0, 'denied'), r(103, 1, 'retry')], [{ pid: 20, start: 103.4 }])
  assert.equal(q.get(20).name, 'retry')
  assert.equal(pairUp([r(100, 0, 'late')], [{ pid: 30, start: 111 }]).size, 0)
  assert.equal(pairUp([r(100, 0, 'early')], [{ pid: 31, start: 97.9 }]).size, 0)
})

test('agents: names live commands by start time, keeps Headroom jobs once, leaves unnamed processes as groups', () => {
  const rows = parseProcs(NAMED_PS)
  const names = parseNames(NAMED_LINES)
  const [a, b] = agents(rows, NAMED_JOBS, { names, at: NAMED_AT })
  assert.equal(a.pid, 4000)
  const turn = nameOf('Turn load-test staging off and check that it \\"really\\" stopped, then report back to me')
  assert.ok(turn.endsWith('…') && [...turn].length === 80)
  assert.deepEqual(a.commands, [
    { name: 'Watch the build log', ageS: 120, count: 2, mb: 12, cpu: 5, procs: [{ name: 'zsh', count: 1 }, { name: 'tail', count: 1 }], headroom: null, agentId: null, loop: false },
    { name: 'Run the tests through Headroom', ageS: 60, count: 3, mb: 342, cpu: 91, procs: [{ name: 'zsh', count: 1 }, { name: 'node', count: 1 }, { name: 'npm', count: 1 }], headroom: { jobId: 9, type: 'test-suite', label: 'Run the tests', state: 'running' }, agentId: null, loop: false },
    { name: turn, ageS: 35, count: 3, mb: 43, cpu: 12, procs: [{ name: 'zsh', count: 1 }, { name: 'node', count: 1 }, { name: 'sleep', count: 1 }], headroom: null, agentId: null, loop: false },
  ])
  assert.deepEqual(a.groups, [
    { name: 'python3', count: 1, mb: 50, cpu: 0, oldestS: 3600 },
    { name: 'zsh', count: 1, mb: 2, cpu: 0, oldestS: 3600 },
  ])
  assert.deepEqual([a.loops.count, a.totals.procs], [0, 10])
  assert.deepEqual([b.pid, b.commands, b.groups.map(g => g.name)], [6000, [], ['zsh']])
  const text = procsText({ ...leftovers(rows), agents: [a, b] })
  assert.match(text, /^ {4}"Watch the build log" {2}not through Headroom {2}running 2m, 12 MB, 5% CPU \(zsh tail\)$/m)
  assert.match(text, /^ {4}"Run the tests through Headroom" {2}headroom: test-suite \(job 9, running\) {2}running 1m, 342 MB, 91% CPU \(zsh node npm\)$/m)
  assert.doesNotMatch(text, /Old thing|List the folder|From a session that ended|headroom: test-suite "Run the tests"/)
  const gone = rows.filter(r => ![4200, 4201, 4202].includes(r.pid))
  const after = agents(gone, NAMED_JOBS, { names, at: NAMED_AT }).find(x => x.pid === 4000)
  assert.deepEqual(after.commands.map(c => c.name), ['Watch the build log', 'Run the tests through Headroom'])
  assert.deepEqual(agents(rows, NAMED_JOBS).find(x => x.pid === 4000).commands, [])
  const later = agents(rows, NAMED_JOBS, { names, at: NAMED_AT + 3600000 }).find(x => x.pid === 4000)
  assert.deepEqual(later.commands, [])
})

test('agents: a line whose agent process is gone names a process only when exactly one fits', () => {
  const T = NAMED_AT / 1000
  const ps = `  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
 4100  4000  4100       00:20   0:00.10   0.0   2048 zsh
 4500  4000  4500       00:50   0:00.10   0.0   2048 zsh
 4600  4000  4600       00:51   0:00.10   0.0   2048 zsh
`
  const one = agents(parseProcs(ps), [], { names: parseNames(`${T - 21} 9999 Lone one\t:\n`), at: NAMED_AT })[0]
  assert.deepEqual(one.commands.map(c => c.name), ['Lone one'])
  const two = agents(parseProcs(ps), [], { names: parseNames(`${T - 51} 9999 Which one\t:\n`), at: NAMED_AT })[0]
  assert.deepEqual(two.commands, [])
})

test('pruneNames removes files older than a day whose agent process is gone', () => {
  const now = path.join(fresh('prune'), 'now')
  mkdirSync(now)
  const old = (Date.now() - 2 * 86400000) / 1000
  writeFileSync(path.join(now, 'gone-old'), '1 111 a\t:\n')
  writeFileSync(path.join(now, 'live-old'), '1 222 b\t:\n')
  writeFileSync(path.join(now, 'gone-new'), '1 111 c\t:\n')
  writeFileSync(path.join(now, 'not.a.session'), '1 111 d\t:\n')
  for (const f of ['gone-old', 'live-old', 'not.a.session']) utimesSync(path.join(now, f), old, old)
  assert.equal(pruneNames(now, pid => pid === 222), 1)
  assert.deepEqual(readdirSync(now).sort(), ['gone-new', 'live-old', 'not.a.session'])
  assert.equal(pruneNames(path.join(dir, 'missing'), () => false), 0)
})

test('agents: a queued command\'s clock starts when the job starts, with or without a name', () => {
  const row = (pid, ppid, name, ageS) => ({ pid, ppid, name, ageS, rssMB: 1, pcpu: 0, cpuS: 0 })
  const rows = [row(50, 1, 'claude', 5000), row(60, 50, 'zsh', 1828), row(61, 60, 'headroom', 1828), row(62, 61, 'gradle', 28)]
  const rec = { t: 3172, ppid: 50, name: 'Build', i: 0, u: 'toolu_1', agentId: null, bg: true, sid: 's' }
  const agent = (names, startedAt) => agents(rows, [{ id: 7, pid: 61, childPid: 62, type: 'jvm-build', state: 'running', startedAt }], { names, at: 5000000 })[0]
  assert.deepEqual(agent([rec], 4972000).commands.map(c => c.ageS), [28])
  assert.deepEqual(agent([rec], null).commands.map(c => c.ageS), [1828])
  assert.equal(agent([], 4972000).groups.find(g => g.headroom).oldestS, 28)
})

import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, utimesSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { parseNames } from '../lib/now.mjs'
import { agents, parseProcs, procsText, leftovers, sessionLine } from '../lib/procs.mjs'
import { facts, loadSessions, parseEvents, parseSession, pruneSessions, sessionFacts } from '../lib/sessions.mjs'
import { recentFn, recentOf, recordPeaks } from '../lib/recent.mjs'
import { open, record } from '../lib/store.mjs'
import { RECENT } from '../lib/limits.mjs'
import { BIN } from './bin.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const PRETOOL = path.join(ROOT, 'hooks/pretool.sh')
const EVENT = path.join(ROOT, 'hooks/event.sh')
const SID = '5e5510aa-1234-4cde-9abc-1234567890ab'
let dir

before(() => { dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-sess-')) })
after(() => rmSync(dir, { recursive: true, force: true }))

const fresh = name => {
  const p = path.join(dir, name)
  mkdirSync(p, { recursive: true })
  return p
}
const run = (script, input, state, extra = {}) => spawnSync('/bin/sh', ['-c', `bash "${script}"`], { timeout: 120000, input, encoding: 'utf8', env: { ...process.env, HEADROOM_STATE: state, HEADROOM_NODE: '', HEADROOM_BIN: BIN, ...extra } })
const pre = (input, state) => spawnSync('/bin/sh', [PRETOOL], { timeout: 120000, input, encoding: 'utf8', env: { ...process.env, HEADROOM_STATE: state, HEADROOM_NODE: '', HEADROOM_BIN: BIN } })
const common = (more = {}) => ({ session_id: SID, transcript_path: `/x/p/${SID}.jsonl`, cwd: '/Users/me/Code/shop', permission_mode: 'default', ...more })

test('pretool.sh records tool_use_id, agent and background on the same line, and the session file once', () => {
  const state = fresh('pre')
  const r1 = pre(JSON.stringify({ ...common({ hook_event_name: 'PreToolUse' }), tool_name: 'Bash', tool_input: { command: 'npm run dev &', description: 'Start server', run_in_background: true }, tool_use_id: 'toolu_A1' }), state)
  const r2 = pre(JSON.stringify({ ...common({ cwd: '/elsewhere', agent_id: 'a82a8ff4f958e35d4', agent_type: 'general-purpose', hook_event_name: 'PreToolUse' }), tool_name: 'Bash', tool_input: { command: 'ls "\\"tool_use_id\\":\\"toolu_FAKE\\""' }, tool_use_id: 'toolu_A2' }), state)
  for (const r of [r1, r2]) assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
  const recs = parseNames(readFileSync(path.join(state, 'now', SID), 'utf8'))
  assert.deepEqual(recs.map(({ name, u, agentId, bg, ppid }) => ({ name, u, agentId, bg, ppid })), [
    { name: 'Start server', u: 'toolu_A1', agentId: null, bg: true, ppid: process.pid },
    { name: null, u: 'toolu_A2', agentId: 'a82a8ff4f958e35d4', bg: false, ppid: process.pid },
  ])
  const raw = readFileSync(path.join(state, 'now', SID), 'utf8')
  assert.doesNotMatch(raw, /npm run|FAKE|ls /)
  assert.deepEqual(parseSession(readFileSync(path.join(state, 'sessions', SID), 'utf8')), { ppid: process.pid, transcript: `/x/p/${SID}.jsonl`, cwd: '/Users/me/Code/shop' })
  const big = 'x'.repeat(48000)
  const r3 = pre(JSON.stringify({ ...common({ hook_event_name: 'PreToolUse' }), tool_name: 'Bash', tool_input: { command: big, description: 'Big one' }, tool_use_id: 'toolu_A3' }), state)
  assert.equal(r3.status, 0)
  assert.equal(parseNames(readFileSync(path.join(state, 'now', SID), 'utf8')).at(-1).u, 'toolu_A3')
})

test('event.sh writes one line per event with ids and counts only, never content', () => {
  const state = fresh('ev')
  const secret = 'SECRET_OUTPUT "tool_use_id":"toolu_FAKE" "agent_id":"fake" "duration_ms":99 \\ \n'
  const inputs = [
    { ...common({ hook_event_name: 'PostToolUse' }), tool_name: 'Bash', tool_input: { command: 'cat SECRET_CMD' }, tool_response: { stdout: secret, stderr: '' }, tool_use_id: 'toolu_B1', duration_ms: 1234 },
    { ...common({ hook_event_name: 'PostToolUseFailure', agent_id: 'aaa111', agent_type: 'general-purpose' }), tool_name: 'Bash', tool_input: { command: 'false' }, error: 'SECRET_ERROR', tool_use_id: 'toolu_B2' },
    { ...common({ hook_event_name: 'SubagentStart' }), agent_id: 'aaa111', agent_type: 'agent-protocols:code-reviewer' },
    { ...common({ hook_event_name: 'SubagentStop' }), agent_id: 'aaa111', agent_type: 'general-purpose', agent_transcript_path: '/x/SECRET_PATH.jsonl', last_assistant_message: 'SECRET_MESSAGE' },
    { ...common({ hook_event_name: 'Notification' }), notification_type: 'permission_prompt', message: 'SECRET_MESSAGE wants to run', title: 'SECRET_TITLE' },
    { ...common({ hook_event_name: 'SessionEnd' }), reason: 'clear' },
    { ...common({ hook_event_name: 'UserPromptSubmit' }), prompt: 'SECRET_PROMPT' },
  ]
  for (const i of inputs) {
    const r = run(EVENT, JSON.stringify(i), state)
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
  }
  const text = readFileSync(path.join(state, 'events', SID), 'utf8')
  assert.doesNotMatch(text, /SECRET|FAKE|fake|d=99|clear|cat |shop/)
  const ev = parseEvents(text).map(({ t, i, ppid, ...e }) => e)
  assert.deepEqual(ev, [
    { event: 'PostToolUse', toolUseId: 'toolu_B1', durationMs: 1234 },
    { event: 'PostToolUseFailure', toolUseId: 'toolu_B2', agentId: 'aaa111', agentType: 'general-purpose', failed: true },
    { event: 'SubagentStart', agentId: 'aaa111', agentType: 'agent-protocols:code-reviewer' },
    { event: 'SubagentStop', agentId: 'aaa111', agentType: 'general-purpose' },
    { event: 'Notification', notification: 'permission_prompt' },
    { event: 'SessionEnd' },
  ])
})

test('event.sh copes with a 5 MB input whose ids sit at either end in under 1 s of CPU, and with broken input', () => {
  const state = fresh('big')
  const out = 'line "quoted" \\ "tool_use_id":"toolu_FAKE" é\n'.repeat(110000)
  const tail = JSON.stringify({ ...common({ agent_id: 'abc', hook_event_name: 'PostToolUse' }), tool_name: 'Bash', tool_input: { command: 'x' }, tool_response: { stdout: out }, tool_use_id: 'toolu_TAIL', duration_ms: 77 })
  const head = JSON.stringify({ tool_use_id: 'toolu_HEAD', session_id: SID, hook_event_name: 'PostToolUse', tool_response: { stdout: out }, duration_ms: 5 })
  assert.ok(tail.length > 5e6)
  const times = []
  for (const input of [tail, head]) {
    const tf = path.join(state, `time-${times.length}`)
    const r = spawnSync('/bin/sh', ['-c', `/usr/bin/time -p -o "${tf}" bash "${EVENT}"`], { timeout: 120000, input, encoding: 'utf8', env: { ...process.env, HEADROOM_STATE: state, HEADROOM_NODE: '', HEADROOM_BIN: BIN } })
    const cpu = readFileSync(tf, 'utf8').split('\n').map(l => l.split(' ')).filter(p => p[0] === 'user' || p[0] === 'sys').map(p => +p[1])
    assert.equal(cpu.length, 2)
    times.push((cpu[0] + cpu[1]) * 1000)
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
  }
  assert.ok(Math.max(...times) < 1000, times.join(' '))
  const ev = parseEvents(readFileSync(path.join(state, 'events', SID), 'utf8'))
  assert.deepEqual(ev.map(e => [e.toolUseId, e.agentId, e.durationMs]), [['toolu_TAIL', 'abc', 77], ['toolu_HEAD', undefined, 5]])
  for (const input of ['', 'not json', '{"session_id":"../etc","hook_event_name":"SessionEnd"}', `{"session_id":"${SID}","hook_event_name":"Bogus"}`, `{"session_id":"${SID}","hook_event_name":"PostToolUse","tool_use_id":"bad id"}`]) {
    const r = run(EVENT, input, state)
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
  }
  assert.deepEqual(readdirSync(path.join(state, 'events')), [SID])
  assert.equal(parseEvents(readFileSync(path.join(state, 'events', SID), 'utf8')).length, 3)
  const ro = fresh('ro')
  chmodSync(ro, 0o555)
  try {
    const r = run(EVENT, tail.slice(0, 2000) + '"}', ro)
    assert.deepEqual([r.status, r.stdout, r.stderr], [0, '', ''])
    assert.deepEqual(readdirSync(ro), [])
  } finally {
    chmodSync(ro, 0o755)
  }
})

test('event.sh trims its file past 32 KB but keeps subagent and session-end lines', () => {
  const state = fresh('trim')
  mkdirSync(path.join(state, 'events'))
  const T = Math.floor(Date.now() / 1000)
  const lines = [`${T} 1 SubagentStart\t: a=keepme t=general-purpose`]
  for (let i = 0; i < 700; i++) lines.push(`${T} 1 PostToolUse\t: u=toolu_${String(i).padStart(30, '0')} d=1`)
  writeFileSync(path.join(state, 'events', SID), lines.join('\n') + '\n')
  let ev, i = 0
  do {
    run(EVENT, JSON.stringify({ ...common({ hook_event_name: 'PostToolUse' }), tool_use_id: `toolu_N${i}` }), state)
    ev = parseEvents(readFileSync(path.join(state, 'events', SID), 'utf8'))
  } while (ev.length > 400 && ++i < 200)
  assert.ok(ev.length < 400, String(ev.length))
  assert.equal(ev[0].agentId, 'keepme')
  assert.equal(ev.at(-1).toolUseId, `toolu_N${i}`)
})

const AT = 1800000000000
const T = AT / 1000
const PS = `  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude
 4100  4000  4100       00:29   0:00.10   0.0   2048 /bin/zsh
 4101  4100  4100       00:28   0:05.00  50.0 102400 node
 4200  4000  4200       03:19   0:00.10   0.0   2048 /bin/zsh
 4201  4200  4200       03:18   0:01.00   3.0  51200 node
 4300  4000  4300       04:59   0:00.10   0.0   2048 /bin/zsh
 4301  4300  4300       00:03   0:00.00   0.0    512 sleep
 4500  4000  4500       01:39   0:00.10   0.0   2048 /bin/zsh
 4501  4500  4500       01:38   0:00.10   0.0  10240 node
 6000     1  6000    01:00:00   0:10.00   1.0 102400 claude
`
const rec = (dt, name, u, agent = '-', bg = 0) => `${T - dt} 4000 ${name}\t: =${u} ${agent} ${bg}`
const NOW_LINES = [
  rec(100, 'Build it', 'toolu_1'),
  rec(30, 'Run tests', 'toolu_2'),
  rec(60, 'Ask first', 'toolu_3', 'aX'),
  rec(50, 'Denied one', 'toolu_4'),
  rec(40, 'Quick one', 'toolu_5'),
  rec(200, 'Server', 'toolu_6', '-', 1),
  rec(300, '', 'toolu_7', 'aY'),
  `${T - 100} 4000 Old style line\t:`,
].join('\n') + '\n'
const EVENT_LINES = [
  `${T - 400} 4000 SubagentStart\t: a=aX t=general-purpose`,
  `${T - 350} 4000 SubagentStart\t: a=aY t=Explore`,
  `${T - 340} 4000 SubagentStart\t: a=aS t=Explore`,
  `${T - 330} 4000 SubagentStop\t: a=aS t=Explore`,
  `${T - 199} 4000 PostToolUse\t: u=toolu_6 d=40`,
  `${T - 90} 4000 PostToolUse\t: u=toolu_1 d=10000`,
  `${T - 39} 4000 PostToolUse\t: u=toolu_5 d=300`,
  `${T - 5} 4000 Notification\t: n=permission_prompt`,
].join('\n') + '\n'

function fixture(name, { title = 'Fix checkout flow with a title that is far too long to show in a thin side column' } = {}) {
  const state = fresh(`${name}/state`), root = fresh(`${name}/projects`)
  const folder = path.join(root, '-Users-me-Code-shop', SID)
  mkdirSync(path.join(folder, 'subagents'), { recursive: true })
  if (title) writeFileSync(path.join(folder, 'custom-title.json'), JSON.stringify({ customTitle: title, by: 'host' }))
  const sub = (id, meta, ageS) => {
    const f = path.join(folder, 'subagents', `agent-${id}.jsonl`)
    writeFileSync(f, '{"never":"parsed"}\n')
    if (meta) writeFileSync(path.join(folder, 'subagents', `agent-${id}.meta.json`), JSON.stringify(meta))
    const t = (AT - ageS * 1000) / 1000
    utimesSync(f, t, t)
    if (meta) utimesSync(path.join(folder, 'subagents', `agent-${id}.meta.json`), t - 60, t - 60)
  }
  sub('aX', { agentType: 'general-purpose', description: 'Server: stay up under load', model: 'opus', effort: 'medium', toolUseId: 'toolu_x' }, 20)
  sub('aY', { agentType: 'Explore', description: 'Find the slow query' }, 400)
  sub('aQ', { agentType: 'general-purpose', description: 'Started before the hooks' }, 30)
  sub('aS', { description: 'Stopped one' }, 10)
  sub('aOld', { description: 'Long done' }, 1200)
  for (const d of ['now', 'events', 'sessions']) mkdirSync(path.join(state, d))
  writeFileSync(path.join(state, 'now', SID), NOW_LINES)
  writeFileSync(path.join(state, 'events', SID), EVENT_LINES)
  writeFileSync(path.join(state, 'sessions', SID), `4000\t${folder}.jsonl\t/Users/me/Code/shop\n`)
  return { state, root, folder }
}

test('sessions: commands end by their tool_use_id, wait for permission, go stale, and sit under their subagent', () => {
  const { state, root } = fixture('main')
  const list = loadSessions(state, { live: p => p === 4000, root, now: AT }).map(s => facts(s, AT))
  assert.equal(list.length, 1)
  const [a, b] = agents(parseProcs(PS), [], { at: AT, sessions: list })
  assert.deepEqual([a.pid, a.title, a.project, a.session, a.ended, a.idle], [4000, 'Fix checkout flow with a title that is far too long to show…', 'shop', SID.slice(0, 8), false, false])
  assert.deepEqual(a.waiting, { kind: 'permission', ageS: 5 })
  assert.deepEqual(a.commands.map(c => [c.name, c.ageS, c.count, c.loop]), [['Server', 199, 2, false], ['Run tests', 29, 2, false]])
  assert.deepEqual(a.subagents.map(s => [s.id, s.description, s.agentType, s.lastActiveS, s.quiet, s.commands.map(c => [c.name, c.count, c.loop])]), [
    ['aX', 'Server: stay up under load', 'general-purpose', 20, false, [['Ask first', 0, false]]],
    ['aY', 'Find the slow query', 'Explore', 400, false, [['command', 2, true]]],
    ['aQ', 'Started before the hooks', 'general-purpose', 30, false, []],
  ])
  assert.deepEqual([a.subagents[0].model, a.subagents[0].effort], ['opus', 'medium'])
  assert.equal(a.loops.count, 1)
  assert.ok(a.groups.some(g => g.name === 'node' && g.count === 1))
  assert.equal(b.idle, true)
  const text = procsText({ ...leftovers(parseProcs(PS)), agents: [a, b] })
  assert.match(text, /^ {2}claude \(pid 4000\) "Fix checkout flow with a title that is far too long to show…" in shop {2}5h old/m)
  assert.match(text, /^ {4}waiting for you: a permission prompt, for 5s$/m)
  assert.match(text, /^ {4}subagent "Server: stay up under load" \(general-purpose, opus medium\) {2}last active 20s ago$/m)
  assert.match(text, /^ {6}"Ask first" {2}not through Headroom {2}running 1m, no process yet/m)
  assert.match(text, /^ {6}"command" {2}not through Headroom {2}running 5m, 3 MB, 0% CPU \(zsh sleep\), wait loop/m)
  assert.doesNotMatch(text, /Build it|Denied one|Quick one|Long done|Stopped one|Old style line/)
  assert.match(sessionLine(a), /^"Fix checkout flow.*" in shop \(claude 4000\): 4 commands running, 3 subagents, waiting for a permission prompt for 5s, 1 wait loop$/)
})

test('sessions: quiet subagents, a late process after a long permission prompt, ended sessions, no events yet', () => {
  const { state, root, folder } = fixture('more', { title: null })
  writeFileSync(path.join(state, 'now', SID), rec(80, 'Slow permit', 'toolu_8', 'aX') + '\n' + rec(400, 'Old done', 'toolu_9') + '\n')
  writeFileSync(path.join(state, 'events', SID), `${T - 500} 4000 SubagentStart\t: a=aX\n${T - 390} 4000 PostToolUse\t: u=toolu_9\n${T - 300} 4000 SubagentStart\t: a=aZ\n`)
  const ps = PS.split('\n').filter(l => !/^ 4[1235]/.test(l)).join('\n') + ' 4400  4000  4400       00:40   0:00.10   0.0   2048 /bin/zsh\n'
  let [a] = agents(parseProcs(ps), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.equal(a.title, null)
  assert.deepEqual(a.subagents.map(s => [s.id, s.commands.map(c => [c.name, c.count]), s.quiet, s.lastActiveS]), [
    ['aX', [['Slow permit', 1]], false, 20], ['aY', [], true, 400], ['aZ', [], false, null], ['aQ', [], false, 30], ['aS', [], false, 10],
  ])
  const f = path.join(folder, 'subagents', 'agent-aQ.jsonl')
  utimesSync(f, (AT - 700000) / 1000, (AT - 700000) / 1000)
  ;[a] = agents(parseProcs(ps), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.deepEqual(a.subagents.find(s => s.id === 'aQ'), undefined)
  utimesSync(f, (AT - 240000) / 1000, (AT - 240000) / 1000)
  ;[a] = agents(parseProcs(ps), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.deepEqual([a.subagents.find(s => s.id === 'aQ').quiet, a.subagents.find(s => s.id === 'aQ').lastActiveS], [true, 240])
  writeFileSync(path.join(state, 'events', SID), `${T - 500} 4000 SubagentStart\t: a=aX\n${T - 2} 4000 SessionEnd\t:\n`)
  ;[a] = agents(parseProcs(ps), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.deepEqual([a.ended, a.subagents.length, a.commands.length, a.waiting], [true, 0, 0, null])
  rmSync(path.join(state, 'events', SID))
  writeFileSync(path.join(state, 'now', SID), rec(20, 'No events yet', 'toolu_10') + '\n' + rec(5, '', 'toolu_11') + '\n')
  const ps2 = PS.split('\n').filter(l => !/^ 4[2345]/.test(l)).join('\n') + '\n'
  ;[a] = agents(parseProcs(ps2), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.deepEqual(a.commands.map(c => c.name), [])
  ;[a] = agents(parseProcs(PS.split('\n').filter(l => !/^ 4[2345]/.test(l)).join('\n').replace('00:29', '00:19').replace('00:28', '00:18') + '\n'), [], { at: AT, sessions: sessionFacts(state, { live: () => true, root, now: AT }) })
  assert.deepEqual(a.commands.map(c => c.name), ['No events yet'])
})

test('sessions: waiting kinds clear on later activity; prune removes ended and day-old sessions of gone agents', () => {
  const s = (events, records = []) => facts({ sid: 'x', records, events: parseEvents(events.join('\n')), file: null, ppids: [], subs: new Map() }, AT)
  assert.deepEqual(s([`${T - 70} 1 Notification\t: n=idle_prompt`]).waiting, { kind: 'idle', ageS: 70 })
  assert.deepEqual(s([`${T - 7} 1 Notification\t: n=elicitation_dialog`]).waiting, { kind: 'input', ageS: 7 })
  assert.equal(s([`${T - 7} 1 Notification\t: n=permission_prompt`, `${T - 6} 1 PostToolUse\t: u=toolu_1`]).waiting, null)
  assert.equal(s([`${T - 7} 1 Notification\t: n=permission_prompt`], parseNames(`${T - 3} 1 next\t: =toolu_2 - 0\n`)).waiting, null)
  assert.equal(s([`${T - 7} 1 Notification\t: n=auth_success`]).waiting, null)
  const state = fresh('prune')
  for (const d of ['now', 'events', 'sessions']) mkdirSync(path.join(state, d))
  const now = Date.now(), t = Math.floor(now / 1000)
  const put = (d, sid, text, ageS = 0) => {
    writeFileSync(path.join(state, d, sid), text)
    const m = (now - ageS * 1000) / 1000
    utimesSync(path.join(state, d, sid), m, m)
  }
  put('now', 'ended', `${t - 300} 111 a\t: =toolu_1 - 0\n`)
  put('events', 'ended', `${t - 120} 111 SessionEnd\t:\n`)
  put('events', 'justended', `${t - 5} 111 SessionEnd\t:\n`)
  put('now', 'oldgone', `${t - 200000} 222 b\t:\n`, 200000)
  put('sessions', 'oldgone', `222\t/x/oldgone.jsonl\t/x\n`, 200000)
  put('now', 'oldlive', `${t - 200000} 333 c\t:\n`, 200000)
  put('sessions', 'oldlivefile', `333\t/x/y.jsonl\t/x\n`, 200000)
  put('now', 'fresh', `${t} 222 d\t:\n`)
  assert.equal(pruneSessions(state, pid => pid === 333, now), 4)
  assert.deepEqual(['now', 'events', 'sessions'].map(d => readdirSync(path.join(state, d)).sort()), [['fresh', 'oldlive'], ['justended'], ['oldlivefile']])
  assert.ok(!existsSync(path.join(dir, 'nothing')))
})

test('recent: finished commands with time, failure, peaks over two readings, Headroom runs, newest first, per subagent', () => {
  const state = fresh('recent/state'), root = fresh('recent/projects')
  for (const d of ['now', 'events', 'sessions']) mkdirSync(path.join(state, d))
  const db = open(fresh('recent/db'))
  const put = (recs, evs) => {
    writeFileSync(path.join(state, 'now', SID), recs.join('\n') + '\n')
    writeFileSync(path.join(state, 'events', SID), evs.join('\n') + '\n')
  }
  const sess = at => loadSessions(state, { live: p => p === 4000, root, now: at }).map(s => facts(s, at))
  const head = `  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM\n 4000     1  4000    05:00:00   1:00.00   2.0 204800 claude\n`
  const early = [rec(8000, 'Too old', 'toolu_old'), rec(600, 'Build', 'toolu_a'), rec(500, 'Server', 'toolu_g', '-', 1)]
  const earlyEv = [`${T - 7900} 4000 PostToolUse\t: u=toolu_old d=100000`, `${T - 499} 4000 PostToolUse\t: u=toolu_g d=40`]
  put(early, earlyEv)
  const r1 = head + ` 4100  4000  4100       02:30   0:00.10   0.0      0 /bin/zsh\n 4101  4100  4100       02:29   0:05.00  50.0 102400 node\n 4300  4000  4300       00:50   0:00.10   0.0      0 /bin/zsh\n 4301  4300  4300       00:49   0:01.00   5.0  51200 node\n`
  const r2 = head + ` 4100  4000  4100       03:00   0:00.10   0.0      0 /bin/zsh\n 4101  4100  4100       02:59   0:05.00  20.0 307200 node\n 4300  4000  4300       01:20   0:00.10   0.0      0 /bin/zsh\n 4301  4300  4300       01:19   0:01.00  80.0  40960 node\n`
  assert.equal(recordPeaks(db, parseProcs(r1), AT - 450000, sess(AT - 450000)), 2)
  assert.equal(recordPeaks(db, parseProcs(r2), AT - 420000, sess(AT - 420000)), 2)
  put([...early, rec(350, 'Never seen bg', 'toolu_h', '-', 1), rec(300, 'Lint', 'toolu_b'), rec(200, 'Sub one', 'toolu_s1', 'aX'), rec(150, 'Sub two', 'toolu_s2', 'aX'), rec(100, 'Quick', 'toolu_c'), rec(60, 'Running', 'toolu_r')], [
    ...earlyEv, `${T - 400} 4000 PostToolUse\t: u=toolu_a d=200000`, `${T - 349} 4000 PostToolUse\t: u=toolu_h d=30`, `${T - 290} 4000 PostToolUseFailure\t: u=toolu_b f=1`,
    `${T - 250} 4000 SubagentStart\t: a=aX t=general-purpose`, `${T - 190} 4000 PostToolUse\t: u=toolu_s1 a=aX d=10000`, `${T - 149} 4000 PostToolUse\t: u=toolu_s2 a=aX d=1000`, `${T - 99} 4000 PostToolUse\t: u=toolu_c d=400`,
  ])
  const jobId = record(db, { type: 'test-file', session: SID, arrived_at: AT - 299000, started_at: AT - 299000 }, { status: 'done', endedAt: AT - 291000, durationS: 7.5, peakMB: 222, exitCode: 1 })
  record(db, { type: 'other', session: 'someone-else', arrived_at: AT - 299000, started_at: AT - 299000 }, { status: 'done', endedAt: AT - 291000, durationS: 1, peakMB: 1, exitCode: 0 })
  const now = head + ` 4500  4000  4500       00:59   0:00.10   0.0      0 /bin/zsh\n 4501  4500  4500       00:58   0:00.10   1.0  10240 node\n`
  const [a] = agents(parseProcs(now), [], { at: AT, sessions: sess(AT), recent: recentFn(db, AT) })
  assert.deepEqual(a.commands.map(c => c.name), ['Running'])
  assert.deepEqual(a.recent, [
    { id: 'toolu_c', name: 'Quick', startedAt: AT - 100000, endedAt: AT - 99000, tookS: 0.4, failed: false, peakMB: null, peakCpu: null, headroom: null },
    { id: 'toolu_b', name: 'Lint', startedAt: AT - 300000, endedAt: AT - 290000, tookS: 7.5, failed: true, peakMB: 222, peakCpu: null, headroom: { jobId, type: 'test-file' } },
    { id: 'toolu_a', name: 'Build', startedAt: AT - 600000, endedAt: AT - 400000, tookS: 200, failed: false, peakMB: 300, peakCpu: 50, headroom: null },
    { id: 'toolu_g', name: 'Server', startedAt: AT - 500000, endedAt: AT - 420000, tookS: 80, failed: false, peakMB: 50, peakCpu: 80, headroom: null },
  ])
  assert.deepEqual(a.subagents.map(s => [s.id, s.recent.map(r => [r.name, r.tookS, r.endedAt])]), [['aX', [['Sub two', 1, AT - 149000], ['Sub one', 10, AT - 190000]]]])
  assert.equal(recordPeaks(db, parseProcs(now), AT + 2 * 86400000, sess(AT)), 0)
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM cmdpeaks').get().n, 0)
  db.close()
})

test('recent: at most the set number per session and per subagent, only the last hours', () => {
  const records = [], ends = new Map()
  for (let i = 0; i < 12; i++) records.push({ t: T - 1000 + i * 10, u: `m${i}`, name: `m${i}`, agentId: null, bg: false })
  for (let i = 0; i < 7; i++) records.push({ t: T - 900 + i * 10, u: `s${i}`, name: `s${i}`, agentId: 'aB', bg: false })
  records.push({ t: T - RECENT.hours * 3600 - 10, u: 'gone', name: 'gone', agentId: null, bg: false })
  for (const r of records) ends.set(r.u, { t: r.t + 5, event: 'PostToolUse', durationMs: 5000 })
  ends.set('gone', { t: T - RECENT.hours * 3600 - 1, event: 'PostToolUse' })
  const out = recentOf({ sid: SID, records, ends }, [{ id: 'm11' }], { peaks: new Map(), runs: [] }, AT)
  assert.deepEqual(out.main.map(r => r.id), ['m10', 'm9', 'm8', 'm7', 'm6', 'm5', 'm4', 'm3'])
  assert.deepEqual(out.subs.get('aB').map(r => r.id), ['s6', 's5', 's4', 's3', 's2'])
  assert.equal(RECENT.main, 8)
  assert.equal(RECENT.sub, 5)
})

import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { open } from '../lib/store.mjs'
import { chain, job, ownerOf, target } from '../lib/tell.mjs'
import { BIN } from './bin.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
let dir, env

before(() => {
  dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-tell-'))
  mkdirSync(path.join(dir, 'home'))
  writeFileSync(path.join(dir, 'config.json'), JSON.stringify({ queue: { stallSeconds: 1, sampleSeconds: 0.25 } }))
  writeFileSync(path.join(dir, 'fake.json'), JSON.stringify({ readings: {
    memory: { totalBytes: 8589934592, freePercent: 60, availableMB: 4915, pressureLevel: 1, swapUsedMB: 100, swapTotalMB: 1024 },
    cpu: { cores: 8, load: [2, 2, 2], perCore: 0.25 }, disk: { freeBytes: 50e9, totalBytes: 245e9, freeGB: 50, usedPercent: 80 },
    battery: { present: false }, thermal: { speedLimit: null }, network: { defaultRoute: true }, processes: { topMemory: [], topCpu: [], heavy: {} },
  } }))
  env = {
    ...process.env, HOME: path.join(dir, 'home'), HEADROOM_STATE: path.join(dir, 'state'), HEADROOM_TMP_ROOT: path.join(dir, 'gtmp'), HEADROOM_CONFIG: path.join(dir, 'config.json'),
    HEADROOM_CLAUDE_PROJECTS: path.join(dir, 'projects'), HEADROOM_FAKE_READING: path.join(dir, 'fake.json'), HEADROOM_POLL_SECONDS: '0.3', HEADROOM_QUIET: '', HEADROOM_NO_FETCH: '1',
    HEADROOM_NODE: '', HEADROOM_BIN: BIN, CLAUDE_CODE_SESSION_ID: '',
  }
})
after(() => rmSync(dir, { recursive: true, force: true }))

const pretool = (sid, agent) => spawnSync('sh', [path.join(ROOT, 'hooks/pretool.sh')], { timeout: 120000,
  input: JSON.stringify({ session_id: sid, hook_event_name: 'PreToolUse', cwd: dir, tool_name: 'Bash', tool_input: { command: 'ls -la' }, tool_use_id: 'toolu_1', ...(agent ? { agent_id: agent } : {}) }),
  encoding: 'utf8', env,
}).stdout

test('b_run_stderr: a stalled run tells its session on the next hook, once, and no other session', () => {
  const r = spawnSync(process.execPath, [HEADROOM, 'run', '--session', 'own-1', '--type', 'other', '--', 'sleep', '2'], { timeout: 120000, env, encoding: 'utf8', cwd: dir })
  assert.equal(r.status, 0, r.stderr)
  assert.match(r.stderr, /used almost no CPU/)
  assert.equal(pretool('other-2'), '')
  const told = JSON.parse(pretool('own-1')).hookSpecificOutput.additionalContext.split('\n')
  assert.equal(told.length, 2, told.join('\n'))
  assert.match(told[0], new RegExp(`^headroom: your other in ${path.basename(dir)} used almost no CPU for \\d+s: it may be stalled; slot freed, Headroom leaves it running$`))
  assert.match(told[1], /finished: exit 0, took \d+s, peak \d+ MB, waited \d+s$/)
  assert.equal(pretool('own-1'), '')
})

test('owner: the Bash call recorded by the agent nearest above the run, before its shell started', () => {
  const rows = [{ pid: 50, ppid: 40, start: 1000_500 }, { pid: 40, ppid: 30, start: 999_000 }, { pid: 30, ppid: 1, start: 1 }]
  const links = chain(rows, 50)
  assert.deepEqual(links.map(l => l.pid), [50, 40, 30])
  const recs = [
    { sid: 'a', ppid: 30, t: 990, i: 0, agentId: null, bg: false },
    { sid: 'a', ppid: 30, t: 999, i: 1, agentId: 'sub-1', bg: true },
    { sid: 'b', ppid: 30, t: 1005, i: 0, agentId: null, bg: true },
    { sid: 'c', ppid: 77, t: 999, i: 0, agentId: null, bg: true },
  ]
  assert.deepEqual(ownerOf(recs, links, null), { sid: 'a', agent: 'sub-1', bg: true })
  assert.deepEqual(ownerOf(recs, links, 'b'), { sid: 'b', agent: null, bg: null })
  assert.deepEqual(ownerOf([], links, 'x'), { sid: 'x', agent: null, bg: null })
})

test('outbox: each (job, kind) once, subagent file until it stops, foreground jobs not told', () => {
  const state = path.join(dir, 'unit')
  const db = open(state)
  const j = { id: 3, arrived_at: 5, type: 'build', label: 'b', project: 'p', session: 's-1', agent: 'ag-1', bg: null }
  assert.equal(job(db, j, 'finished', 'headroom: one'), true)
  assert.equal(job(db, j, 'finished', 'headroom: two'), false)
  assert.equal(readFileSync(path.join(state, 'tell', 's-1@ag-1'), 'utf8'), 'headroom: one\n')
  assert.equal(job(db, { ...j, bg: 0 }, 'stalled1', 'headroom: x'), false)
  assert.equal(job(db, { ...j, session: null }, 'stalled1', 'headroom: x'), false)
  mkdirSync(path.join(state, 'events'), { recursive: true })
  writeFileSync(path.join(state, 'events', 's-1'), '1800000000 4242 SubagentStop\t: a=ag-1\n')
  assert.equal(target(state, 's-1', 'ag-1'), path.join(state, 'tell', 's-1'))
  assert.equal(job(db, j, 'stalled1', 'headroom: "quoted"'), true)
  assert.equal(readFileSync(path.join(state, 'tell', 's-1'), 'utf8'), "headroom: 'quoted'\n")
  assert.ok(!existsSync(path.join(state, 'owned')))
  db.close()
})

test('Stop waiter: a bare, dead or reused-pid mark ends it at once; a live job keeps it until its own deadline', () => {
  const state = path.join(dir, 'stop')
  mkdirSync(path.join(state, 'owned'), { recursive: true })
  const stop = arg => {
    const t = Date.now()
    const r = spawnSync('bash', [path.join(ROOT, 'hooks/tell.sh'), ...(arg ? [arg] : [])], { timeout: 120000, input: JSON.stringify({ session_id: 's-9', hook_event_name: 'Stop' }), encoding: 'utf8', env: { ...env, HEADROOM_STATE: state } })
    return { status: r.status, s: (Date.now() - t) / 1000 }
  }
  const mark = text => writeFileSync(path.join(state, 'owned', 's-9.3'), text)
  const started = Math.floor((Date.now() - process.uptime() * 1000) / 1000)
  for (const text of ['', '999999 1700000000\n', `${process.pid} 1700000000\n`]) {
    mark(text)
    const r = stop('600')
    assert.equal(r.status, 0)
    assert.ok(r.s < 5, String(r.s))
    assert.ok(!existsSync(path.join(state, 'owned', 's-9.3')))
  }
  mark(`${process.pid} ${started}\n`)
  assert.ok(stop('').s < 5)
  const r = stop('9')
  assert.equal(r.status, 0)
  assert.ok(r.s >= 4 && r.s < 30, String(r.s))
  assert.ok(!existsSync(path.join(state, 'tell', 's-9.wait')))
})

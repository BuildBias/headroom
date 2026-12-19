import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import http from 'node:http'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, utimesSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { groups } from '../lib/read.mjs'
import { agentProcs, parseProcs } from '../lib/procs.mjs'
import { AGENT_PS } from './cases.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
let dir, env, view

const fake = {
  memory: { totalBytes: 8589934592, freePercent: 60, availableMB: 4915, pressureLevel: 1, swapUsedMB: 100, swapTotalMB: 1024 },
  cpu: { cores: 8, performanceCores: 4, efficiencyCores: 4, load: [2, 2, 2], perCore: 0.25 },
  disk: { freeBytes: 50e9, totalBytes: 245e9, freeGB: 50, usedPercent: 80 },
  battery: { present: true, percent: 80, state: 'charging', source: 'AC Power', minutesRemaining: 40 },
  thermal: { speedLimit: null },
  network: { defaultRoute: true, interface: 'en0' },
  processes: {
    topMemory: [], topCpu: [], heavy: {},
    groups: groups([
      { name: 'node', rssMB: 300, pcpu: 50 }, { name: 'node', rssMB: 540, pcpu: 20 }, { name: 'Google Chrome Helper', rssMB: 200, pcpu: 5 }, { name: 'zsh', rssMB: 2, pcpu: 0 }, { name: 'npm run secret:task --token x', rssMB: 1, pcpu: 0 },
    ]),
  },
  leftovers: { summary: '0 spinning (0.0 cores), 1 waiting loop', spinningCount: 0, cores: 0, loopCount: 1, oldestS: 4000, longLived: [{ name: 'node', ageS: 90000, mb: 200 }] },
  agentProcs: agentProcs(parseProcs(AGENT_PS)),
}

function start(args = [], extra = {}) {
  return new Promise((resolve, reject) => {
    const c = spawn(process.execPath, [HEADROOM, 'view', '--port', '0', ...args], { env: { ...env, ...extra }, cwd: dir })
    let out = '', err = ''
    c.stderr.on('data', d => { err += d })
    c.stdout.on('data', d => {
      out += d
      const m = out.match(/^http:\/\/127\.0\.0\.1:(\d+)\/\n/)
      if (m) resolve({ child: c, port: +m[1], out: () => out, err: () => err })
    })
    c.on('exit', code => reject(new Error(`view exited ${code}: ${err}`)))
  })
}

function get(port, p, { method = 'GET', host = `127.0.0.1:${port}` } = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: p, method, setHost: false, headers: host ? { Host: host } : {} }, res => {
      let body = ''
      res.setEncoding('utf8')
      res.on('data', d => { body += d })
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }))
    })
    req.on('error', reject)
    req.end()
  })
}

before(async () => {
  dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-view-'))
  writeFileSync(path.join(dir, 'fake.json'), JSON.stringify({ readings: fake }))
  env = { ...process.env, HEADROOM_STATE: path.join(dir, 'state'), HEADROOM_TMP_ROOT: path.join(dir, 'gtmp'), HEADROOM_FAKE_READING: path.join(dir, 'fake.json'), HEADROOM_VIEW_IDLE_SECONDS: '', HEADROOM_CLAUDE_PROJECTS: path.join(dir, 'projects') }
  view = await start()
})
after(() => {
  view?.child.kill()
  rmSync(dir, { recursive: true, force: true })
})

test('view: /api/state has the whole picture', async () => {
  const r = await get(view.port, '/api/state')
  assert.equal(r.status, 200)
  assert.match(r.headers['content-type'], /^application\/json/)
  assert.equal(r.headers['cache-control'], 'no-store')
  const s = JSON.parse(r.body)
  assert.deepEqual(Object.keys(s).sort(), ['agents', 'at', 'errors', 'headroom', 'history', 'kept', 'last', 'limits', 'notes', 'now', 'processes', 'readings', 'reasons', 'today', 'verdict'])
  assert.deepEqual({ ...s.today, since: null }, { since: null, runs: 0, waitedS: 0, queued: 0, failed: 0, failedFast: 0, lost: 0, tmpKeptMB: 0 })
  assert.deepEqual(s.notes, [])
  assert.deepEqual(s.agents.map(a => [a.kind, a.pid, a.idle, a.totals.procs]), [['claude', 1000, false, 12], ['codex', 3000, false, 3], ['claude', 2000, true, 0]])
  assert.deepEqual(s.agents[0].loops, { count: 2, shell: 'zsh', oldestS: 10800, mb: 4 })
  assert.ok(s.agents[0].groups.some(g => g.name === 'npm' && g.count === 1))
  assert.equal(s.verdict, 'go')
  assert.deepEqual(Object.keys(s.readings).sort(), ['battery', 'cpu', 'disk', 'gpu', 'memory', 'network', 'thermal'])
  assert.equal(s.readings.gpu, null)
  assert.equal(s.processes.byNet, null)
  assert.equal(s.limits.light.memoryFreePercent, 25)
  assert.equal(s.limits.stop.diskFreeGB, 5)
  assert.deepEqual(s.processes.byMemory[0], { name: 'node', count: 2, mb: 840, cpu: 70 })
  assert.deepEqual(s.processes.byCpu.map(p => p.name), ['node', 'Google Chrome Helper', 'zsh', 'npm'])
  assert.ok(!r.body.includes('secret') && !r.body.includes('/Users/'))
  assert.deepEqual(s.processes.leftovers, { spinningCount: 0, cores: 0, loopCount: 1, oldestS: 4000, longLived: [{ name: 'node', ageS: 90000, mb: 200 }] })
  assert.deepEqual(Object.keys(s.history).sort(), ['at', 'freeGB', 'loadPerCore', 'memoryFree'])
  assert.ok(s.history.at.length >= 1)
  assert.equal(s.history.loadPerCore.at(-1), 0.25)
  assert.equal(s.history.memoryFree.at(-1), 60)
  assert.deepEqual(s.headroom, { running: [], waiting: [], holders: [], leftBehind: [], timesScaled: 1 })
  assert.deepEqual(s.last, [])
  assert.deepEqual(s.kept, { count: 0, mb: 0, atLeast: false })
  assert.equal(s.limits.queue.pollSeconds, 5)
  assert.ok(Math.abs(s.now - Date.now()) < 60000)
  const again = JSON.parse((await get(view.port, '/api/state')).body)
  assert.equal(again.at, s.at)
  assert.equal(again.now, s.now)
  await new Promise(r => setTimeout(r, 20))
  writeFileSync(path.join(env.HEADROOM_STATE, 'wake'), '')
  const woken = JSON.parse((await get(view.port, '/api/state')).body)
  assert.ok(woken.now > s.now)
})

test('view: refuses a wrong Host, other methods and unknown paths', async () => {
  for (const host of ['evil.example:80', `evil.example:${view.port}`, `127.0.0.1:${view.port + 1}`, '127.0.0.1', '']) {
    const r = await get(view.port, '/api/state', { host })
    assert.equal(r.status, host ? 403 : 400, host || 'no Host')
    assert.ok(!r.body.includes('verdict'))
  }
  assert.equal((await get(view.port, '/', { host: `localhost:${view.port}` })).status, 200)
  for (const method of ['POST', 'PUT', 'DELETE', 'PATCH', 'HEAD', 'OPTIONS']) {
    const r = await get(view.port, '/api/state', { method })
    assert.equal(r.status, 405, method)
    assert.equal(r.headers.allow, 'GET')
  }
  for (const p of ['/x', '/api', '/api/state/x', '/index.html', '/../headroom.mjs', '/api/stop', '/api/app?key=node', '/api/icon?app=%2FSystem%2FApplications%2FCalculator.app']) assert.equal((await get(view.port, p)).status, 404, p)
})

test('view: the page is self-contained', async () => {
  const r = await get(view.port, '/')
  assert.equal(r.status, 200)
  assert.match(r.headers['content-type'], /^text\/html/)
  assert.equal(r.headers['content-security-policy'], "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; img-src data: 'self'; connect-src 'self'")
  assert.equal(r.headers['cache-control'], 'no-store')
  assert.match(r.body, /^<!doctype html>/i)
  assert.doesNotMatch(r.body, /https?:\/\//i)
  assert.doesNotMatch(r.body, /\b(src|href|action|srcset|poster|data)\s*=(?!\s*'\/api\/icon\?app=')/i)
  assert.doesNotMatch(r.body, /@import|url\(\s*["']?[a-z./]|<link|<img|<iframe|<object|<embed|<canvas|<use|<image|<foreignobject|xlink|xmlns/i)
  assert.match(r.body, /window\.headroomTour = /)
  assert.match(r.body, /window\.headroomWelcome = /)
  assert.match(r.body, /messageHandlers\.headroom\.postMessage\('welcomeDone'\)/)
  assert.match(r.body, /fetch\('\/api\/state'/)
  assert.equal(r.body, readFileSync(path.join(ROOT, 'lib/view.html'), 'utf8'))
})

test('view: listens on 127.0.0.1 only and says when the port is taken', async () => {
  process.env.HEADROOM_STATE = env.HEADROOM_STATE
  const { serve } = await import('../lib/view.mjs')
  const { loadLimits } = await import('../lib/limits.mjs')
  const { buildTypes } = await import('../lib/types.mjs')
  const write = process.stdout.write
  process.stdout.write = () => true
  const server = serve({ port: 0, stay: true, limits: loadLimits(), types: buildTypes() })
  await new Promise(r => server.once('listening', r))
  process.stdout.write = write
  assert.equal(server.address().address, '127.0.0.1')
  server.close()
  const taken = await new Promise(resolve => {
    const c = spawn(process.execPath, [HEADROOM, 'view', '--port', String(view.port)], { env, cwd: dir })
    let err = ''
    c.stderr.on('data', d => { err += d })
    c.on('exit', code => resolve({ code, err }))
  })
  assert.equal(taken.code, 1)
  assert.match(taken.err, new RegExp(`^headroom: port ${view.port} is taken`))
})

test('view: /api/state lists notes and marks instant failures in the last runs', async () => {
  const sync = args => spawnSync(process.execPath, [HEADROOM, ...args], { env: { ...env, PATH: `${path.dirname(process.execPath)}:${process.env.PATH}` }, cwd: dir, encoding: 'utf8' })
  assert.equal(sync(['note', 'folder mid-edit until 16:00', '--session', '92272bf7-x']).status, 0)
  assert.equal(sync(['run', '--quiet', '--', 'false']).status, 1)
  const v = await start()
  try {
    const s = JSON.parse((await get(v.port, '/api/state')).body)
    assert.equal(s.notes.length, 1)
    assert.deepEqual({ ...s.notes[0], ageS: 0, expiresInS: 0, createdAt: null, expiresAt: null },
      { id: 1, project: path.basename(dir), session: '92272bf7', text: 'folder mid-edit until 16:00', ageS: 0, expiresInS: 0, createdAt: null, expiresAt: null })
    assert.ok(s.notes[0].expiresInS > 14000)
    assert.equal(s.last[0].instantFail, true)
    assert.equal(s.today.runs, 1)
    assert.equal(s.today.failedFast, 1)
    assert.equal(s.last[0].label, null)
    const page = (await get(v.port, '/')).body
    assert.match(page, /<section id="notes" hidden><\/section>/)
    assert.match(page, /Note from /)
  } finally {
    v.child.kill()
  }
})

test('view: /api/state names the commands the agents run, and a reading prunes old files of gone sessions', async () => {
  const state = path.join(dir, 'named-state'), now = path.join(state, 'now')
  mkdirSync(now, { recursive: true })
  const T = Math.floor(Date.now() / 1000)
  writeFileSync(path.join(now, 'sess-a'), `${T - 3700} 1000 Too old to match\t:\n${T - 241} 1000 Run the \\"quoted\\" task\t:\n${T - 2001} 1001 Wait for the sweep\t:\n`)
  writeFileSync(path.join(now, 'sess-gone'), `${T - 200000} 424242 Gone\t:\n`)
  const old = T - 2 * 86400
  utimesSync(path.join(now, 'sess-gone'), old, old)
  const v = await start([], { HEADROOM_STATE: state })
  try {
    const s = JSON.parse((await get(v.port, '/api/state')).body)
    const a = s.agents.find(x => x.pid === 1000)
    assert.deepEqual(a.commands, [
      { name: 'Wait for the sweep', ageS: 2000, count: 1, mb: 20, cpu: 99, procs: [{ name: 'node', count: 1 }], headroom: null, agentId: null, loop: false },
      { name: 'Run the "quoted" task', ageS: 240, count: 3, mb: 470, cpu: 98, procs: [{ name: 'node', count: 2 }, { name: 'npm', count: 1 }], headroom: null, agentId: null, loop: false },
    ])
    assert.ok(!a.groups.some(g => g.name === 'npm'))
    assert.deepEqual(a.loops, { count: 2, shell: 'zsh', oldestS: 10800, mb: 4 })
    assert.equal(a.totals.procs, 12)
    assert.deepEqual(s.agents.filter(x => x.pid !== 1000).map(x => x.commands), [[], []])
    assert.ok(!existsSync(path.join(now, 'sess-gone')))
    assert.ok(existsSync(path.join(now, 'sess-a')))
    const page = (await get(v.port, '/')).body
    assert.match(page, /a\.commands \|\| \[\]/)
    assert.match(page, /qGroup\('run', 'running', 'Running'/)
  } finally {
    v.child.kill()
  }
})

test('view: stops by itself when nobody asks', async () => {
  const v = await start([], { HEADROOM_VIEW_IDLE_SECONDS: '1' })
  assert.equal((await get(v.port, '/')).status, 200)
  const t0 = Date.now()
  const code = await new Promise(r => v.child.on('exit', r))
  assert.equal(code, 0)
  assert.ok(Date.now() - t0 >= 900 && Date.now() - t0 < 5000)
  assert.match(v.out(), /headroom: view stopped after 1s without a request\n$/)
})

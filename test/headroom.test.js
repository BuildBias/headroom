import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawn, spawnSync } from 'node:child_process'
import { chmodSync, existsSync, mkdirSync, mkdtempSync, rmSync, writeFileSync, readFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { open } from '../lib/store.mjs'
import { treeUsage, parseTime, span } from '../lib/run.mjs'
import { HOOK_KEYWORDS } from '../lib/hook.mjs'
import { BIN } from './bin.mjs'
import { PREFIX_CASES, SEED_CASES } from './cases.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
const SLEEP = ms => ['node', '-e', `setTimeout(()=>{},${ms})`]
let dir, env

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
  dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-test-'))
  writeFileSync(path.join(dir, 'fake.json'), JSON.stringify({ readings: healthy }))
  mkdirSync(path.join(dir, 'vm'))
  env = {
    ...process.env, HEADROOM_CLAUDE_PROJECTS: path.join(dir, 'projects'), HEADROOM_STATE: path.join(dir, 'state'), HEADROOM_TMP_ROOT: path.join(dir, 'gtmp'), HEADROOM_QUIET: '', HEADROOM_NO_FETCH: '1', CLAUDE_CODE_SESSION_ID: '', HEADROOM_FAKE_READING: path.join(dir, 'fake.json'), HEADROOM_POLL_SECONDS: '0.3', HEADROOM_VM_DIR: path.join(dir, 'vm'),
    PATH: `${path.dirname(process.execPath)}:${process.env.PATH}`,
  }
})
after(() => rmSync(dir, { recursive: true, force: true }))

const headroom = (args, input) => spawnSync(process.execPath, [HEADROOM, ...args], { env, input, encoding: 'utf8', cwd: dir })
const headroomAsync = (args, extra = {}) => new Promise(resolve => {
  const c = spawn(process.execPath, [HEADROOM, ...args], { env: { ...env, ...extra }, cwd: dir })
  let err = ''
  c.stderr.on('data', d => { err += d })
  c.on('exit', code => resolve({ code, err }))
})
const ledger = () => {
  const db = open(env.HEADROOM_STATE)
  try { return db.prepare('SELECT * FROM ledger ORDER BY id').all() } finally { db.close() }
}
const HOOK = (command, cwd = '/tmp') => JSON.stringify({ tool_name: 'Bash', session_id: 'abc-123', cwd, tool_input: { command } })

test('ps time and process tree', () => {
  assert.equal(parseTime('0:01.50'), 1.5)
  assert.equal(parseTime('12:34.56'), 754.56)
  assert.equal(parseTime('1:02:03'), 3723)
  assert.equal(parseTime('2-00:00:01'), 172801)
  const ps = `  PID  PPID  PGID    RSS      TIME
    1     0     1   4096   9:00.00
  100     1   100  10240   0:02.00
  101   100   100  20480   0:01.00
  102   101   100  10240   0:00.50
  103   101   100   2048   0:00.25
  200     1   200  99999   5:00.00
  300     1   100  99999   5:00.00
`
  const seen = new Map(), members = new Map()
  assert.deepEqual(treeUsage(ps, 100, seen, members), { rssMB: 42, cpuS: 3.75 })
  const later = ps.replace(/\n  102.*\n/, '\n').replace('  103   101', '  103     1')
  assert.deepEqual(treeUsage(later, 100, seen, members), { rssMB: 32, cpuS: 3.75 })
  assert.deepEqual([...members.keys()].sort(), [100, 101, 103])
  const t = `  PID  PPID  PGID    RSS      TIME  ELAPSED COMM
  100     1   100  10240   0:02.00    00:10 node
  101   100   100  10240   0:02.00    00:08 sh
`
  const m = new Map()
  treeUsage(t, 100, new Map(), m, 1_000_000)
  assert.deepEqual([...m.entries()], [[100, 990_000], [101, 992_000]])
  const reused = `  PID  PPID  PGID    RSS      TIME  ELAPSED COMM
  101     1   555  10240   0:02.00    00:01 other
`
  assert.deepEqual(treeUsage(reused, null, new Map(), m, 1_004_000), { rssMB: 0, cpuS: 0 })
  assert.equal(m.size, 0)
  assert.equal(span(72), '1m12s')
  assert.equal(span(3), '3s')
})

test('run records a ledger row', async () => {
  const r = headroom(['run', '--label', 'nap', '--', ...SLEEP(1500)])
  assert.equal(r.status, 0, r.stderr)
  assert.match(r.stderr, /^headroom: other took \ds \(guess 2m00s(; Mac [\d.]+x overbooked)?\), peak \d+ MB, [\d.]+ cores, waited \ds\nheadroom: disk peak \d+ MB \(whole Mac\), left nothing in temp \(removed\), folder (grew|shrank) [\d.]+ (MB|GB)\n(headroom: attention: [^\n]+\n)?$/)
  const row = ledger().at(-1)
  assert.equal(row.tmp_state, 'removed')
  assert.equal(row.swap_grew_mb, 0)
  assert.equal(row.left_alive, 0)
  assert.ok(row.load_start >= 0 && row.load_avg >= 0 && row.cores_used >= 0)
  assert.equal(row.est_basis, 'guess')
  assert.equal(row.type, 'other')
  assert.equal(row.label, 'nap')
  assert.equal(row.status, 'done')
  assert.equal(row.exit_code, 0)
  assert.ok(row.duration_s >= 1, String(row.duration_s))
  assert.equal(row.cmd, `node -e setTimeout(()=>{},1500)`)
  assert.equal(row.project, path.basename(dir))
  assert.match(readFileSync(path.join(env.HEADROOM_STATE, 'last.txt'), 'utf8'), /^\d{4}-\d\d-\d\dT\S+Z go\n$/)
})

test('run passes a failure through and records it', () => {
  const r = headroom(['run', '--', 'false'])
  assert.equal(r.status, 1)
  const row = ledger().at(-1)
  assert.equal(row.exit_code, 1)
  assert.equal(headroom(['ledger', '--json']).stdout.includes('"failures": 1'), true)
})

test('two heavy jobs that fit run side by side when the config lifts the cap', async () => {
  const config = path.join(dir, 'open.json')
  writeFileSync(config, JSON.stringify({ queue: { maxHeavy: null, maxLight: null } }))
  const [a, b] = await Promise.all([
    headroomAsync(['run', '--type', 'test-suite', '--', ...SLEEP(2000)], { HEADROOM_CONFIG: config }),
    headroomAsync(['run', '--type', 'test-suite', '--', ...SLEEP(2000)], { HEADROOM_CONFIG: config }),
  ])
  assert.equal(a.code, 0, a.err)
  assert.equal(b.code, 0, b.err)
  assert.doesNotMatch(a.err + b.err, /headroom: waiting/)
  const [x, y] = ledger().filter(r => r.type === 'test-suite')
  assert.ok(Date.parse(y.started_at) < Date.parse(x.started_at) + x.duration_s * 1000, `${x.started_at} ${x.duration_s} ${y.started_at}`)
  assert.ok(x.waited_s < 1 && y.waited_s < 1)
})

test('max wait gives up with 75 and runs nothing', () => {
  const db = open(env.HEADROOM_STATE)
  const now = Date.now()
  db.prepare("INSERT INTO jobs (state, type, heavy, project, session, pid, arrived_at, started_at, heartbeat) VALUES ('running', 'rust-build', 1, 'Other', 'abcdef123456', ?, ?, ?, ?)").run(process.pid, now, now, now)
  db.close()
  try {
    const r = headroom(['run', '--type', 'bench', '--max-wait', '1', '--', 'touch', path.join(dir, 'ran')])
    assert.equal(r.status, 75)
    assert.match(r.stderr, /gave up after 1s \(--max-wait 1\) without running the command, behind other Headroom jobs: running rust-build in Other \(session abcdef12, about \S+ left\): 1 heavy job running, a bench runs alone; exit 75/)
    assert.equal(spawnSync('ls', [path.join(dir, 'ran')]).status, 1)
    const board = JSON.parse(headroom(['board', '--json']).stdout)
    assert.equal(board.waiting.length, 0)
    assert.equal(board.running.length, 1)
    const room = JSON.parse(headroom(['room', '--json']).stdout).types
    assert.deepEqual(room.find(t => t.type === 'bench'), { ...room.find(t => t.type === 'bench'), more: 0, why: '1 heavy job running, a bench runs alone' })
    assert.equal(room.find(t => t.type === 'test-file').more, 2)
    assert.equal(room.find(t => t.type === 'test-file').why, null)
    const plan = JSON.parse(headroom(['plan', '--json', '--', 'cargo', 'build']).stdout)
    assert.equal(plan.type, 'rust-build')
    assert.equal(plan.admitNow, false)
  } finally {
    const db2 = open(env.HEADROOM_STATE)
    db2.exec('DELETE FROM jobs')
    db2.close()
  }
})

test('jobs of dead processes are cleaned up, lost runs recorded', () => {
  const dead = spawnSync('true').pid
  const db = open(env.HEADROOM_STATE)
  const now = Date.now()
  db.prepare("INSERT INTO jobs (state, type, heavy, pid, arrived_at, heartbeat) VALUES ('waiting', 'test-suite', 1, ?, ?, ?)").run(dead, now, now)
  db.prepare("INSERT INTO jobs (state, type, heavy, pid, child_pid, arrived_at, started_at, heartbeat, peak_mb) VALUES ('running', 'xcode', 1, ?, ?, ?, ?, ?, 321)").run(dead, dead, now - 5000, now - 4000, now - 2000)
  db.close()
  const board = JSON.parse(headroom(['board', '--json']).stdout)
  assert.deepEqual([board.running, board.waiting], [[], []])
  const lost = ledger().at(-1)
  assert.equal(lost.type, 'xcode')
  assert.equal(lost.status, 'lost')
  assert.equal(lost.peak_mb, 321)
})

test('hook denies a heavy command with a headroom run line', () => {
  const r = headroom(['hook'], HOOK('cd . && npm test 2>&1 | tail -5', dir))
  assert.equal(r.status, 0)
  const out = JSON.parse(r.stdout)
  assert.equal(out.hookSpecificOutput.hookEventName, 'PreToolUse')
  assert.equal(out.hookSpecificOutput.permissionDecision, 'deny')
  const reason = out.hookSpecificOutput.permissionDecisionReason
  assert.ok(reason.includes(`cd . && node "${HEADROOM}" run --session abc-123 -- npm test 2>&1 | tail -5`), reason)
  assert.match(reason, /heavy test-suite/)
  assert.match(reason, /\(about \d+s[^;]* and \d+ MB; estimate: 2 runs, \d+s to \d+s[^)]*\)/)
  const elsewhere = JSON.parse(headroom(['hook'], HOOK('cd code && npm test', dir)).stdout).hookSpecificOutput.permissionDecisionReason
  assert.match(elsewhere, /\(about 10m00s and 1.5 GB; estimate: guess \(no runs in code yet; 2 runs elsewhere\)\)/)
  const plan = JSON.parse(spawnSync(process.execPath, [HEADROOM, 'plan', '--json', '--', 'npm', 'test'], { env, encoding: 'utf8', cwd: os.tmpdir() }).stdout)
  assert.equal(plan.estimate.basis, `guess (no runs in ${path.basename(os.tmpdir())} yet; 2 runs elsewhere)`)
  assert.equal(reason.split('\n').at(-1), 'You decide: add --force after "run" to start now regardless (not possible while the Mac says stop).')
  assert.ok(reason.includes('Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last).'))
  assert.ok(reason.split('\n').length <= 7)
})

test('hook is silent for light commands, unknown commands and garbage', () => {
  for (const input of [HOOK('node --test test/a.test.js'), HOOK('ls -la'), 'not json at all', '', '{"tool_input":{}}', '[]']) {
    const r = headroom(['hook'], input)
    assert.equal(r.status, 0, input)
    assert.equal(r.stdout, '', input)
  }
})

const NAMED = (command, description, session) => JSON.stringify({ tool_name: 'Bash', session_id: session, cwd: dir, tool_input: { command, description } })

test('task names: a deny remembers the description and the next headroom run uses it as its label', () => {
  const config = path.join(dir, 'nap.json')
  writeFileSync(config, JSON.stringify({ types: { nap: { heavy: true, match: ['^sleep(?=\\s|$)'] } } }))
  const hook = input => spawnSync(process.execPath, [HEADROOM, 'hook'], { timeout: 120000, env: { ...env, HEADROOM_CONFIG: config }, input, encoding: 'utf8', cwd: dir })
  const name = 'Run the paced upload ladder (1, 5, 20 people)'
  const out = JSON.parse(hook(NAMED('sleep 0.2 2>&1 | tail -1', name, 'sess-1')).stdout).hookSpecificOutput
  assert.equal(out.permissionDecision, 'deny')
  assert.ok(out.permissionDecisionReason.includes('run --session sess-1 -- sleep 0.2 2>&1 | tail -1'))
  const label = () => ledger().at(-1).label
  assert.equal(headroom(['run', '--quiet', '--session', 'sess-1', '--', 'sleep', '0.2']).status, 0)
  assert.equal(label(), name)
  assert.match(headroom(['last', '1']).stdout, new RegExp(`^#\\d+ ${name.replace(/[()]/g, '\\$&')} {2}other {2}`))
  assert.equal(headroom(['run', '--quiet', '--session', 'sess-1', '--label', 'mine', '--', 'sleep', '0.2']).status, 0)
  assert.equal(label(), 'mine')
  assert.equal(headroom(['run', '--quiet', '--session', 'sess-other', '--', 'sleep', '0.2']).status, 0)
  assert.equal(label(), null)
  const db = open(env.HEADROOM_STATE)
  db.prepare('UPDATE hints SET at = at - 31 * 60000').run()
  db.close()
  assert.equal(headroom(['run', '--quiet', '--session', 'sess-1', '--', 'sleep', '0.2']).status, 0)
  assert.equal(label(), null)
  assert.equal(hook(NAMED(`cd . && node "${HEADROOM}" run --quiet -- sleep 0.3 > /dev/null`, 'Newer\nname', 'sess-2')).stdout, '')
  assert.equal(hook(NAMED(`node "${HEADROOM}" run --label x -- sleep 0.4`, 'Ignored', 'sess-2')).stdout, '')
  assert.equal(headroom(['run', '--quiet', '--session', 'sess-2', '--', 'sleep', '0.3']).status, 0)
  assert.equal(label(), 'Newer name')
  const db2 = open(env.HEADROOM_STATE)
  assert.equal(db2.prepare("SELECT COUNT(*) AS n FROM hints WHERE description = 'Ignored'").get().n, 0)
  db2.close()
})

test('task names: one line, control characters stripped, cut to 80 characters', async () => {
  const { cleanName } = await import('../lib/hints.mjs')
  assert.equal(cleanName('Build\n\tthe\u0007 app‮  now '), 'Build the app now')
  const long = cleanName('x'.repeat(200))
  assert.equal([...long].length, 80)
  assert.ok(long.endsWith('…'))
  assert.equal(cleanName('   '), null)
  assert.equal(cleanName(42), null)
})

test('task names: a failed hint write leaves the hook answer unchanged', () => {
  const config = path.join(dir, 'nap.json')
  const hook = input => spawnSync(process.execPath, [HEADROOM, 'hook'], { timeout: 120000, env: { ...env, HEADROOM_CONFIG: config }, input, encoding: 'utf8', cwd: dir })
  const plain = s => s.replace(/\d+/g, 'N')
  const before = hook(NAMED('sleep 0.5', 'A name', 'sess-3'))
  const db = open(env.HEADROOM_STATE)
  db.exec("CREATE TRIGGER hints_fail BEFORE INSERT ON hints BEGIN SELECT RAISE(ABORT, 'refused'); END")
  db.close()
  try {
    const after = hook(NAMED('sleep 0.5', 'Another name', 'sess-4'))
    assert.equal(after.status, 0)
    assert.equal(after.stderr, '')
    assert.equal(plain(after.stdout).replace('sess-N', 'S'), plain(before.stdout).replace('sess-N', 'S'))
    assert.equal(JSON.parse(after.stdout).hookSpecificOutput.permissionDecision, 'deny')
  } finally {
    const d = open(env.HEADROOM_STATE)
    assert.equal(d.prepare("SELECT COUNT(*) AS n FROM hints WHERE session = 'sess-4'").get().n, 0)
    d.exec('DROP TRIGGER hints_fail')
    d.close()
  }
})

test('pretool.sh without the program wakes Node for a headroom.mjs run line', () => {
  const marker = path.join(dir, 'marker-run'), fake = path.join(dir, 'fake-node-run.sh')
  writeFileSync(fake, `#!/bin/sh\necho x >> "${marker}"\n`)
  chmodSync(fake, 0o755)
  const reached = input => {
    rmSync(marker, { force: true })
    spawnSync('sh', [path.join(ROOT, 'hooks/pretool.sh')], { timeout: 120000, input, env: { ...env, HEADROOM_NODE: fake } })
    return existsSync(marker)
  }
  assert.equal(reached(NAMED('node headroom.mjs run -- npm test', 'Run the tests', 's')), true)
  assert.equal(reached(NAMED('node headroom.mjs run -- make', 'Build', 's')), true)
  assert.equal(reached(NAMED('node headroom.mjs board', 'Show the board', 's')), false)
  assert.equal(reached(NAMED('ls -la', 'List files', 's')), false)
})

test('pretool.sh is silent for ordinary commands and passes heavy ones on', () => {
  const sh = input => spawnSync('sh', [path.join(ROOT, 'hooks/pretool.sh')], { timeout: 120000, input, encoding: 'utf8', env: { ...env, HEADROOM_NODE: process.execPath } })
  for (const c of ['ls -la', 'git status', 'node headroom.mjs run -- npm test']) {
    const r = sh(HOOK(c))
    assert.deepEqual([r.status, r.stdout], [0, ''], c)
  }
  const r = sh(HOOK('cargo build'))
  assert.equal(r.status, 0)
  assert.equal(JSON.parse(r.stdout).hookSpecificOutput.permissionDecision, 'deny')
  const broken = spawnSync('sh', [path.join(ROOT, 'hooks/pretool.sh')], { timeout: 120000, input: HOOK('cargo build'), encoding: 'utf8', env: { ...env, HEADROOM_NODE: '/nonexistent/node' } })
  assert.deepEqual([broken.status, broken.stdout], [0, ''])
})

for (const [how, by] of Object.entries({ 'the program': { HEADROOM_NODE: '', HEADROOM_BIN: BIN }, 'the program missing': { HEADROOM_NODE: process.execPath } })) test(`session-start.sh prints a few lines and the last verdict, ${how}`, () => {
  const r = spawnSync('sh', [path.join(ROOT, 'hooks/session-start.sh')], { timeout: 120000, encoding: 'utf8', env: { ...env, ...by } })
  assert.equal(r.status, 0)
  const lines = r.stdout.trim().split('\n')
  assert.ok(lines.length <= 7)
  assert.ok(lines.includes('Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last).'))
  assert.match(lines.at(-2), /^Last reading: \S+ go$/)
  assert.match(lines.at(-1), /^Warn other agents about a broken folder or a long job: /)
  const none = spawnSync('sh', [path.join(ROOT, 'hooks/session-start.sh')], { timeout: 120000, encoding: 'utf8', env: { ...env, ...by, HEADROOM_STATE: path.join(dir, 'missing') } })
  assert.equal(none.status, 0)
  assert.doesNotMatch(none.stdout, /Last reading/)
})

test('install --print writes nothing and prints both settings', () => {
  const r = headroom(['install', '--print'])
  assert.equal(r.status, 0)
  assert.match(r.stdout, /"matcher": "Bash"/)
  assert.match(r.stdout, /"matcher": "\^Bash\$"/)
  assert.ok(r.stdout.includes(`sh \\"${path.join(ROOT, 'hooks/pretool.sh')}\\"`))
  assert.equal(headroom(['install']).status, 2)
})

const PRETOOL = path.join(ROOT, 'hooks/pretool.sh')
const WRITE = (file, bytes) => ['node', '-e', `require('fs').writeFileSync(${file}, Buffer.alloc(${bytes}))`]

test('pretool.sh starts Node for every command a type can match, and not for ordinary ones', () => {
  const marker = path.join(dir, 'marker'), fake = path.join(dir, 'fake-node.sh')
  writeFileSync(fake, `#!/bin/sh\necho x >> "${marker}"\n`)
  chmodSync(fake, 0o755)
  const reached = c => {
    rmSync(marker, { force: true })
    spawnSync('sh', [PRETOOL], { timeout: 120000, input: HOOK(c), env: { ...env, HEADROOM_NODE: fake } })
    return existsSync(marker)
  }
  for (const cmds of Object.values(SEED_CASES)) for (const c of cmds) assert.ok(reached(c), c)
  for (const [c] of PREFIX_CASES) assert.ok(reached(c), c)
  for (const c of ['cat test/a.test.js', "git commit -m 'fix test'", 'ls test/', 'brew install x']) assert.equal(reached(c), false, c)
  const line = readFileSync(PRETOOL, 'utf8').split('\n').find(l => l.includes('cargo'))
  assert.deepEqual(line.trim().replace(/\) ;;$/, '').split('|').map(p => p.replace(/^\*"?|"?\*$/g, '')), HOOK_KEYWORDS)
})

test('own temp folder: short path, kept when not empty, removed by a later run after tmpKeepHours, removed at once when empty', () => {
  const r = headroom(['run', '--', ...WRITE("require('os').tmpdir()+'/x.bin'", 2e6)])
  assert.equal(r.status, 0, r.stderr)
  const row = ledger().at(-1)
  assert.deepEqual([row.tmp_left_mb, row.tmp_files, row.tmp_at_least, row.tmp_state], [2, 1, 0, 'kept'])
  assert.equal(path.dirname(row.tmp_path), env.HEADROOM_TMP_ROOT)
  assert.match(path.basename(row.tmp_path), /^j\d+-[0-9a-z]{1,3}$/)
  assert.ok(r.stderr.includes(`left 2 MB in 1 temp file, kept 24h at ${row.tmp_path},`), r.stderr)
  assert.doesNotMatch(r.stderr, /attention/)
  assert.ok(existsSync(path.join(row.tmp_path, 'x.bin')))
  const kept = JSON.parse(headroom(['residue', '--json']).stdout).kept.find(f => f.path === row.tmp_path)
  assert.ok(kept.removeInS > 86000 && kept.inUse === null, JSON.stringify(kept))
  assert.match(headroom(['residue']).stdout, /removed by a Headroom run in about 24h/)
  const db = open(env.HEADROOM_STATE)
  db.prepare('UPDATE ledger SET ended_at = ? WHERE id = ?').run(new Date(Date.now() - 25 * 3600e3).toISOString(), row.id)
  db.close()
  assert.equal(headroom(['run', '--', 'true']).status, 0)
  assert.equal(existsSync(row.tmp_path), false)
  const empty = ledger().at(-1)
  assert.equal(empty.tmp_state, 'removed')
  assert.equal(existsSync(empty.tmp_path), false)
  headroom(['run', '--no-own-tmp', '--', 'true'])
  assert.equal(ledger().at(-1).tmp_state, null)
})

test('--keep-tmp keeps the folder, residue lists it, --clean-headroom-tmp removes it', () => {
  const r = headroom(['run', '--keep-tmp', '--', ...WRITE("require('os').tmpdir()+'/x.bin'", 1e6)])
  assert.equal(r.status, 0, r.stderr)
  const row = ledger().at(-1)
  assert.equal(row.tmp_state, 'kept (--keep-tmp)')
  assert.ok(existsSync(row.tmp_path))
  assert.ok(r.stderr.includes(`left 1 MB in 1 temp file, kept (--keep-tmp) at ${row.tmp_path}`), r.stderr)
  assert.match(r.stderr, /headroom: attention: temp folder kept on disk: /)
  const tmp = path.join(dir, 'systmp')
  mkdirSync(tmp, { recursive: true })
  const residue = args => spawnSync(process.execPath, [HEADROOM, 'residue', ...args], { env: { ...env, TMPDIR: tmp }, encoding: 'utf8', cwd: dir })
  const res = JSON.parse(residue(['--json']).stdout)
  const kept = res.kept.find(f => f.path === row.tmp_path)
  assert.deepEqual([kept.mb, kept.files, kept.inUse, kept.job.id], [1, 1, null, row.id])
  assert.ok(res.byType.some(t => t.type === 'other' && t.measuredRuns >= 2), JSON.stringify(res.byType))
  assert.equal(res.tmp.dir, tmp)
  assert.match(residue([]).stdout, /^Headroom temp folders on disk/)
  const c = residue(['--clean-headroom-tmp'])
  assert.equal(c.stdout.trim(), `removed ${row.tmp_path} (1 MB, 1 files)`)
  assert.equal(existsSync(row.tmp_path), false)
})

test('growth of the working folder', () => {
  const cwd = path.join(dir, 'work')
  mkdirSync(cwd)
  const r = spawnSync(process.execPath, [HEADROOM, 'run', '--', ...WRITE("'y.bin'", 1e6)], { env, cwd, encoding: 'utf8' })
  assert.equal(r.status, 0, r.stderr)
  const row = ledger().at(-1)
  assert.ok(row.cwd_grew_mb >= 0.9 && row.cwd_grew_mb <= 1.2, String(row.cwd_grew_mb))
  assert.match(r.stderr, /folder grew 1 MB/)
  const m = JSON.parse(row.measure_ms)
  assert.ok(m.duBefore >= 0 && m.duAfter >= 0 && m.walk >= 0)
})

test('one successful run is enough for a measured estimate; last shows runs newest first', () => {
  assert.equal(headroom(['run', '--type', 'bench', '--', 'true']).status, 0)
  const plan = JSON.parse(headroom(['plan', '--json', '--', 'npm', 'run', 'bench']).stdout)
  assert.equal(plan.estimate.source, 'measured')
  assert.match(plan.estimate.basis, /^1 run/)
  assert.ok(plan.effect.risks.includes('estimate is from 1 run'), plan.effect.risks.join('; '))
  assert.equal(plan.effect.disk.freeGBNow, 50)
  assert.equal(plan.hookSees, true)
  const last = JSON.parse(headroom(['last', '2', '--json']).stdout)
  assert.equal(last.length, 2)
  assert.equal(last[0].type, 'bench')
  assert.ok(last[0].id > last[1].id)
  assert.equal(JSON.parse(headroom(['last', '--type', 'bench', '--json']).stdout).length, 1)
  assert.match(headroom(['last', '1']).stdout, /^#\d+ bench /)
  assert.match(headroom(['ledger']).stdout, /^type +project +runs failed lost +median +range/)
  const ledgerRows = JSON.parse(headroom(['ledger', '--json']).stdout)
  assert.ok(ledgerRows.some(r => r.type === 'bench' && r.project === path.basename(dir) && r.estimate.startsWith('1 run')), JSON.stringify(ledgerRows))
  assert.ok(ledgerRows.some(r => r.type === 'other' && r.project === 'work' && r.runs === 1), JSON.stringify(ledgerRows))
})

test('board marks quiet and overdue jobs and lists processes left behind', () => {
  const db = open(env.HEADROOM_STATE)
  const now = Date.now()
  db.prepare("INSERT INTO jobs (state, type, heavy, project, pid, arrived_at, started_at, heartbeat, quiet_s) VALUES ('running', 'test-suite', 1, ?, ?, ?, ?, ?, 180)").run(path.basename(dir), process.pid, now - 7200e3, now - 7200e3, now)
  db.prepare("INSERT INTO ledger (type, status, exit_code, ended_at, left_alive, left_procs) VALUES ('xcode', 'done', 0, ?, 1, ?)").run(new Date().toISOString(), JSON.stringify([{ pid: process.pid, name: 'node' }]))
  db.close()
  const b = JSON.parse(headroom(['board', '--json']).stdout)
  assert.equal(b.running[0].quietSeconds, 180)
  assert.equal(b.running[0].overdue, true)
  assert.equal(b.leftBehind[0].procs[0].pid, process.pid)
  const text = headroom(['board']).stdout
  assert.equal(b.running[0].standing, 'stalled')
  assert.match(text, /2h00m elapsed, stalled 3m, slot freed\n/)
  assert.match(text, new RegExp(`left +behind by #\\d+ xcode .*still running: node \\(pid ${process.pid}\\)`))
  const db2 = open(env.HEADROOM_STATE)
  db2.exec('DELETE FROM jobs')
  db2.close()
})

test('stdout is the command\'s alone; --quiet and HEADROOM_QUIET=1 drop the report lines', () => {
  const PRINT = ['node', '-e', "console.log('x')"]
  const r = headroom(['run', '--', ...PRINT])
  assert.deepEqual([r.status, r.stdout], [0, 'x\n'])
  assert.match(r.stderr, /^headroom: other took /)
  const q = headroom(['run', '--quiet', '--', ...PRINT])
  assert.deepEqual([q.status, q.stdout, q.stderr], [0, 'x\n', ''])
  const e = spawnSync(process.execPath, [HEADROOM, 'run', '--', ...PRINT], { env: { ...env, HEADROOM_QUIET: '1' }, encoding: 'utf8', cwd: dir })
  assert.deepEqual([e.status, e.stdout, e.stderr], [0, 'x\n', ''])
  const f = headroom(['run', '--quiet', '--', 'false'])
  assert.deepEqual([f.status, f.stdout, f.stderr], [1, '', ''])
})

test('fail open: an unusable state folder still runs the command with its output and exit code', () => {
  writeFileSync(path.join(dir, 'afile'), 'x')
  const bad = { ...env, HEADROOM_STATE: path.join(dir, 'afile', 'state') }
  for (const extra of [[], ['--quiet']]) {
    const r = spawnSync(process.execPath, [HEADROOM, 'run', ...extra, '--', 'node', '-e', "console.log('out'); process.exit(3)"], { env: bad, encoding: 'utf8', cwd: dir })
    assert.equal(r.status, 3, r.stderr)
    assert.equal(r.stdout, 'out\n')
    assert.match(r.stderr, /^headroom: not measuring this run \(Headroom's state database could not be opened: ENOTDIR[^\n]*\); running the command anyway\n$/)
  }
  const missing = spawnSync(process.execPath, [HEADROOM, 'run', '--', 'no-such-command-headroom'], { env: bad, encoding: 'utf8', cwd: dir })
  assert.equal(missing.status, 127)
})

test('fail open: a job row deleted while waiting runs the command', async () => {
  const db = open(env.HEADROOM_STATE)
  const now = Date.now()
  const blocker = Number(db.prepare("INSERT INTO jobs (state, type, heavy, pid, arrived_at, started_at, heartbeat) VALUES ('running', 'rust-build', 1, ?, ?, ?, ?)").run(process.pid, now, now, now).lastInsertRowid)
  const run = headroomAsync(['run', '--type', 'bench', '--', 'node', '-e', 'process.exit(4)'])
  let gone = 0
  for (let i = 0; i < 100 && !gone; i++) {
    await new Promise(r => setTimeout(r, 100))
    gone = Number(db.prepare("DELETE FROM jobs WHERE state = 'waiting' AND type = 'bench'").run().changes)
  }
  assert.equal(gone, 1)
  const r = await run
  db.prepare('DELETE FROM jobs WHERE id = ?').run(blocker)
  db.close()
  assert.equal(r.code, 4, r.err)
  assert.match(r.err, /headroom: not measuring this run \(its place in the queue disappeared, removed by another Headroom process\); running the command anyway\n$/)
})

test('SIGTERM to headroom run stops the command too, records the run and exits 143', async () => {
  const c = spawn(process.execPath, [HEADROOM, 'run', '--', ...SLEEP(30000)], { env, cwd: dir })
  let err = ''
  c.stderr.on('data', d => { err += d })
  const done = new Promise(resolve => c.on('exit', (code, signal) => resolve({ code, signal })))
  const db = open(env.HEADROOM_STATE)
  let child = null
  for (let i = 0; i < 100 && !child; i++) {
    await new Promise(r => setTimeout(r, 100))
    child = db.prepare('SELECT child_pid FROM jobs WHERE pid = ? AND child_pid IS NOT NULL').get(c.pid)?.child_pid ?? null
  }
  db.close()
  assert.ok(child, 'command started')
  const t0 = Date.now()
  c.kill('SIGTERM')
  const r = await done
  assert.ok(Date.now() - t0 < 5000, `${Date.now() - t0} ms`)
  assert.equal(r.code, 143, err)
  let gone = false
  try { process.kill(child, 0) } catch { gone = true }
  assert.ok(gone, 'command process gone')
  assert.match(err, /^headroom: stopped by SIGTERM sent to headroom run \(for example a command timeout\); the command was stopped too\n/)
  const row = ledger().at(-1)
  assert.deepEqual([row.status, row.exit_code, row.signal, row.stopped_by, row.left_alive], ['done', 143, 'SIGTERM', 'SIGTERM', 0])
})

test('incident 944: a job stuck while Headroom jobs run says so, names who holds memory and its options, even with --quiet', () => {
  const sub = path.join(dir, 'stuck')
  mkdirSync(path.join(sub, 'state', 'sessions'), { recursive: true })
  writeFileSync(path.join(sub, 'state', 'sessions', 'abc12345-0000'), '4242\t/nowhere/abc12345-0000.jsonl\t/tmp/ios\n')
  const rows = [
    { pid: 4242, ppid: 1, ageS: 600, cpuS: 10, pcpu: 5, rssMB: 600, name: 'claude' },
    { pid: 4250, ppid: 4242, ageS: 300, cpuS: 10, pcpu: 5, rssMB: 500, name: 'node' },
  ]
  const memory = [{ name: 'Simulator', count: 1, mb: 1400, cpu: 5 }, { name: 'node', count: 3, mb: 700, cpu: 9 }, { name: 'claude', count: 1, mb: 600, cpu: 5 }]
  const fake = { ...healthy, memory: { ...healthy.memory, freePercent: 30, availableMB: 2622, pressureLevel: 2 }, processes: { ...healthy.processes, groups: { memory, cpu: [] } }, agentProcs: rows }
  writeFileSync(path.join(sub, 'fake.json'), JSON.stringify({ readings: fake }))
  const hold = open(path.join(sub, 'state'))
  hold.prepare("INSERT INTO jobs (state, type, heavy, label, project, pid, arrived_at, started_at, heartbeat, foot_mb) VALUES ('running', 'other', 0, 'holder', 'p', ?, ?, ?, ?, 0)").run(process.pid, Date.now(), Date.now(), Date.now())
  hold.close()
  const r = spawnSync(process.execPath, [HEADROOM, 'run', '--quiet', '--type', 'xcode', '--max-wait', '1', '--', 'true'],
    { env: { ...env, HEADROOM_STATE: path.join(sub, 'state'), HEADROOM_FAKE_READING: path.join(sub, 'fake.json') }, encoding: 'utf8', cwd: dir })
  assert.equal(r.status, 75, r.stderr)
  const lines = r.stderr.split('\n')
  assert.match(lines[0], /^headroom: stuck: needs 3\.0 GB \(guess[^)]*\), room 1\.2 GB even after Headroom jobs end$/)
  assert.equal(lines[1], 'headroom: held by: Simulator 1.4 GB, claude 600 MB (session abc12345), node 500 MB (session abc12345)')
  assert.equal(lines[2], 'headroom: options: stop this, rerun with --force after "run"; use fewer workers; stop your own leftovers')
  assert.match(lines[3], /^headroom: gave up after .* stuck, too big even after Headroom jobs end: stuck: needs 3000 MB/)
  const db = open(path.join(sub, 'state'))
  try {
    assert.deepEqual({ ...db.prepare('SELECT free_pct, swap_mb, pressure FROM memhist ORDER BY at DESC').get() }, { free_pct: 30, swap_mb: 100, pressure: 2 })
    assert.equal(db.prepare('SELECT COUNT(*) AS n FROM shadow').get().n, 0)
  } finally { db.close() }
})

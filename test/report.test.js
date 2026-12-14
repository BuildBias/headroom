import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, mkdirSync, rmSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { defaults } from '../lib/limits.mjs'
import { diskEffect, endLines, lastText, overdueOf, overdueText, warnings } from '../lib/report.mjs'
import { quietFor, swapMB, walk } from '../lib/measure.mjs'
import { agentProcs, agents, leftovers, parseClock, parseProcs, procsText } from '../lib/procs.mjs'
import { stillAlive } from '../lib/run.mjs'
import { AGENT_JOBS, AGENT_PS } from './cases.mjs'

const ROW = {
  type: 'test-suite', durationS: 370, estMinutes: 4, estBasis: '3 runs, 3m50s to 4m20s', loadAvg: 3, peakMB: 1400, estMemMB: 1200, coresUsed: 4.2,
  waitedS: 12, exitCode: 1, signal: null, diskPeakMB: 850, diskPeakSwapMB: 300, tmpLeftMB: 310, tmpFiles: 12, tmpAtLeast: false, tmpState: 'removed',
  tmpPath: '/s/tmp/job-1', cwdGrewMB: 12, watchGrew: { bench: null }, quietMaxS: 0, leftProcs: null,
}

test('end-of-run lines from a fixture row', () => {
  const lines = endLines(ROW, { freeGB: 40, limits: defaults })
  assert.deepEqual(lines, [
    'headroom: test-suite took 6m10s (usual 4m00s; Mac 3.0x overbooked), peak 1.4 GB, 4.2 cores, waited 12s, exit 1',
    'headroom: disk peak 850 MB (whole Mac; 300 MB of it swap growth), left 310 MB in 12 temp files (removed), folder grew 12 MB, bench not measured (folder too large to size quickly)',
    'headroom: attention: peak memory 1.4 GB above the 1.2 GB estimate',
  ])
  const calm = endLines({ ...ROW, exitCode: 0, loadAvg: 0.5, peakMB: 100, tmpFiles: 0, tmpLeftMB: 0, watchGrew: null, cwdGrewMB: -3, diskPeakSwapMB: 0 }, { freeGB: 40, limits: defaults })
  assert.deepEqual(calm, [
    'headroom: test-suite took 6m10s (usual 4m00s), peak 100 MB, 4.2 cores, waited 12s',
    'headroom: disk peak 850 MB (whole Mac), left nothing in temp (removed), folder shrank 3 MB',
  ])
  for (const l of lines) assert.match(l, /^headroom: /)
  const bad = endLines({
    ...ROW, durationS: 3000, signal: 'SIGKILL', exitCode: 137, quietMaxS: 200, tmpState: 'kept, still in use', tmpAtLeast: true,
    leftProcs: [{ pid: 123, name: 'node' }, { pid: 456, name: 'sleep' }],
  }, { freeGB: 4.2, limits: defaults })
  assert.equal(bad.length, 3)
  assert.match(bad[0], /exit 137 \(SIGKILL\)$/)
  assert.match(bad[1], /left at least 310 MB in 12 temp files, kept while its processes run and 24h after, at \/s\/tmp\/job-1,/)
  assert.equal(bad[2], 'headroom: attention: free disk now 4.2 GB, under the 5 GB stop limit; ran 4x longer than usual (50m, usual 12m): it may be stuck in a loop; '
    + 'peak memory 1.4 GB above the 1.2 GB estimate; looked stalled for 3m; this command left 2 processes running: node (pid 123), sleep (pid 456) (Headroom leaves them alone; headroom board lists them); '
    + 'temp folder kept on disk: /s/tmp/job-1 (headroom residue --clean-headroom-tmp removes it once nothing uses it); ended by signal SIGKILL, not sent by Headroom')
  const kept = endLines({ ...ROW, exitCode: 0, tmpState: 'kept', tmpFiles: 1, tmpLeftMB: 3, tmpPath: '/t/headroom/j7-abc' }, { freeGB: 40, limits: defaults })
  assert.match(kept[1], /, left 3 MB in 1 temp file, kept 24h at \/t\/headroom\/j7-abc,/)
  assert.doesNotMatch(kept.join('\n'), /temp folder kept/)
  assert.match(warnings({ ...ROW, signal: 'SIGTERM', stoppedBy: 'SIGTERM' }, { limits: defaults }).at(-1), /^ended by signal SIGTERM after SIGTERM reached headroom run$/)
  assert.deepEqual(warnings({ ...ROW, durationS: 600, loadAvg: 1, peakMB: 1 }, { freeGB: 12, limits: defaults }), ['free disk now 12 GB, under the 15 GB light limit', 'took 2.5x its usual time'])
  assert.deepEqual(warnings({ ...ROW, durationS: 600, loadAvg: 1, peakMB: 1, estBasis: 'guess' }, { freeGB: 40, limits: defaults }), [])
  assert.match(lastText([{ ...ROW, id: 7, status: 'done', project: 'Headroom', endedAt: '2026-12-09T10:00:00.000Z', measureMs: { duBefore: 40, duAfter: 50, walk: 1 } }]), /^#7 test-suite {2}Headroom/)
})

test('stall: under 1 CPU second over the window', () => {
  const s = [{ t: 0, cpuS: 0 }, { t: 2000, cpuS: 5 }]
  for (let t = 4000; t <= 130000; t += 2000) s.push({ t, cpuS: 5 + t / 1e6 })
  assert.equal(quietFor(s), 128)
  assert.equal(quietFor([...s, { t: 132000, cpuS: 7 }]), 0)
  assert.equal(quietFor([{ t: 0, cpuS: 0 }, { t: 60000, cpuS: 0.5 }]), 60)
  assert.equal(quietFor([]), 0)
})

test('overdue: 3x the load-adjusted usual time and at least 5 minutes', () => {
  const q = defaults.queue
  assert.equal(overdueOf(700, 240, false, q).overdue, false)
  assert.equal(overdueOf(730, 240, false, q).overdue, true)
  assert.equal(overdueOf(200, 60, false, q).overdue, false)
  assert.equal(overdueOf(7440, 240, true, q).overdue, true)
  assert.equal(overdueText(overdueOf(720.5, 240, false, q)), 'running 3x longer than usual (12m, usual 4m): it may be stuck in a loop')
  assert.match(overdueText(overdueOf(7440, 240, true, q)), /\(2h, usual 4m; usual is a guess\)/)
})

test('disk effect of an estimate', () => {
  assert.deepEqual(diskEffect(21.7, 400, defaults), { nowGB: 21.7, atPeakGB: 21.3, crosses: null, limitGB: null })
  assert.deepEqual(diskEffect(15.2, 400, defaults), { nowGB: 15.2, atPeakGB: 14.8, crosses: 'light', limitGB: 15 })
  assert.equal(diskEffect(8, 5000, defaults).crosses, 'stop')
  assert.equal(diskEffect(null, 5000, defaults).atPeakGB, null)
})

const PS = `  PID  PPID  PGID     ELAPSED      TIME  %CPU    RSS COMM
    1     0     1  3-02:00:00  90:00.00   1.0  20480 /sbin/launchd
  500     1   500    02:04:10 119:00.00  99.0 204800 /Users/me/.nvm/versions/node/v24/bin/node
  501   500   500    02:04:09 118:30.00  98.0 102400 node
  600   700   600       45:00   0:01.00   0.0   2048 /bin/zsh
  601   600   600       00:05   0:00.00   0.0    512 /bin/sleep
  602   600   600       00:03   0:00.00   0.0    512 sleep
  610   700   610    01:10:00   0:00.50   0.0   2048 -zsh
  611   610   610       00:02   0:00.00   0.0    512 /bin/sleep
  700     1   700  1-00:00:00   0:10.00   0.0   4096 /Applications/Some App.app/Contents/MacOS/Some App
  800   700   800    05:00:00   0:20.00   0.1  51200 cargo
  900     1   900    09:00:00   0:20.00   0.1  51200 postgres
`

test('ps parsing: clock formats and leftovers', () => {
  assert.equal(parseClock('00:05'), 5)
  assert.equal(parseClock('45:00'), 2700)
  assert.equal(parseClock('02:04:10'), 7450)
  assert.equal(parseClock('3-02:00:00'), 266400)
  assert.equal(parseClock('119:00.00'), 7140)
  assert.equal(parseClock('-'), null)
  const rows = parseProcs(PS)
  assert.equal(rows.length, 11)
  assert.deepEqual(rows.find(r => r.pid === 700), { pid: 700, ppid: 1, pgid: 700, ageS: 86400, cpuS: 10, pcpu: 0, rssMB: 4, name: 'Some App' })
  const d = leftovers(rows)
  assert.equal(d.summary, '2 spinning (1.9 cores), 2 waiting loops, oldest 2h04m')
  assert.deepEqual(d.spinning.map(r => [r.pid, r.name, r.mb]), [[500, 'node', 200], [501, 'node', 100]])
  assert.deepEqual(d.loops, [{ pid: 610, name: '-zsh', ageS: 4200, sleeps: 1 }, { pid: 600, name: 'zsh', ageS: 2700, sleeps: 2 }])
  assert.deepEqual(d.longLived.map(r => [r.pid, r.name]), [[800, 'cargo'], [501, 'node'], [610, 'zsh'], [600, 'zsh']])
  const text = procsText(d)
  assert.match(text, /^2 spinning/)
  assert.doesNotMatch(text, /\/Users|\.nvm|Applications/)
  assert.equal(leftovers([]).summary, '0 spinning (0.0 cores), 0 waiting loops')
})

test('agents: sessions and what they started, grouped by name, with Headroom jobs and wait loops', () => {
  const rows = parseProcs(AGENT_PS)
  const list = agents(rows, AGENT_JOBS)
  assert.deepEqual(list.map(a => [a.kind, a.pid, a.idle]), [['claude', 1000, false], ['codex', 3000, false], ['claude', 2000, true]])
  const [c, x, idle] = list
  assert.deepEqual({ ...c, groups: undefined }, {
    kind: 'claude', pid: 1000, ageS: 57600, mb: 250, cpu: 1.5, idle: false, groups: undefined,
    totals: { procs: 11, mb: 646, cpu: 247 }, loops: { count: 2, shell: 'zsh', oldestS: 10800, mb: 4 }, spinning: 1, commands: [], recent: [],
    session: null, title: null, project: null, ended: false, waiting: null, subagents: [],
  })
  assert.deepEqual(c.groups, [
    { name: 'node', count: 3, mb: 170, cpu: 149, oldestS: 7200 },
    { name: 'npm', count: 3, mb: 470, cpu: 98, oldestS: 240, headroom: { jobId: 7, type: 'test-suite', label: null, state: 'running' } },
    { name: 'node', count: 1, mb: 40, cpu: 0, oldestS: 60, headroom: { jobId: 8, type: 'rust-build', label: null, state: 'waiting' } },
    { name: 'zsh', count: 1, mb: 2, cpu: 0, oldestS: 7200 },
  ])
  assert.deepEqual([x.mb, x.cpu, x.totals], [80, 0.7, { procs: 3, mb: 502, cpu: 230 }])
  assert.deepEqual(x.groups.map(g => [g.name, g.count]), [['rustc', 1], ['cargo', 1], ['bash', 1]])
  assert.deepEqual([idle.totals, idle.groups, idle.loops.count, idle.spinning], [{ procs: 0, mb: 0, cpu: 0 }, [], 0, 0])
  const kept = agentProcs(rows)
  assert.deepEqual(kept.map(r => r.pid).filter(p => p === 900 || p === 5000), [])
  assert.equal(kept.length, rows.length - 2)
  assert.deepEqual(agents(kept, AGENT_JOBS), list)
  assert.equal(agents(rows).find(a => a.pid === 1000).totals.procs, 12)
  const text = procsText({ ...leftovers(rows), agents: list })
  assert.match(text, /^agents \(/m)
  assert.match(text, /^ {2}claude \(pid 1000\) {2}16h old, 250 MB; 11 processes, 646 MB, 247% CPU, 1 spinning$/m)
  assert.match(text, /^ {4}zsh\+sleep x2 waiting loops, oldest 3h$/m)
  assert.match(text, /^ {4}npm x3 {2}headroom: test-suite \(job 7, running\) {2}470 MB, 98% CPU, oldest 4m$/m)
  assert.match(text, /^ {2}claude \(pid 2000\) {2}1h old, 100 MB, idle$/m)
  assert.doesNotMatch(text + JSON.stringify(list) + JSON.stringify(kept), /\/Users|\/opt|secret|token|\.nvm/)
})

test('processes a job leaves alive', () => {
  const ps = `  PID  PPID  PGID    RSS      TIME COMM
  100     1   100  10240   0:02.00 /usr/bin/node
  101     1   100  20480   0:01.00 /bin/sleep
  300     1   300   2048   0:00.25 /Users/me/My Tools/helper
  400     1   400   2048   0:00.25 other
`
  assert.deepEqual(stillAlive(ps, 100, new Set([101, 300])), [{ pid: 101, name: 'sleep' }, { pid: 300, name: 'helper' }])
  assert.deepEqual(stillAlive(ps, 100, new Set([300])), [{ pid: 300, name: 'helper' }])
  assert.deepEqual(stillAlive(ps + '  500   300   500   2048   0:00.25 grandchild\n', 100, new Set([300])), [{ pid: 300, name: 'helper' }, { pid: 500, name: 'grandchild' }])
  assert.deepEqual(stillAlive(ps, 999), [])
})

test('swap file sizes and the capped walk', () => {
  const dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-measure-'))
  try {
    mkdirSync(path.join(dir, 'vm'))
    writeFileSync(path.join(dir, 'vm', 'swapfile0'), Buffer.alloc(1e6))
    writeFileSync(path.join(dir, 'vm', 'swapfile1'), Buffer.alloc(5e5))
    assert.equal(swapMB(path.join(dir, 'vm')), 2)
    assert.equal(swapMB(path.join(dir, 'missing')), null)
    mkdirSync(path.join(dir, 'w', 'a', 'b'), { recursive: true })
    for (let i = 0; i < 30; i++) writeFileSync(path.join(dir, 'w', 'a', 'b', `f${i}`), Buffer.alloc(1e5))
    assert.deepEqual({ ...walk(path.join(dir, 'w')), ms: 0 }, { mb: 3, files: 30, atLeast: false, ms: 0 })
    const capped = walk(path.join(dir, 'w'), { maxEntries: 10 })
    assert.equal(capped.atLeast, true)
    assert.ok(capped.files < 30)
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

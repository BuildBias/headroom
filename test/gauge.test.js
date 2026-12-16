import { test } from 'node:test'
import assert from 'node:assert/strict'
import { parseSysctl, parseSwap, parseMemoryFree, parseBattery, parseThermal, parseRoute, parsePs } from '../lib/read.mjs'
import { judge } from '../lib/verdict.mjs'
import { defaults, mergeLimits, loadLimits } from '../lib/limits.mjs'

test('sysctl keys and values', () => {
  const s = parseSysctl('hw.memsize: 8589934592\nvm.swapusage: total = 9216.00M  used = 8059.56M  free = 1156.44M  (encrypted)\nkern.memorystatus_vm_pressure_level: 2\nhw.ncpu: 8\nhw.perflevel0.physicalcpu: 4\nhw.perflevel1.physicalcpu: 4\n')
  assert.equal(s['hw.memsize'], '8589934592')
  assert.equal(s['kern.memorystatus_vm_pressure_level'], '2')
  assert.equal(s['hw.perflevel1.physicalcpu'], '4')
  assert.deepEqual(parseSwap(s['vm.swapusage']), { totalMB: 9216, usedMB: 8059.56 })
  assert.deepEqual(parseSysctl(''), {})
})

test('swap', () => {
  assert.deepEqual(parseSwap('total = 9216.00M  used = 8059.56M  free = 1156.44M  (encrypted)'), { totalMB: 9216, usedMB: 8059.56 })
  assert.deepEqual(parseSwap('total = 0.00M  used = 0.00M  free = 0.00M  (encrypted)'), { totalMB: 0, usedMB: 0 })
  assert.equal(parseSwap(undefined), null)
  assert.equal(parseSwap('garbage'), null)
})

test('memory_pressure free percent', () => {
  assert.equal(parseMemoryFree('Pages free: 3000\nSwapouts: 12\nSystem-wide memory free percentage: 30%\n'), 30)
  assert.equal(parseMemoryFree('nothing here'), null)
})

const BATT = (source, line) => `Now drawing from '${source}'\n${line ? line + '\n' : ''}`

test('battery discharging', () => {
  assert.deepEqual(parseBattery(BATT('Battery Power', ' -InternalBattery-0 (id=22544483)\t32%; discharging; 0:53 remaining present: true')),
    { present: true, percent: 32, state: 'discharging', source: 'Battery Power', minutesRemaining: 53 })
})

test('battery no estimate', () => {
  const b = parseBattery(BATT('Battery Power', ' -InternalBattery-0 (id=22544483)\t87%; discharging; (no estimate) present: true'))
  assert.equal(b.percent, 87)
  assert.equal(b.minutesRemaining, null)
})

test('battery on AC power', () => {
  assert.deepEqual(parseBattery(BATT('AC Power', ' -InternalBattery-0 (id=22544483)\t32%; charging; 3:28 remaining present: true')),
    { present: true, percent: 32, state: 'charging', source: 'AC Power', minutesRemaining: 208 })
  assert.equal(parseBattery(BATT('AC Power', ' -InternalBattery-0 (id=1)\t100%; charged; 0:00 remaining present: true')).state, 'charged')
  assert.equal(parseBattery(BATT('AC Power', ' -InternalBattery-0 (id=1)\t80%; AC attached; not charging present: true')).state, 'on AC')
  assert.equal(parseBattery(BATT('AC Power', ' -InternalBattery-0 (id=1)\t98%; finishing charge; 0:10 remaining present: true')).state, 'charging')
})

test('no battery', () => {
  assert.deepEqual(parseBattery(BATT('AC Power')), { present: false, source: 'AC Power' })
  assert.equal(parseBattery('').present, false)
})

test('thermal', () => {
  assert.deepEqual(parseThermal('Note: No thermal warning level has been recorded\n2024 CPU Power notify\n\tCPU_Scheduler_Limit \t= 100\n\tCPU_Available_CPUs \t= 8\n\tCPU_Speed_Limit \t= 65\n'), { speedLimit: 65 })
  assert.deepEqual(parseThermal('\tCPU_Speed_Limit \t= 100\n'), { speedLimit: 100 })
  assert.deepEqual(parseThermal('Note: No thermal warning level has been recorded\nNote: No performance warning level has been recorded\nNote: No CPU power status has been recorded\n'), { speedLimit: null })
})

test('default route', () => {
  assert.deepEqual(parseRoute('   route to: default\ndestination: default\n       mask: default\n    gateway: 192.168.1.1\n  interface: en0\n      flags: <UP,GATEWAY,DONE,STATIC,PRCLONING,GLOBAL>\n'), { defaultRoute: true, interface: 'en0' })
  assert.deepEqual(parseRoute(''), { defaultRoute: false, interface: null })
})

const PS = `  PID  %CPU    RSS COMM
    1   0.5  20480 /sbin/launchd
  200  95.0 409600 /Users/me/.nvm/versions/node/v24.11.1/bin/node
  201  10.0 102400 node
  300  40.0 512000 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)
  301   1.0  51200 /Applications/Chromium.app/Contents/MacOS/Chromium
  400  80.0 307200 /Users/me/.cargo/bin/cargo
  401  70.0 204800 /Users/me/.rustup/toolchains/stable/bin/rustc
  500   2.0  30720 /opt/homebrew/opt/postgresql@16/bin/postgres
  600   5.0 1048576 /opt/homebrew/bin/qemu-system-aarch64
  601   0.1  10240 /opt/homebrew/bin/limactl
  700   0,7   4096 /usr/bin/ssh
`

test('processes', () => {
  const p = parsePs(PS)
  assert.deepEqual(p.topMemory.map(r => r.pid), [600, 300, 200, 400, 401])
  assert.deepEqual(p.topCpu.map(r => r.pid), [200, 400, 401, 300, 201])
  assert.deepEqual(p.topMemory[0], { pid: 600, cpu: 5, rssMB: 1024, name: 'qemu-system-aarch64' })
  assert.equal(p.topMemory[1].name, 'Google Chrome Helper (Renderer)')
  assert.deepEqual(p.heavy, { node: 2, cargo: 2, postgres: 1, chrome: 2, vm: 2 })
  assert.ok([...p.topMemory, ...p.topCpu].every(r => !r.name.includes('/')))
  assert.deepEqual(parsePs('  PID  %CPU    RSS COMM\n'), { topMemory: [], topCpu: [], heavy: { node: 0, cargo: 0, postgres: 0, chrome: 0, vm: 0 } })
})

const healthy = () => ({
  memory: { totalBytes: 8589934592, freePercent: 60, availableMB: 4915, pressureLevel: 1, swapUsedMB: 100, swapTotalMB: 1024 },
  cpu: { cores: 8, performanceCores: 4, efficiencyCores: 4, load: [2, 2, 2], perCore: 0.25 },
  disk: { freeBytes: 50e9, totalBytes: 245e9, freeGB: 50, usedPercent: 80 },
  battery: { present: true, percent: 90, state: 'discharging', source: 'Battery Power', minutesRemaining: 300 },
  thermal: { speedLimit: null },
  network: { defaultRoute: true, interface: 'en0' },
  processes: { topMemory: [], topCpu: [], heavy: {} },
})
const with_ = (patch) => { const r = healthy(); for (const [k, v] of Object.entries(patch)) r[k] = v === null ? null : { ...r[k], ...v }; return r }

test('verdict go', () => {
  assert.deepEqual(judge(healthy(), defaults), { verdict: 'go', reasons: [] })
  assert.equal(judge(with_({ battery: { present: false, source: 'AC Power' } }), defaults).verdict, 'go')
  assert.equal(judge(with_({ battery: { percent: 10, state: 'charging' } }), defaults).verdict, 'go')
  assert.equal(judge(with_({ thermal: { speedLimit: 100 } }), defaults).verdict, 'go')
})

test('verdict light', () => {
  const cases = [
    [{ disk: { freeGB: 11.7 } }, 'disk 11.7 GB free'],
    [{ memory: { freePercent: 20 } }, 'memory 20% free'],
    [{ memory: { swapUsedMB: 8059.56 } }, 'swap 8060 MB used'],
    [{ memory: { pressureLevel: 2 } }, 'memory pressure warning'],
    [{ cpu: { load: [12.1, 9, 8], perCore: 1.51 } }, 'load 12.1 on 8 cores'],
    [{ thermal: { speedLimit: 80 } }, 'CPU speed limited to 80%'],
  ]
  for (const [patch, reason] of cases) assert.deepEqual(judge(with_(patch), defaults), { verdict: 'light', reasons: [reason] })
})

test('verdict stop', () => {
  const cases = [
    [{ battery: { percent: 15 } }, 'battery 15% and discharging'],
    [{ battery: { percent: 40, minutesRemaining: 20 } }, 'battery 20 min left'],
    [{ disk: { freeGB: 3.2 } }, 'disk 3.2 GB free'],
    [{ memory: { freePercent: 8 } }, 'memory 8% free'],
    [{ memory: { pressureLevel: 4 } }, 'memory pressure critical'],
    [{ thermal: { speedLimit: 60 } }, 'CPU speed limited to 60%'],
  ]
  for (const [patch, reason] of cases) assert.deepEqual(judge(with_(patch), defaults), { verdict: 'stop', reasons: [reason] })
  const many = judge(with_({ disk: { freeGB: 3 }, memory: { swapUsedMB: 9000 } }), defaults)
  assert.deepEqual(many, { verdict: 'stop', reasons: ['disk 3 GB free', 'swap 9000 MB used'] })
})

test('verdict with unknown readings', () => {
  assert.deepEqual(judge(with_({ battery: null }), defaults), { verdict: 'go', reasons: ['battery unknown'] })
  assert.deepEqual(judge(with_({ thermal: null, network: null }), defaults), { verdict: 'go', reasons: ['thermal unknown', 'network unknown'] })
  assert.deepEqual(judge(with_({ memory: null }), defaults), { verdict: 'light', reasons: ['memory unknown'] })
  assert.deepEqual(judge(with_({ disk: null }), defaults), { verdict: 'light', reasons: ['disk unknown'] })
  assert.deepEqual(judge(with_({ memory: { freePercent: null } }), defaults), { verdict: 'light', reasons: ['memory free unknown'] })
  assert.deepEqual(judge(with_({ memory: null, disk: { freeGB: 2 } }), defaults), { verdict: 'stop', reasons: ['disk 2 GB free', 'memory unknown'] })
  assert.equal(judge(with_({ battery: { percent: null, minutesRemaining: null } }), defaults).verdict, 'go')
  assert.equal(judge(with_({ cpu: { perCore: null } }), defaults).verdict, 'go')
})

test('limits override', () => {
  const l = mergeLimits(defaults, { light: { diskFreeGB: 10 } })
  assert.equal(l.light.diskFreeGB, 10)
  assert.equal(l.light.swapUsedMB, 4096)
  assert.equal(l.stop.diskFreeGB, 5)
  assert.equal(judge(with_({ disk: { freeGB: 11.7 } }), l).verdict, 'go')
  assert.equal(loadLimits(new URL('file:///nonexistent/headroom.config.json')), defaults)
})

test('battery above the stop floor does not strain the verdict', () => {
  assert.equal(judge(with_({ battery: { percent: 32, minutesRemaining: 160 } }), defaults).verdict, 'go')
})

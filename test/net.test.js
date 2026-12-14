import { test } from 'node:test'
import assert from 'node:assert/strict'
import { mkdtempSync, readFileSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { netByProcess, netRate, parseGpu, parseNetstat, parseNettop, readAll, swapSample } from '../lib/read.mjs'
import { judge } from '../lib/verdict.mjs'
import { defaults } from '../lib/limits.mjs'

const IOREG = `+-o AGXAcceleratorG14X  <class AGXAcceleratorG14X, id 0x1000003a0, registered, matched, active, busy 0 (1 ms), retain 92>
    {
      "IOClass" = "AGXAcceleratorG14X"
      "PerformanceStatistics" = {"In use system memory (driver)"=0,"Alloc system memory"=2029010944,"Tiler Utilization %"=8,"recoveryCount"=0,"Renderer Utilization %"=19,"TiledSceneBytes"=1146880,"Device Utilization %"=23,"SplitSceneCount"=0}
    }
`

const NETSTAT = `Name       Mtu   Network       Address            Ipkts Ierrs     Ibytes    Opkts Oerrs     Obytes  Coll
lo0        16384 <Link#1>                       3704100     0 6105459280  3704100     0 6105459280     0
lo0        16384 127           127.0.0.1        3704100     - 6105459280  3704100     - 6105459280     -
en0        1500  <Link#11>   aa:bb:cc:dd:ee:ff 90000000     0 120000000000 40000000     0 9000000000     0
en0        1500  192.168.1     192.168.1.20    90000000     - 119000000000 40000000     - 8900000000     -
`

const NETTOP = `,bytes_in,bytes_out,
apsd.372,23073,288351,
airportd.461,0,0,
com.apple.WebKit.Networking.900,5000000,100000,
com.apple.WebKit.Networking.901,1000000,0,
node.1200,400,200,
`

test('gpu utilisation comes from Device Utilization, then Renderer', () => {
  assert.deepEqual(parseGpu(IOREG), { utilPercent: 23 })
  assert.deepEqual(parseGpu('"PerformanceStatistics" = {"Renderer Utilization %"=7}'), { utilPercent: 7 })
  assert.equal(parseGpu(''), null)
  assert.equal(parseGpu('"PerformanceStatistics" = {"TiledSceneBytes"=1}'), null)
})

test('netstat gives the Link row bytes of the default interface, with or without an address', () => {
  assert.deepEqual(parseNetstat(NETSTAT, 'en0'), { inBytes: 120000000000, outBytes: 9000000000 })
  assert.deepEqual(parseNetstat(NETSTAT, 'lo0'), { inBytes: 6105459280, outBytes: 6105459280 })
  assert.equal(parseNetstat(NETSTAT, 'en9'), null)
  assert.equal(parseNetstat(NETSTAT, null), null)
  assert.equal(parseNetstat('', 'en0'), null)
})

test('nettop rows split name and pid at the last dot and keep names only', () => {
  const rows = parseNettop(NETTOP)
  assert.equal(rows.length, 5)
  assert.deepEqual(rows[2], { pid: 900, name: 'com.apple.WebKit.Networking', inBytes: 5000000, outBytes: 100000 })
  assert.deepEqual(parseNettop('/usr/bin/python3 secret.py --token x.77,10,20,'), [{ pid: 77, name: 'python3', inBytes: 10, outBytes: 20 }])
  assert.deepEqual(parseNettop(''), [])
})

test('interface rate is the byte delta over the seconds between samples', () => {
  const prev = { at: 1000, iface: 'en0', inBytes: 1000, outBytes: 500 }
  assert.deepEqual(netRate(prev, { at: 3000, iface: 'en0', inBytes: 3001000, outBytes: 200500 }), { inBps: 1500000, outBps: 100000 })
  assert.deepEqual(netRate(null, { at: 3000, iface: 'en0', inBytes: 1, outBytes: 1 }), { inBps: null, outBps: null })
  assert.deepEqual(netRate(prev, { at: 3000, iface: 'en0', inBytes: 10, outBytes: 600 }), { inBps: null, outBps: null })
  assert.deepEqual(netRate(prev, { at: 3000, iface: 'en1', inBytes: 2000, outBytes: 600 }), { inBps: null, outBps: null })
  assert.deepEqual(netRate(prev, { at: 1100, iface: 'en0', inBytes: 2000, outBytes: 600 }), { inBps: null, outBps: null })
  assert.deepEqual(netRate(prev, { at: 1000 + 301000, iface: 'en0', inBytes: 2000, outBytes: 600 }), { inBps: null, outBps: null })
})

test('per-process rates group by name, skip new pids, reused pids, resets and idle ones', () => {
  const prev = { at: 0, procs: { 372: ['apsd', 23073, 88351], 461: ['airportd', 0, 0], 900: ['com.apple.WebKit.Networking', 1000000, 100000], 901: ['com.apple.WebKit.Networking', 0, 0], 1200: ['zsh', 0, 0] } }
  const cur = { at: 2000, procs: parseNettop(NETTOP) }
  assert.deepEqual(netByProcess(prev, cur), [
    { name: 'com.apple.WebKit.Networking', count: 2, inBps: 2500000, outBps: 0 },
    { name: 'apsd', count: 1, inBps: 0, outBps: 100000 },
  ])
  assert.equal(netByProcess(null, cur), null)
  assert.deepEqual(netByProcess({ at: 0, procs: { 372: ['apsd', 99999999, 0] } }, cur), [])
  const many = { at: 0, procs: Object.fromEntries(Array.from({ length: 8 }, (_, i) => [i + 1, [`p${i}`, 0, 0]])) }
  const now = { at: 1000, procs: Array.from({ length: 8 }, (_, i) => ({ pid: i + 1, name: `p${i}`, inBytes: (i + 1) * 10, outBytes: 0 })) }
  assert.deepEqual(netByProcess(many, now).map(g => g.name), ['p7', 'p6', 'p5', 'p4', 'p3'])
})

test('samples persist in the state folder and the first one has no previous', () => {
  const dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-net-'))
  try {
    assert.equal(swapSample(dir, 'x.json', { at: 1, v: 1 }), null)
    assert.deepEqual(swapSample(dir, 'x.json', { at: 2, v: 2 }), { at: 1, v: 1 })
    assert.deepEqual(JSON.parse(readFileSync(path.join(dir, 'x.json'), 'utf8')), { at: 2, v: 2 })
    assert.equal(swapSample(null, 'x.json', { at: 3 }), null)
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('a real reading has gpu and network rates without errors, and byNet only when asked', async () => {
  const dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-net-'))
  try {
    const a = await readAll({ dir })
    assert.equal('byNet' in (a.readings.processes ?? {}), false)
    assert.equal(a.errors.gpu, undefined)
    if (a.readings.network) assert.deepEqual([a.readings.network.inBps, a.readings.network.outBps], [null, null])
    await new Promise(r => setTimeout(r, 300))
    const b = await readAll({ dir, net: true })
    assert.ok(b.readings.gpu === null || typeof b.readings.gpu.utilPercent === 'number')
    if (b.readings.processes) assert.ok('byNet' in b.readings.processes)
    if (b.readings.network?.interface) assert.equal(typeof b.readings.network.inBps, 'number')
  } finally {
    rmSync(dir, { recursive: true, force: true })
  }
})

test('a missing gpu reading does not count as unknown in the verdict', () => {
  const r = { memory: { freePercent: 60, pressureLevel: 1 }, disk: { freeGB: 50 }, gpu: null }
  assert.ok(!judge(r, defaults).reasons.some(x => /gpu/.test(x)))
})

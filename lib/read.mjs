import { execFile } from 'node:child_process'
import { mkdirSync, readFileSync, renameSync, statfsSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { PROCS_ARGS, agentProcs, cut, leftovers, parseProcs } from './procs.mjs'

const SYSCTL_KEYS = ['hw.memsize', 'vm.swapusage', 'kern.memorystatus_vm_pressure_level', 'hw.ncpu', 'hw.perflevel0.physicalcpu', 'hw.perflevel1.physicalcpu']

const HEAVY = { node: /^node$/, cargo: /^(cargo|rustc)$/, postgres: /^postgres/, chrome: /chrom/i, vm: /^(qemu|colima|limactl)/ }

const num = v => (v == null || v === '' || isNaN(+v) ? null : +v)
const round = (v, d = 1) => Math.round(v * 10 ** d) / 10 ** d

const run = (file, args) =>
  new Promise(resolve =>
    execFile(file, args, { timeout: 3000, encoding: 'utf8', maxBuffer: 8 << 20, env: { ...process.env, LC_ALL: 'C' } }, (err, stdout, stderr) =>
      resolve({ ok: !err, out: stdout || '', err: err ? ((stderr || '').trim().split('\n')[0] || err.message) : null })))

export const parseSysctl = text =>
  Object.fromEntries(text.split('\n').map(l => l.match(/^([\w.]+):\s*(.*)$/)).filter(Boolean).map(m => [m[1], m[2].trim()]))

export function parseSwap(text) {
  const mb = (v, u) => round(u === 'G' ? v * 1024 : u === 'K' ? v / 1024 : v, 2)
  const m = text?.match(/total = ([\d.]+)([KMG])\s+used = ([\d.]+)([KMG])/)
  return m ? { totalMB: mb(+m[1], m[2]), usedMB: mb(+m[3], m[4]) } : null
}

export const parseMemoryFree = text => num(text?.match(/memory free percentage:\s*(\d+)%/)?.[1])
export const parseCounter = (text, name) => num(String(text ?? '').match(new RegExp(`^${name}:\\s*(\\d+)`, 'm'))?.[1])

export function parseVmStat(text) {
  const page = num(String(text ?? '').match(/page size of (\d+) bytes/)?.[1])
  const mb = (...names) => {
    const n = names.map(k => parseCounter(text, k))
    return page == null || n.some(v => v == null) ? null : Math.round(n.reduce((a, b) => a + b, 0) * page / 2 ** 20 * 10) / 10
  }
  return { availableMB: mb('Pages free', 'File-backed pages', 'Pages purgeable'), compressedMB: mb('Pages occupied by compressor') }
}

export function parseBattery(text) {
  const source = text.match(/drawing from '([^']+)'/)?.[1] ?? null
  const m = text.match(/InternalBattery.*?(\d+)%;\s*([^;]+);([^\n]*)/)
  if (!m) return { present: false, source }
  const raw = m[2].trim()
  const state = raw === 'AC attached' ? 'on AC' : raw === 'finishing charge' ? 'charging' : raw
  const t = m[3].match(/(\d+):(\d+) remaining/)
  return { present: true, percent: +m[1], state, source, minutesRemaining: t ? +t[1] * 60 + +t[2] : null }
}

export const parseThermal = text => ({ speedLimit: num(text.match(/CPU_Speed_Limit\s*=\s*(\d+)/)?.[1]) })

export function parseRoute(text) {
  const iface = text.match(/interface:\s*(\S+)/)?.[1] ?? null
  return { defaultRoute: iface != null, interface: iface }
}

export function parseGpu(text) {
  let best = null
  for (const m of String(text ?? '').matchAll(/"PerformanceStatistics" = \{([^}]*)\}/g)) {
    const v = num(m[1].match(/"Device Utilization %"=(\d+)/)?.[1]) ?? num(m[1].match(/"Renderer Utilization %"=(\d+)/)?.[1])
    if (v != null) best = Math.max(best ?? 0, v)
  }
  return best == null ? null : { utilPercent: best }
}

export function parseNetstat(text, iface) {
  const lines = String(text ?? '').split('\n')
  const head = lines[0]?.trim().split(/\s+/) ?? []
  const iIn = head.indexOf('Ibytes'), iOut = head.indexOf('Obytes')
  if (!iface || iIn < 0 || iOut < 0) return null
  for (const l of lines.slice(1)) {
    const c = l.trim().split(/\s+/)
    if (c[0] !== iface || !/^<Link#\d+>$/.test(c[2] ?? '')) continue
    const at = i => num(c[c.length - (head.length - i)])
    const inBytes = at(iIn), outBytes = at(iOut)
    return inBytes == null || outBytes == null ? null : { inBytes, outBytes }
  }
  return null
}

export function parseNettop(text) {
  const out = []
  for (const l of String(text ?? '').split('\n')) {
    const c = l.split(',')
    if (c.length < 4) continue
    const id = c.slice(0, -3).join(','), inBytes = num(c.at(-3)), outBytes = num(c.at(-2))
    const m = id.match(/^(.*)\.(\d+)$/)
    if (!m || inBytes == null || outBytes == null) continue
    out.push({ pid: +m[2], name: cut(m[1]), inBytes, outBytes })
  }
  return out
}

export const NET_MAX_AGE_MS = 300000
const gap = (prev, at) => {
  const dt = (at - prev?.at) / 1000
  return dt > 0.2 && dt * 1000 <= NET_MAX_AGE_MS ? dt : null
}

export function netRate(prev, cur) {
  const none = { inBps: null, outBps: null }
  const dt = gap(prev, cur?.at)
  if (!dt || !cur || prev.iface !== cur.iface || cur.inBytes < prev.inBytes || cur.outBytes < prev.outBytes) return none
  return { inBps: Math.round((cur.inBytes - prev.inBytes) / dt), outBps: Math.round((cur.outBytes - prev.outBytes) / dt) }
}

export function netByProcess(prev, cur, top = 5) {
  const dt = gap(prev, cur?.at)
  if (!dt || !prev.procs) return null
  const by = new Map()
  for (const p of cur.procs ?? []) {
    const was = prev.procs[p.pid]
    if (!was || was[0] !== p.name) continue
    const dIn = p.inBytes - was[1], dOut = p.outBytes - was[2]
    if (dIn < 0 || dOut < 0 || dIn + dOut === 0) continue
    const g = by.get(p.name) ?? { name: p.name, count: 0, inB: 0, outB: 0 }
    g.count++
    g.inB += dIn
    g.outB += dOut
    by.set(p.name, g)
  }
  return [...by.values()].sort((a, b) => b.inB + b.outB - (a.inB + a.outB) || a.name.localeCompare(b.name)).slice(0, top)
    .map(g => ({ name: g.name, count: g.count, inBps: Math.round(g.inB / dt), outBps: Math.round(g.outB / dt) }))
}

export function swapSample(dir, file, cur) {
  if (!dir) return null
  const f = path.join(dir, file)
  let prev = null
  try { prev = JSON.parse(readFileSync(f, 'utf8')) } catch {}
  try {
    mkdirSync(dir, { recursive: true })
    const tmp = `${f}.${process.pid}`
    writeFileSync(tmp, JSON.stringify(cur))
    renameSync(tmp, f)
  } catch {}
  return prev
}

const netSample = (dir, iface, bytes, at) => {
  if (!bytes) return { inBps: null, outBps: null }
  const cur = { at, iface, ...bytes }
  return netRate(swapSample(dir, 'net-sample.json', cur), cur)
}

const procSample = (dir, list, at) => {
  const procs = Object.fromEntries(list.map(p => [p.pid, [p.name, p.inBytes, p.outBytes]]))
  return netByProcess(swapSample(dir, 'nettop-sample.json', { at, procs }), { at, procs: list })
}

export function parsePs(text, top = 5) {
  return summarize(text.split('\n').slice(1)
    .map(l => l.match(/^\s*(\d+)\s+([\d.,]+)\s+(\d+)\s+(.+?)\s*$/)).filter(Boolean)
    .map(m => ({ pid: +m[1], cpu: +m[2].replace(',', '.'), rssMB: Math.round(+m[3] / 1024), name: path.basename(m[4]) })), top)
}

export function summarize(rows, top = 5) {
  return {
    topMemory: [...rows].sort((a, b) => b.rssMB - a.rssMB).slice(0, top),
    topCpu: [...rows].sort((a, b) => b.cpu - a.cpu).slice(0, top),
    heavy: Object.fromEntries(Object.entries(HEAVY).map(([k, re]) => [k, rows.filter(r => re.test(r.name)).length])),
  }
}

export function groups(rows, top = 8) {
  const by = new Map()
  for (const r of rows) {
    const g = by.get(r.name) ?? { name: r.name, count: 0, mb: 0, cpu: 0 }
    g.count++
    g.mb += r.rssMB
    g.cpu += r.pcpu ?? r.cpu ?? 0
    by.set(r.name, g)
  }
  const all = [...by.values()].map(g => ({ ...g, cpu: round(g.cpu) }))
  return {
    memory: [...all].sort((a, b) => b.mb - a.mb).slice(0, top),
    cpu: [...all].sort((a, b) => b.cpu - a.cpu).slice(0, top),
  }
}

export function readDisk(dir = os.homedir()) {
  const s = statfsSync(dir)
  const total = s.blocks * s.bsize, free = s.bavail * s.bsize
  return { freeBytes: free, totalBytes: total, freeGB: round(free / 1e9), usedPercent: Math.round((1 - free / total) * 100) }
}

export async function readAll({ dir = null, net = false } = {}) {
  const [sys, mp, batt, therm, route, ps, gpu, nst, ntop, vms] = await Promise.all([
    run('/usr/sbin/sysctl', SYSCTL_KEYS),
    run('/usr/bin/memory_pressure', []),
    run('/usr/bin/pmset', ['-g', 'batt']),
    run('/usr/bin/pmset', ['-g', 'therm']),
    run('/sbin/route', ['-n', 'get', 'default']),
    run('/bin/ps', PROCS_ARGS),
    run('/usr/sbin/ioreg', ['-r', '-d', '1', '-c', 'IOAccelerator']),
    run('/usr/sbin/netstat', ['-ibn']),
    net ? run('/usr/bin/nettop', ['-P', '-L', '1', '-x', '-J', 'bytes_in,bytes_out']) : null,
    run('/usr/bin/vm_stat', []),
  ])
  const at = Date.now()
  const s = parseSysctl(sys.out)
  const procRows = ps.ok ? parseProcs(ps.out) : []
  const errors = {}
  const fail = msg => { throw new Error(msg) }
  const steps = {
    memory: () => {
      const swap = parseSwap(s['vm.swapusage'])
      const r = {
        totalBytes: num(s['hw.memsize']),
        freePercent: parseMemoryFree(mp.out),
        ...parseVmStat(vms.out),
        pressureLevel: num(s['kern.memorystatus_vm_pressure_level']),
        swapUsedMB: swap?.usedMB ?? null,
        swapTotalMB: swap?.totalMB ?? null,
        swapouts: parseCounter(mp.out, 'Swapouts'),
        pageouts: parseCounter(mp.out, 'Pageouts'),
      }
      if (Object.values(r).every(v => v == null)) fail(mp.err || sys.err || 'no memory readings')
      if (r.freePercent == null) errors.memory = mp.err || 'memory_pressure gave no free percentage'
      return r
    },
    cpu: () => {
      const cores = num(s['hw.ncpu']) ?? os.cpus().length
      const load = os.loadavg().map(v => round(v, 2))
      return { cores, performanceCores: num(s['hw.perflevel0.physicalcpu']), efficiencyCores: num(s['hw.perflevel1.physicalcpu']), load, perCore: round(load[0] / cores, 2) }
    },
    disk: () => readDisk(),
    battery: () => (batt.ok ? parseBattery(batt.out) : fail(batt.err)),
    thermal: () => (therm.ok ? parseThermal(therm.out) : fail(therm.err)),
    gpu: () => {
      try { return gpu.ok ? parseGpu(gpu.out) : null } catch { return null }
    },
    network: () => {
      const r = route.ok || /not in table/.test(route.err) ? parseRoute(route.out) : fail(route.err)
      let rate = { inBps: null, outBps: null }
      try { if (nst.ok && r.interface) rate = netSample(dir, r.interface, parseNetstat(nst.out, r.interface), at) } catch {}
      return { ...r, ...rate }
    },
    processes: () => {
      if (!ps.ok) fail(ps.err)
      const p = { ...summarize(procRows.map(r => ({ ...r, cpu: r.pcpu }))), groups: groups(procRows) }
      if (net) {
        p.byNet = null
        try { if (ntop.ok) p.byNet = procSample(dir, parseNettop(ntop.out), at) } catch {}
      }
      return p
    },
    leftovers: () => {
      if (!ps.ok) fail(ps.err)
      const { summary, spinningCount, cores, loopCount, oldestS, longLived } = leftovers(procRows)
      return { summary, spinningCount, cores, loopCount, oldestS, longLived: longLived.map(({ name, ageS, mb }) => ({ name, ageS, mb })) }
    },
    agentProcs: () => (ps.ok ? agentProcs(procRows).map(r => (r.ageS == null ? r : { ...r, start: Math.round(at / 1000 - r.ageS) })) : fail(ps.err)),
  }
  const readings = {}
  for (const [name, step] of Object.entries(steps)) {
    try {
      readings[name] = step()
    } catch (e) {
      readings[name] = null
      errors[name] = e.message || String(e)
    }
  }
  return { readings, errors }
}

import { execFile } from 'node:child_process'
import { lstatSync, readdirSync, statSync } from 'node:fs'
import path from 'node:path'

export const VM = '/System/Volumes/VM'

export function swapMB(dir = process.env.HEADROOM_VM_DIR || VM) {
  try {
    let bytes = 0
    for (const e of readdirSync(dir, { withFileTypes: true })) if (e.isFile()) bytes += statSync(path.join(dir, e.name)).size
    return Math.round(bytes / 1e6)
  } catch {
    return null
  }
}

export function walk(dir, { maxEntries = 200000, maxMs = 3000 } = {}) {
  const t0 = Date.now()
  let bytes = 0, files = 0, entries = 0, atLeast = false
  const todo = [dir]
  outer: while (todo.length) {
    const d = todo.pop()
    let list
    try {
      list = readdirSync(d, { withFileTypes: true })
    } catch {
      continue
    }
    for (const e of list) {
      if (++entries > maxEntries || (entries % 500 === 0 && Date.now() - t0 > maxMs)) { atLeast = true; break outer }
      const p = path.join(d, e.name)
      if (e.isDirectory()) todo.push(p)
      else {
        files++
        try { bytes += lstatSync(p).size } catch {}
      }
    }
  }
  if (Date.now() - t0 > maxMs) atLeast = true
  return { mb: Math.round(bytes / 1e5) / 10, files, atLeast, ms: Date.now() - t0 }
}

export function entrySize(p, opts) {
  try {
    const s = lstatSync(p)
    if (!s.isDirectory()) return { mb: Math.round(s.size / 1e5) / 10, files: 1, atLeast: false, ms: 0 }
  } catch {
    return null
  }
  return walk(p, opts)
}

export function du(dir, seconds = 4) {
  const t0 = Date.now()
  return new Promise(resolve =>
    execFile('/usr/bin/nice', ['-n', '19', '/usr/bin/du', '-sk', '.'], { cwd: dir, timeout: seconds * 1000, killSignal: 'SIGKILL', encoding: 'utf8', env: { ...process.env, LC_ALL: 'C' } }, (err, out) => {
      const kb = err ? null : Number(String(out).trim().split(/\s+/)[0])
      resolve({ mb: kb == null || isNaN(kb) ? null : Math.round(kb * 1024 / 1e5) / 10, ms: Date.now() - t0 })
    }))
}

export function quietFor(samples, minCpu = 1) {
  if (!samples.length) return 0
  const last = samples.at(-1)
  let i = samples.length - 1
  while (i >= 0 && last.cpuS - samples[i].cpuS < minCpu) i--
  return (last.t - samples[i + 1].t) / 1000
}

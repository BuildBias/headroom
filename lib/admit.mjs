import { roughSpan } from './format.mjs'
import { estimateOf } from './estimate.mjs'

export const FALLBACK = { memMB: 500, cpu: 2, minutes: 2, diskMB: 100 }
export const estOf = (estimates, j) => estimateOf(estimates, j.type, j.project) ?? FALLBACK

export const isBench = j => j.type === 'bench'

export const inLine = (a, b) => (b.priority ?? 0) - (a.priority ?? 0) || a.arrivedAt - b.arrivedAt || a.id - b.id

export function decide({ waiting = [], running = [], reading, verdict, estimates = {}, limits, now = Date.now() }) {
  const q = limits.queue
  const est = j => estOf(estimates, j)
  const line = [...waiting].sort(inLine)
  const admit = [], because = {}, blocked = {}, need = {}
  const hold = (j, why, kind) => { because[j.id] = why; blocked[j.id] = kind }
  if (verdict === 'stop') {
    for (const j of line) hold(j, 'the Mac says stop', 'mac')
    return { admit, because, blocked, need }
  }
  const m = reading?.memory, cores = reading?.cpu?.cores, freeGB = reading?.disk?.freeGB
  let room = m?.freePercent == null || !m?.totalBytes ? null : (m.totalBytes / 2 ** 20) * (m.freePercent - q.reserveFreePercent) / 100
  if (room != null) for (const j of running) if (now - j.startedAt < q.rampSeconds * 1000) room -= est(j).memMB
  const diskRoom = freeGB == null ? null : (freeGB - limits.stop.diskFreeGB) * 1000
  const roomAfter = room == null ? null : room + running.reduce((s, j) => s + est(j).memMB, 0)
  const diskAfter = diskRoom == null ? null : diskRoom + running.reduce((s, j) => s + est(j).diskMB, 0)
  const bat = reading?.battery
  const batteryHold = limits.hold?.batteryPercent ?? null
  const batteryLeft = bat?.present && bat.state === 'discharging' && bat.minutesRemaining > 0 ? bat.minutesRemaining : null
  let heavyN = running.filter(j => j.heavy).length, lightN = running.length - heavyN
  let cpu = running.reduce((s, j) => s + est(j).cpu, 0)
  const perCore = limits.light?.overbookedPerCore ?? 1
  let heavyHeld = false, alone = false, starved = null, benchOn = running.some(isBench)
  const take = (j, why) => {
    admit.push(j.id)
    because[j.id] = why
    if (j.heavy) heavyN++
    else lightN++
    if (isBench(j)) benchOn = true
    cpu += est(j).cpu
    if (room != null) room -= est(j).memMB
  }
  const busy = () => running.length + admit.length > 0
  line.forEach((j, i) => {
    const e = est(j)
    if (j.force) return take(j, 'forced')
    let why = null, kind = 'queue', size = false
    const bench = isBench(j)
    if (alone) why = 'a job too big to share is running alone'
    else if (!j.heavy && starved) why = `a heavy ${starved.type} job has waited ${roughSpan(starved.queueWaitedS)} for its turn, later light jobs let it go first`
    else if (j.heavy && heavyHeld) why = 'behind an earlier heavy job'
    else if (j.heavy && benchOn) why = 'a bench is running alone'
    else if (bench && heavyN > 0) why = `${heavyN} heavy job${heavyN === 1 ? '' : 's'} running, a bench runs alone`
    else if (j.heavy && q.maxHeavy != null && heavyN >= q.maxHeavy) why = `${heavyN} heavy job${heavyN === 1 ? '' : 's'} running, at most ${q.maxHeavy}`
    else if (!j.heavy && q.maxLight != null && lightN >= q.maxLight) why = `${lightN} light jobs running, at most ${q.maxLight}`
    else if (diskRoom == null) { why = 'disk free unknown'; kind = 'mac' }
    else if (e.diskMB > diskAfter) { why = `stuck: needs ${e.diskMB} MB disk, ${Math.max(0, Math.round(diskAfter))} MB above the stop floor even after Headroom jobs end`; kind = 'stuck'; need[j.id] = { resource: 'disk', needMB: e.diskMB, roomMB: Math.round(diskRoom), afterMB: Math.round(diskAfter) } }
    else if (e.diskMB > diskRoom) { why = `needs ${e.diskMB} MB disk, ${Math.max(0, Math.round(diskRoom))} MB left above the stop floor`; kind = 'mac'; need[j.id] = { resource: 'disk', needMB: e.diskMB, roomMB: Math.round(diskRoom), afterMB: Math.round(diskAfter) } }
    else if (j.heavy && batteryHold != null && bat?.present && bat.state === 'discharging' && bat.percent < batteryHold) { why = `battery ${bat.percent}%, heavy work held below ${batteryHold}% (your setting)`; kind = 'mac' }
    else if (batteryLeft != null && e.minutes + limits.stop.batteryMinutes > batteryLeft) { why = `battery ${batteryLeft} min left, needs ${Math.ceil(e.minutes)} + ${limits.stop.batteryMinutes} min floor`; kind = 'mac' }
    else if (cores == null) { why = 'core count unknown'; kind = 'mac' }
    else if (bench && cpu + e.cpu > cores) { why = `needs ${e.cpu} cores, Headroom jobs use ${cpu} of ${cores}, a bench runs alone`; size = true }
    else if (cpu + e.cpu > cores * perCore) { why = `needs ${e.cpu} cores, Headroom jobs already book ${cpu} of ${cores * perCore} (${perCore} per core)`; size = true }
    else if (room == null) { why = 'memory free unknown'; kind = 'mac' }
    else if (e.memMB > roomAfter) { why = `stuck: needs ${e.memMB} MB, room for ${Math.max(0, Math.round(roomAfter))} MB even after Headroom jobs end`; size = true; kind = 'stuck'; need[j.id] = { resource: 'memory', needMB: e.memMB, roomMB: Math.round(room), afterMB: Math.round(roomAfter) } }
    else if (e.memMB > room) { why = `needs ${e.memMB} MB, room for ${Math.max(0, Math.round(room))} MB`; size = true; kind = busy() ? 'queue' : 'mac'; need[j.id] = { resource: 'memory', needMB: e.memMB, roomMB: Math.round(room), afterMB: Math.round(roomAfter) } }
    if (why && size && i === 0 && !busy() && verdict === 'go') {
      alone = true
      return take(j, `alone: ${why.replace(/^stuck: /, '')}, nothing else running`)
    }
    if (!why) return take(j, 'fits')
    hold(j, why, kind)
    if (j.heavy && kind !== 'stuck') heavyHeld = true
    if (j.heavy && kind === 'queue' && !starved && (j.queueWaitedS ?? 0) >= q.heavyPatienceSeconds) starved = j
  })
  return { admit, because, blocked, need, free: { memMB: room, cpu, cores: cores ?? null, perCore, maxHeavy: q.maxHeavy ?? null } }
}

export function remaining(job, estimates, now) {
  const e = estOf(estimates, job)
  return Math.max(0, e.minutes * 60 - (now - job.startedAt) / 1000)
}

export function expectedWait(job, { waiting = [], running = [], estimates = {}, decision, now = Date.now() }) {
  if (decision.admit.includes(job.id)) return 0
  if (decision.blocked[job.id] !== 'queue') return null
  const left = running.map(r => remaining(r, estimates, now))
  if (!job.heavy) return left.length ? Math.min(...left) : 0
  const f = decision.free ?? {}
  const busy = [...running.map((j, i) => ({ j, end: left[i] })), ...waiting.filter(w => decision.admit.includes(w.id)).map(j => ({ j, end: estOf(estimates, j).minutes * 60 }))]
  const ahead = [...waiting].sort(inLine).filter(w => w.heavy && w.id !== job.id && inLine(w, job) < 0 && !decision.admit.includes(w.id) && decision.blocked[w.id] !== 'stuck')
  if (ahead.some(w => decision.blocked[w.id] === 'mac')) return null
  let mem = f.memMB ?? Infinity, cpu = f.cpu ?? 0, after = 0
  const cores = f.cores ?? Infinity, perCore = f.perCore ?? 1
  for (const w of [...ahead, job]) {
    const e = estOf(estimates, w)
    const at = [after, ...busy.map(b => b.end).filter(t => t > after)].sort((a, b) => a - b).find(t => {
      const gone = busy.filter(b => b.end <= t), still = busy.filter(b => b.end > t)
      const m = mem + gone.reduce((s, b) => s + estOf(estimates, b.j).memMB, 0)
      const c = cpu - gone.reduce((s, b) => s + estOf(estimates, b.j).cpu, 0) + e.cpu
      const heavyN = still.filter(b => b.j.heavy).length
      return e.memMB <= m && c <= cores * (isBench(w) ? 1 : perCore) && !still.some(b => isBench(b.j)) && !(isBench(w) && heavyN) && (f.maxHeavy == null || heavyN < f.maxHeavy)
    })
    if (at == null) return left.length ? Math.max(...left) : 0
    busy.push({ j: w, end: at + e.minutes * 60 })
    mem -= e.memMB
    cpu += e.cpu
    after = at
  }
  return after || (left.length ? Math.min(...left) : null)
}

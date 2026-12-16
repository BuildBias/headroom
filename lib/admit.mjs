import { roughSpan, span } from './format.mjs'
import { estimateOf } from './estimate.mjs'
import { MEMORY_HISTORY } from './limits.mjs'
import { overdueOf } from './report.mjs'
import { beatAge } from './store.mjs'

export const FALLBACK = { memMB: 500, cpu: 2, minutes: 2, diskMB: 100 }
export const estOf = (estimates, j) => estimateOf(estimates, j.type, j.project) ?? FALLBACK

export const isBench = j => j.type === 'bench'

export const inLine = (a, b) => (b.priority ?? 0) - (a.priority ?? 0) || a.arrivedAt - b.arrivedAt || a.id - b.id

export const floorMB = (m, totalMB) => m?.floorMB ?? Math.round(totalMB * MEMORY_HISTORY.floorFallbackPercent / 100)

export function baseRoom(m, q) {
  const avail = m?.steadyMB ?? m?.availableMB
  if (avail == null || !m?.totalBytes) return null
  const total = m.totalBytes / 2 ** 20
  return avail - floorMB(m, total) - total * q.reserveFreePercent / 100
}

export const charge = (j, memMB) => Math.max(0, memMB - (j.footMB ?? 0))

export function standing(j, estimates, q, now) {
  const usual = estOf(estimates, j).minutes * 60, elapsed = (now - j.startedAt) / 1000
  const age = beatAge(j, now)
  if (age != null) return { state: 'stopped', counted: false, forS: Math.round(age) }
  if (j.quietS != null && j.quietS >= q.stallSeconds) return { state: 'stalled', counted: false, forS: j.quietS }
  if (overdueOf(elapsed, usual, null, q).overdue) return { state: 'overdue', counted: false, overS: Math.round(elapsed - usual) }
  const line = Math.max(q.overdueFactor * usual, q.overdueMinSeconds)
  if (elapsed > usual) return { state: 'late', counted: true, overS: Math.round(elapsed - usual), leftS: Math.max(0, line - elapsed) }
  return { state: 'running', counted: true, leftS: usual - elapsed }
}

export function standingText(s) {
  if (s?.state === 'stopped') return `no heartbeat for ${span(s.forS)}, slot freed`
  if (s?.state === 'stalled') return `stalled ${roughSpan(s.forS)}, slot freed`
  if (s?.state === 'overdue') return `overdue by ${span(s.overS)}, slot freed`
  if (s?.state === 'late') return `over its estimate by ${span(s.overS)}`
  return `about ${span(s?.leftS)} left`
}

export function decide({ waiting = [], running = [], reading, verdict, estimates = {}, limits, now = Date.now() }) {
  const q = limits.queue
  const est = j => estOf(estimates, j)
  const line = [...waiting].sort(inLine)
  const standings = Object.fromEntries(running.map(j => [j.id, standing(j, estimates, q, now)]))
  const counted = running.filter(j => standings[j.id].counted)
  const admit = [], because = {}, blocked = {}, need = {}
  const hold = (j, why, kind) => { because[j.id] = why; blocked[j.id] = kind }
  if (verdict === 'stop') {
    for (const j of line) hold(j, 'the Mac says stop', 'mac')
    return { admit, because, blocked, need, running: standings }
  }
  const m = reading?.memory, cores = reading?.cpu?.cores, freeGB = reading?.disk?.freeGB
  const charges = counted.reduce((s, j) => s + charge(j, est(j).memMB), 0)
  const base = baseRoom(m, q)
  let room = base == null ? null : base - charges
  const swapping = !!m?.swapping
  const diskRoom = freeGB == null ? null : (freeGB - limits.stop.diskFreeGB) * 1000
  const roomAfter = room == null ? null : room + counted.reduce((s, j) => s + Math.max(est(j).memMB, j.footMB ?? 0), 0)
  const diskAfter = diskRoom == null ? null : diskRoom + counted.reduce((s, j) => s + est(j).diskMB, 0)
  const bat = reading?.battery
  const batteryHold = limits.hold?.batteryPercent ?? null
  const batteryLeft = bat?.present && bat.state === 'discharging' && bat.minutesRemaining > 0 ? bat.minutesRemaining : null
  let heavyN = counted.filter(j => j.heavy).length, lightN = counted.length - heavyN
  let cpu = counted.reduce((s, j) => s + est(j).cpu, 0)
  const perCore = limits.light?.overbookedPerCore ?? 1
  let heavyHeld = false, alone = false, starved = null, benchOn = counted.some(isBench)
  const take = (j, why) => {
    admit.push(j.id)
    because[j.id] = why
    if (j.heavy) heavyN++
    else lightN++
    if (isBench(j)) benchOn = true
    cpu += est(j).cpu
    if (room != null) room -= est(j).memMB
  }
  const busy = () => counted.length + admit.length > 0
  line.forEach((j, i) => {
    const e = est(j)
    const age = beatAge(j, now)
    if (age != null) return hold(j, `its headroom run has not checked in for ${span(age)}`, 'stopped')
    if (j.force) return take(j, 'forced')
    let why = null, kind = 'queue', size = false
    const bench = isBench(j)
    const fit = room == null ? null : j.heavy && swapping ? Math.min(room, 0) : room
    if (alone) why = 'a job too big to share is running alone'
    else if (!j.heavy && starved) why = `a heavy ${starved.type} job has waited ${roughSpan(starved.queueWaitedS)} for its turn, later light jobs let it go first`
    else if (j.heavy && heavyHeld) why = 'behind an earlier heavy job'
    else if (j.heavy && benchOn) why = 'a bench is running alone'
    else if (bench && heavyN > 0) why = `${heavyN} heavy job${heavyN === 1 ? '' : 's'} running, a bench runs alone`
    else if (j.heavy && q.maxHeavy != null && heavyN >= q.maxHeavy) why = `${heavyN} heavy job${heavyN === 1 ? '' : 's'} running, at most ${q.maxHeavy} (your setting)`
    else if (!j.heavy && q.maxLight != null && lightN >= q.maxLight) why = `${lightN} light jobs running, at most ${q.maxLight} (your setting)`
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
    else if (e.memMB > fit) { why = `needs ${e.memMB} MB, room for ${Math.max(0, Math.round(fit))} MB${j.heavy && swapping ? ', the Mac is swapping' : ''}`; size = true; kind = busy() ? 'queue' : 'mac'; need[j.id] = { resource: 'memory', needMB: e.memMB, roomMB: Math.round(fit), afterMB: Math.round(roomAfter) } }
    if (why && size && i === 0 && !busy() && verdict !== 'stop') {
      alone = true
      return take(j, `alone: ${why.replace(/^stuck: | even after Headroom jobs end$/g, '')}; nothing else of Headroom's running; ${need[j.id]?.resource === 'memory' ? 'may swap' : 'may run slow'}`)
    }
    if (!why) return take(j, 'fits')
    hold(j, why, kind)
    if (j.heavy && kind !== 'stuck') heavyHeld = true
    if (j.heavy && kind === 'queue' && !starved && (j.queueWaitedS ?? 0) >= q.heavyPatienceSeconds) starved = j
  })
  const total = m?.totalBytes ? m.totalBytes / 2 ** 20 : null
  return {
    admit, because, blocked, need, running: standings,
    free: {
      memMB: room, availableMB: m?.availableMB ?? null, steadyMB: m?.steadyMB ?? m?.availableMB ?? null, steadyWindowS: m?.steadyWindowS ?? null, floorMB: total == null ? null : floorMB(m, total), reserveMB: total == null ? null : total * q.reserveFreePercent / 100,
      chargesMB: charges, swapping, cpu, cores: cores ?? null, perCore, maxHeavy: q.maxHeavy ?? null,
    },
  }
}

export function remaining(job, estimates, now) {
  const e = estOf(estimates, job)
  return Math.max(0, e.minutes * 60 - (now - job.startedAt) / 1000)
}

export function expectedWait(job, { waiting = [], running = [], estimates = {}, decision, now = Date.now() }) {
  if (decision.admit.includes(job.id)) return 0
  if (decision.blocked[job.id] !== 'queue') return null
  const st = decision.running ?? {}
  const counted = running.filter(r => st[r.id]?.counted)
  const left = counted.map(r => Math.max(0, st[r.id].leftS))
  if (!job.heavy) return left.length ? Math.min(...left) : 0
  const f = decision.free ?? {}
  const busy = [...counted.map((j, i) => ({ j, end: left[i] })), ...waiting.filter(w => decision.admit.includes(w.id)).map(j => ({ j, end: estOf(estimates, j).minutes * 60 }))]
  const ahead = [...waiting].sort(inLine).filter(w => w.heavy && w.id !== job.id && inLine(w, job) < 0 && !decision.admit.includes(w.id) && !['stuck', 'stopped'].includes(decision.blocked[w.id]))
  if (ahead.some(w => decision.blocked[w.id] === 'mac')) return null
  let mem = f.memMB ?? Infinity, cpu = f.cpu ?? 0, after = 0
  if (f.swapping) mem = Math.min(mem, 0)
  const cores = f.cores ?? Infinity, perCore = f.perCore ?? 1
  for (const w of [...ahead, job]) {
    const e = estOf(estimates, w)
    const at = [after, ...busy.map(b => b.end).filter(t => t > after)].sort((a, b) => a - b).find(t => {
      const gone = busy.filter(b => b.end <= t), still = busy.filter(b => b.end > t)
      const m = mem + gone.reduce((s, b) => s + Math.max(estOf(estimates, b.j).memMB, b.j.footMB ?? 0), 0)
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

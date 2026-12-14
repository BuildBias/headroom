import { median } from './estimate.mjs'
import { plural, roughSpan, size, span } from './format.mjs'

const x = v => `${v.toFixed(1)}x`
const growth = (name, mb) => (mb == null ? `${name} not measured (folder too large to size quickly)` : mb < 0 ? `${name} shrank ${size(-mb)}` : `${name} grew ${size(mb)}`)

export function tempText(r, keepHours = 24) {
  if (!r.tmpState) return null
  const what = r.tmpFiles ? `left ${r.tmpAtLeast ? 'at least ' : ''}${size(r.tmpLeftMB)} in ${plural(r.tmpFiles, 'temp file')}` : 'left nothing in temp'
  if (r.tmpState === 'removed') return `${what} (removed)`
  if (r.tmpState === 'kept') return `${what}, kept ${keepHours}h at ${r.tmpPath}`
  if (r.tmpState === 'kept, still in use') return `${what}, kept while its processes run and ${keepHours}h after, at ${r.tmpPath}`
  return `${what}, ${r.tmpState} at ${r.tmpPath}`
}

export function diskText(r) {
  if (r.diskPeakMB == null) return 'disk peak not measured'
  const swap = Math.min(r.diskPeakMB, r.diskPeakSwapMB ?? 0)
  return `disk peak ${size(r.diskPeakMB)} (whole Mac${swap > 0 ? `; ${size(swap)} of it swap growth` : ''})`
}

export function diskEffect(freeGB, diskMB, limits) {
  if (freeGB == null || diskMB == null) return { nowGB: freeGB ?? null, atPeakGB: null, crosses: null }
  const atPeakGB = Math.round((freeGB - diskMB / 1000) * 10) / 10
  const crosses = atPeakGB < limits.stop.diskFreeGB ? 'stop' : atPeakGB < limits.light.diskFreeGB ? 'light' : null
  return { nowGB: freeGB, atPeakGB, crosses, limitGB: crosses ? limits[crosses].diskFreeGB : null }
}

export function overdueOf(elapsedS, usualS, guess, q) {
  const overdue = usualS > 0 && elapsedS > q.overdueFactor * usualS && elapsedS >= q.overdueMinSeconds
  return { overdue, elapsedS, usualS, ratio: usualS > 0 ? elapsedS / usualS : null, guess }
}

export const overdueText = (o, verb = 'running') =>
  `${verb} ${Math.floor(o.ratio)}x longer than usual (${roughSpan(o.elapsedS)}, usual ${roughSpan(o.usualS)}${o.guess ? '; usual is a guess' : ''}): it may be stuck in a loop`

export function procList(list, max = 5) {
  const shown = list.slice(0, max).map(p => `${p.name} (pid ${p.pid})`).join(', ')
  return list.length > max ? `${shown} and ${list.length - max} more` : shown
}

export const leftBehind = r => (r.tmpLeftMB == null && r.cwdGrewMB == null ? null : (r.tmpLeftMB ?? 0) + Math.max(0, r.cwdGrewMB ?? 0))

export function warnings(r, { freeGB = null, limits }) {
  const w = []
  if (freeGB != null && freeGB < limits.stop.diskFreeGB) w.push(`free disk now ${freeGB} GB, under the ${limits.stop.diskFreeGB} GB stop limit`)
  else if (freeGB != null && freeGB < limits.light.diskFreeGB) w.push(`free disk now ${freeGB} GB, under the ${limits.light.diskFreeGB} GB light limit`)
  const usual = r.estMinutes * 60
  const guess = !r.estBasis || r.estBasis.startsWith('guess')
  const o = overdueOf(r.durationS, usual * Math.min(limits.queue.maxSlowdown, Math.max(1, r.loadAvg ?? 1)), guess, limits.queue)
  if (r.estMinutes != null && o.overdue) w.push(overdueText(o, 'ran'))
  else if (!guess && usual > 0 && r.durationS > 2 * usual) w.push(`took ${x(r.durationS / usual)} its usual time`)
  if (r.estMemMB != null && r.peakMB > r.estMemMB * 1.1 && r.peakMB > r.estMemMB + 50) w.push(`peak memory ${size(r.peakMB)} above the ${size(r.estMemMB)} estimate`)
  if (r.quietMaxS != null && r.quietMaxS >= limits.queue.stallSeconds) w.push(`looked stalled for ${roughSpan(r.quietMaxS)}`)
  if (r.leftProcs?.length) w.push(`this command left ${r.leftProcs.length} process${r.leftProcs.length === 1 ? '' : 'es'} running: ${procList(r.leftProcs)} (Headroom leaves them alone; headroom board lists them)`)
  if (r.tmpState && !['removed', 'kept'].includes(r.tmpState)) w.push(`temp folder kept on disk: ${r.tmpPath} (headroom residue --clean-headroom-tmp removes it once nothing uses it)`)
  if (r.signal && r.stoppedBy) w.push(`ended by signal ${r.signal} after ${r.stoppedBy} reached headroom run`)
  else if (r.signal) w.push(`ended by signal ${r.signal}, not sent by Headroom`)
  return w
}

export function isInstant(r, q) {
  const usualS = r.estMinutes == null ? null : r.estMinutes * 60
  return r.exitCode != null && r.exitCode !== 0 && !r.stoppedBy && r.durationS != null && usualS > 0 && r.durationS <= q.instantFailSeconds && r.durationS < 0.1 * usualS
}

export const INVITE_NOTE = 'headroom: if the folder is broken for everyone, tell the others: headroom note "<what is broken and until when>"'

export function instantOthersText(others, minutes) {
  const sessions = new Set(others.map(o => o.session ?? `#${o.id}`)).size
  const shown = others.slice(-3).map(o => `#${o.id} session ${o.session ? o.session.slice(0, 8) : 'unknown'}`).join(', ')
  const more = others.length > 3 ? ` and ${others.length - 3} earlier` : ''
  return `${plural(others.length, 'instant failure')} here in the last ${minutes} min from ${plural(sessions, 'session')} (${shown}${more}): likely the folder's state, not only your change`
}

export const instantHereText = (n, minutes) => `${n} runs failed instantly here in the last ${minutes} min: the folder may be mid-edit`

export function endLines(r, ctx) {
  const usual = r.estMinutes == null ? null : `${r.estBasis?.startsWith('guess') ? 'guess' : 'usual'} ${span(r.estMinutes * 60)}`
  const mac = r.loadAvg != null && r.loadAvg > 1 ? `Mac ${x(r.loadAvg)} overbooked` : null
  const note = [usual, mac].filter(Boolean).join('; ')
  const exit = r.exitCode ? `, exit ${r.exitCode}${r.signal ? ` (${r.signal})` : ''}` : ''
  const lines = r.instantFail
    ? [
        `headroom: ${r.type} failed after ${span(r.durationS)}${usual ? ` (${usual})` : ''}: it probably never started; read its first error lines above`,
        r.instantOthers?.length ? `headroom: ${instantOthersText(r.instantOthers, ctx.limits?.queue?.instantFailWindowMinutes ?? 15)}` : null,
        INVITE_NOTE,
      ].filter(Boolean)
    : [`headroom: ${r.type} took ${span(r.durationS)}${note ? ` (${note})` : ''}, peak ${size(r.peakMB)}, ${r.coresUsed ?? '?'} cores, waited ${span(r.waitedS)}${exit}`]
  lines.push(`headroom: ${[diskText(r), tempText(r, ctx.limits?.queue?.tmpKeepHours), growth('folder', r.cwdGrewMB), ...Object.entries(r.watchGrew ?? {}).map(([k, v]) => growth(k, v))].filter(Boolean).join(', ')}`)
  const w = warnings(r, ctx)
  if (w.length) lines.push(`headroom: attention: ${w.join('; ')}`)
  return lines
}

const when = iso => (iso ? iso.slice(0, 16).replace('T', ' ') + 'Z' : '?')
const ms = m => (m == null ? '?' : m < 1000 ? `${m} ms` : `${(m / 1000).toFixed(1)}s`)

export function lastText(list) {
  if (!list.length) return 'no finished runs yet'
  return list.map(r => {
    const head = `#${r.id} ${r.label ? `${r.label}  ` : ''}${r.type}  ${r.project ?? '?'}  ${r.session ? r.session.slice(0, 8) : '-'}  ended ${when(r.endedAt)}  ${r.status}${r.exitCode != null ? ` exit ${r.exitCode}` : ''}${r.signal ? ` (${r.signal})` : ''}${r.stoppedBy ? `, stopped by ${r.stoppedBy} sent to headroom run` : ''}${r.instantFail ? ', failed instantly' : ''}${r.forced ? '  forced' : ''}`
    const load = r.loadStart == null ? 'load not recorded' : `Mac load ${x(r.loadStart)} per core at start, ${x(r.loadAvg ?? r.loadStart)} average`
    const est = r.estMinutes == null ? '' : `; estimate was ${span(r.estMinutes * 60)}, ${size(r.estMemMB)} (${r.estBasis})`
    const quiet = r.quietMaxS ? `, longest quiet ${roughSpan(r.quietMaxS)}` : ''
    const lines = [
      head,
      `  took ${span(r.durationS)}, waited ${span(r.waitedS)}, peak ${size(r.peakMB)}, ${r.coresUsed ?? (r.durationS ? Math.round((r.cpuS / r.durationS) * 10) / 10 : '?')} cores, ${r.cpuS ?? '?'} CPU s${quiet}; ${load}${est}`,
    ]
    if (r.diskPeakMB != null || r.tmpState || r.cwdGrewMB != null) {
      const swap = r.swapGrewMB == null ? 'swap growth unknown' : `swap grew ${size(r.swapGrewMB)} over the run`
      const parts = [diskText(r), swap, tempText(r), growth('folder', r.cwdGrewMB), ...Object.entries(r.watchGrew ?? {}).map(([k, v]) => growth(k, v))]
      const m = r.measureMs ? `; sizing took du ${ms(r.measureMs.duBefore)} + ${ms(r.measureMs.duAfter)}, temp walk ${ms(r.measureMs.walk)}` : ''
      lines.push(`  ${parts.filter(Boolean).join(', ')}${m}`)
    } else lines.push('  disk and leftovers not recorded (older run)')
    if (r.leftProcs?.length) lines.push(`  left running at exit: ${procList(r.leftProcs, 10)}`)
    if (r.overdue) lines.push('  marked overdue while running: far longer than its usual time, it may have been stuck in a loop')
    if (r.instantFail) lines.push('  instant failure: failed within seconds, under 10% of its usual time; it probably never started (left out of estimates)')
    return lines.join('\n')
  }).join('\n')
}

export function typeSummary(type, list, estimate, project = null) {
  const done = list.filter(r => r.status === 'done')
  const ok = done.filter(r => r.exitCode === 0)
  const d = ok.map(r => r.durationS)
  return {
    type, project, runs: list.length, failures: done.length - ok.length, instantFailures: list.filter(r => r.instantFail).length, lost: list.length - done.length,
    medianS: median(d), minS: d.length ? Math.min(...d) : null, maxS: d.length ? Math.max(...d) : null,
    memMB: estimate?.memMB ?? null, diskPeakMB: estimate?.diskMB ?? null,
    leftMB: median(done.map(leftBehind)), estimate: estimate?.basis ?? 'unknown type',
  }
}

export function ledgerText(data) {
  if (!data.length) return 'no finished runs yet'
  const w = Math.min(24, Math.max(7, ...data.map(d => String(d.project ?? '?').length)))
  const head = `type           ${'project'.padEnd(w)} runs failed lost  median   range              memory  disk peak  left  basis`
  return [head, ...data.map(d => [
    d.type.padEnd(14), String(d.project ?? '?').slice(0, w).padEnd(w), String(d.runs).padStart(4), String(d.failures).padStart(6), String(d.lost).padStart(4), span(d.medianS).padStart(7),
    (d.minS == null ? '-' : `${span(d.minS)} to ${span(d.maxS)}`).padEnd(18), size(d.memMB).padStart(7), size(d.diskPeakMB).padStart(10),
    (d.leftMB == null ? '-' : size(d.leftMB)).padStart(6), d.estimate + (d.instantFailures ? `; ${d.instantFailures} failed instantly` : ''),
  ].join(' '))].join('\n')
}

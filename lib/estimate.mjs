import { plural, span } from './format.mjs'

const sorted = xs => xs.filter(x => x != null && !isNaN(x)).sort((a, b) => a - b)

export function percentile(xs, p) {
  const s = sorted(xs)
  return s.length ? s[Math.max(0, Math.ceil((p / 100) * s.length) - 1)] : null
}

export function median(xs) {
  const s = sorted(xs), m = s.length >> 1
  return !s.length ? null : s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2
}

const round = (v, d = 0) => Math.round(v * 10 ** d) / 10 ** d
const top = (xs, n) => (n < 5 ? sorted(xs).at(-1) ?? null : percentile(xs, 90))

export const nonSwap = r => (r.diskPeakMB == null ? null : Math.max(0, r.diskPeakMB - (r.diskPeakSwapMB ?? 0)))

export function estimateFor(type, runs = [], { failed = 0, calm = 1.5 } = {}) {
  const guess = { memMB: type.memMB, cpu: type.cpu, minutes: type.minutes, diskMB: type.diskMB }
  if (!runs.length) return { ...guess, source: 'guess', runs: 0, failed, basis: failed ? `guess (${plural(failed, 'failed run')})` : 'guess' }
  const n = runs.length
  const quiet = runs.filter(r => r.loadAvg != null && r.loadAvg <= calm)
  const load = quiet.length ? null : runs.some(r => r.loadAvg != null) ? 'measured under load' : 'load not recorded'
  const durations = sorted(runs.map(r => r.durationS))
  const disk = top(runs.map(nonSwap), n)
  const footprint = runs.filter(r => r.memBasis === 'footprint')
  const mem = footprint.length ? footprint : runs
  const e = {
    memMB: round(top(mem.map(r => r.peakMB), mem.length) ?? guess.memMB),
    cpu: Math.max(1, round(median(runs.map(r => (r.durationS > 0 ? r.cpuS / r.durationS : 0))) ?? 1, 1)),
    minutes: round(median((quiet.length ? quiet : runs).map(r => r.durationS)) / 60, 2),
    diskMB: disk == null ? guess.diskMB : round(disk),
    source: 'measured',
    runs: n,
    failed,
    minS: durations.length >= 2 ? durations[0] : null,
    maxS: durations.length >= 2 ? durations.at(-1) : null,
    load,
    diskGuessed: disk == null,
  }
  e.basis = [plural(n, 'run'), e.minS != null ? `${span(e.minS)} to ${span(e.maxS)}` : null, load, e.diskGuessed ? 'disk a guess' : null].filter(Boolean).join(', ')
  return e
}

export const projectKey = (type, project) => `${type}/${project ?? ''}`

export function estimates(types, runsByType = {}, opts = {}) {
  const out = {}
  for (const t of [...types.list, types.other]) {
    const projects = runsByType[t.name]?.projects ?? {}
    const count = r => r.n ?? r.ok?.length ?? 0
    const all = Object.values(projects).reduce((s, r) => s + count(r), 0)
    out[t.name] = { heavy: t.heavy, ...estimateFor(t, []), elsewhere: all }
    for (const [p, r] of Object.entries(projects)) {
      if (!r.ok?.length && !r.failed) continue
      out[projectKey(t.name, p)] = { heavy: t.heavy, ...estimateFor(t, r.ok ?? [], { failed: r.failed ?? 0, calm: opts.calm }), project: p, elsewhere: all - count(r) }
    }
  }
  return out
}

export function estimateOf(all, type, project) {
  const own = all?.[projectKey(type, project)]
  if (own?.source === 'measured') return own
  const e = own ?? all?.[type]
  if (!e || !e.elsewhere) return e
  const where = project || 'this project'
  return { ...e, basis: `guess (${e.failed ? `${plural(e.failed, 'failed run')} in ${where}` : `no runs in ${where} yet`}; ${plural(e.elsewhere, 'run')} elsewhere)` }
}

export function slowdown(reading, cap = 5) {
  const c = reading?.cpu
  if (!c?.cores || c.load?.[0] == null) return 1
  return round(Math.min(cap, Math.max(1, c.load[0] / c.cores)), 1)
}

export const adjust = (all, factor) =>
  Object.fromEntries(Object.entries(all).map(([k, e]) => [k, { ...e, usualMinutes: e.usualMinutes ?? e.minutes, minutes: round((e.usualMinutes ?? e.minutes) * factor, 2), factor }]))

export function forecast(e) {
  const f = e.factor ?? 1
  const usual = (e.usualMinutes ?? e.minutes) * 60
  return f > 1 ? `about ${span(usual * f)} (usual ${span(usual)}, Mac ${f.toFixed(1)}x overbooked)` : `about ${span(usual)}`
}

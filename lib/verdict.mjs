const below = (v, x) => v != null && v < x

export function diskFall(freeGB, history = [], now = Date.now(), windowMinutes = 10) {
  if (freeGB == null) return null
  const recent = history.filter(h => h.freeGB != null && h.at <= now && now - h.at <= windowMinutes * 60000)
  if (!recent.length) return null
  const top = recent.reduce((a, b) => (b.freeGB > a.freeGB ? b : a))
  return { gb: Math.round((top.freeGB - freeGB) * 10) / 10, minutes: Math.max(1, (now - top.at) / 60000) }
}

export function judge(r, { stop: S, light: L }, { history = [], now = Date.now() } = {}) {
  const stop = [], light = [], unknown = [], notes = []
  for (const [k, v] of Object.entries(r)) if (v == null && k !== 'gpu') unknown.push(`${k} unknown`)
  const { memory: m, disk: d, battery: b, cpu: c, thermal: t } = r

  if (m) {
    if (m.freePercent == null) unknown.push('memory free unknown')
    if (below(m.freePercent, S.memoryFreePercent)) stop.push(`memory ${m.freePercent}% free`)
    else if (below(m.freePercent, L.memoryFreePercent)) light.push(`memory ${m.freePercent}% free`)
    if (m.pressureLevel != null && m.pressureLevel >= S.pressureLevel) stop.push('memory pressure critical')
    else if (m.pressureLevel != null && m.pressureLevel >= L.pressureLevel) light.push('memory pressure warning')
    if (m.swapUsedMB != null && m.swapUsedMB > L.swapUsedMB) light.push(`swap ${Math.round(m.swapUsedMB)} MB used`)
  }
  if (d) {
    if (below(d.freeGB, S.diskFreeGB)) stop.push(`disk ${d.freeGB} GB free`)
    else if (below(d.freeGB, L.diskFreeGB)) light.push(`disk ${d.freeGB} GB free`)
    const fall = diskFall(d.freeGB, history, now)
    if (fall && fall.gb > L.diskFallGBper10min) {
      const toFloor = (d.freeGB - S.diskFreeGB) / (fall.gb / fall.minutes)
      const why = `disk fell ${fall.gb} GB in 10 min`
      if (toFloor <= S.diskMinutesToFloor) stop.push(`${why}, ${S.diskFreeGB} GB floor in ${Math.max(0, Math.round(toFloor))} min at this rate`)
      else light.push(why)
    }
  }
  if (b?.present && b.state === 'discharging') {
    if (below(b.percent, S.batteryPercent)) stop.push(`battery ${b.percent}% and discharging`)
    else if (below(b.minutesRemaining, S.batteryMinutes)) stop.push(`battery ${b.minutesRemaining} min left`)
  }
  if (c?.cores && c.load?.[1] != null && c.load[1] / c.cores > L.load5PerCore) light.push(`cpu overbooked ${(c.load[1] / c.cores).toFixed(1)}x for 5 minutes: anything started now will crawl`)
  if (c?.perCore != null && c.perCore > L.loadPerCore) {
    if (c.perCore <= L.overbookedPerCore) light.push(`load ${c.load[0]} on ${c.cores} cores`)
    else light.push(`cpu overbooked ${c.perCore.toFixed(1)}x (load ${Math.round(c.load[0])} on ${c.cores} cores): runs will be several times slower, expect timeouts and false test failures`)
  }
  const spin = r.leftovers?.spinningCount ?? 0
  if (spin >= 1) notes.push(`note: ${spin} process${spin === 1 ? '' : 'es'} spinning for over 10 min (headroom procs)`)
  if (below(t?.speedLimit, S.cpuSpeedLimit)) stop.push(`CPU speed limited to ${t.speedLimit}%`)
  else if (below(t?.speedLimit, L.cpuSpeedLimit)) light.push(`CPU speed limited to ${t.speedLimit}%`)

  const blind = !m || m.freePercent == null || !d
  const verdict = stop.length ? 'stop' : light.length || blind ? 'light' : 'go'
  return { verdict, reasons: [...stop, ...light, ...unknown, ...notes] }
}

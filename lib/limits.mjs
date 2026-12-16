import { existsSync, readFileSync } from 'node:fs'
import { configFile } from './paths.mjs'

export const RECENT = { main: 8, sub: 5, hours: 2 }
export const HOLDERS = { top: 3 }
export const MEMORY_HISTORY = { keepDays: 14, gapSeconds: 120, floorPercentile: 90, floorFallbackPercent: 17, settleSeconds: 20 }
export const SHADOW = {
  keepDays: 14,
  lookupSeconds: 60,
  variants: [
    { name: 'measured', estimate: 'measured' },
    { name: 'median', estimate: 'median' },
    { name: 'reserve0', queue: { reserveFreePercent: 0 } },
  ],
}

export const defaults = {
  stop: { batteryPercent: 20, batteryMinutes: 30, diskFreeGB: 5, memoryFreePercent: 10, pressureLevel: 4, cpuSpeedLimit: 70, diskMinutesToFloor: 10 },
  hold: { batteryPercent: null },
  light: { diskFreeGB: 15, memoryFreePercent: 25, swapUsedMB: 4096, pressureLevel: 2, loadPerCore: 1.0, overbookedPerCore: 3, load5PerCore: 4, cpuSpeedLimit: 100, diskFallGBper10min: 1 },
  queue: {
    maxHeavy: null, maxLight: null, reserveFreePercent: 0, pollSeconds: 5, statusEverySeconds: 30, readingMaxAgeSeconds: 5,
    historyEverySeconds: 30, historyKeepHours: 24, sampleSeconds: 2, measuredLastRuns: 50, calmLoadPerCore: 1.5, maxSlowdown: 5,
    ownTmp: true, stallSeconds: 120, overdueFactor: 3, overdueMinSeconds: 300, heavyPatienceSeconds: 300, duSeconds: 4, walkMaxEntries: 200000, walkSeconds: 3,
    tmpKeepHours: 24, stopGraceSeconds: 10, instantFailSeconds: 5, instantFailWindowMinutes: 15,
  },
  watch: [],
  types: {},
}

export const mergeLimits = (base, over = {}) => ({
  stop: { ...base.stop, ...over.stop },
  hold: { ...base.hold, ...over.hold },
  light: { ...base.light, ...over.light },
  queue: { ...base.queue, ...over.queue },
  watch: Array.isArray(over.watch) ? over.watch.filter(w => typeof w === 'string' && w) : base.watch,
  types: { ...base.types, ...over.types },
})

export function loadLimits(file = configFile()) {
  if (!existsSync(file)) return defaults
  try {
    return mergeLimits(defaults, JSON.parse(readFileSync(file, 'utf8')))
  } catch (e) {
    process.stderr.write(`headroom: ignoring headroom.config.json (Headroom's config file is broken, so the defaults apply; fix the file to use it): ${e.message}\n`)
    return defaults
  }
}

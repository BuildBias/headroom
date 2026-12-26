import { readdirSync, readFileSync, rmSync, statSync } from 'node:fs'
import path from 'node:path'
import { cleanText } from './notes.mjs'

export const NOW_DIR = 'now'
export const NAME_LEN = 80
const KEEP_MS = 86400000
const FILE = /^[A-Za-z0-9_-]{1,64}$/
const LINE = /^(\d{1,12}) (\d{1,10}) (.*)\t:$/
const LINE2 = /^(\d{1,12}) (\d{1,10}) ([^\t]*)\t: =([A-Za-z0-9_-]{1,80}) ([A-Za-z0-9_-]{1,80}) ([01])(?: [0-9.]{1,120})?$/

export function decode(raw) {
  for (let k = 0; k <= Math.min(6, raw.length); k++) {
    try {
      const v = JSON.parse(`"${raw.slice(0, raw.length - k)}"`)
      if (typeof v === 'string') return v
    } catch {}
  }
  return raw
}

export function nameOf(raw) {
  const chars = [...cleanText(decode(raw).replace(/�+$/, '')).replace(/\s+/g, ' ')]
  if (!chars.length) return null
  return chars.length > NAME_LEN ? chars.slice(0, NAME_LEN - 1).join('').trimEnd() + '…' : chars.join('')
}

export function parseNames(text) {
  const out = []
  String(text ?? '').split('\n').forEach((l, i) => {
    const m = l.match(LINE)
    if (m) return out.push({ t: +m[1], ppid: +m[2], name: nameOf(m[3]), i })
    const x = l.match(LINE2)
    if (x) out.push({ t: +x[1], ppid: +x[2], name: nameOf(x[3]), i, u: x[4] === '-' ? null : x[4], agentId: x[5] === '-' ? null : x[5], bg: x[6] === '1' })
  })
  return out
}

export function readNames(dir) {
  const out = []
  let files
  try { files = readdirSync(dir) } catch { return out }
  for (const f of files) {
    if (!FILE.test(f)) continue
    try { out.push(...parseNames(readFileSync(path.join(dir, f), 'utf8'))) } catch {}
  }
  return out
}

export function pruneNames(dir, live, now = Date.now()) {
  let files, removed = 0
  try { files = readdirSync(dir) } catch { return 0 }
  for (const f of files) {
    if (!FILE.test(f)) continue
    const file = path.join(dir, f)
    try {
      if (now - statSync(file).mtimeMs < KEEP_MS) continue
      if (parseNames(readFileSync(file, 'utf8')).some(r => live(r.ppid))) continue
      rmSync(file, { force: true })
      removed++
    } catch {}
  }
  return removed
}

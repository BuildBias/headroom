import { createHash } from 'node:crypto'
import { segments } from './types.mjs'
import { cleanText } from './notes.mjs'
import { tx } from './store.mjs'

export const NAME_MAX = 80
export const HINT_MINUTES = 30
const HINT_MS = HINT_MINUTES * 60000
const REDIRECT = /^\d*(?:>>?|<<?|&>>?)$/
const ATTACHED = /^\d*(?:>|<|&>)/
const RUN_FLAGS = new Set(['--force', '--quiet', '--keep-tmp', '--no-own-tmp'])
const RUN_VALUED = new Set(['--type', '--label', '--priority', '--max-wait', '--session'])

export function cleanName(text) {
  if (typeof text !== 'string') return null
  const chars = [...cleanText(text).replace(/\s+/g, ' ')]
  if (!chars.length) return null
  return chars.length > NAME_MAX ? chars.slice(0, NAME_MAX - 1).join('').trimEnd() + '…' : chars.join('')
}

export function keyOf(words) {
  const w = words.filter(x => x !== '')
  if (!w.length) return null
  w[0] = w[0].replace(/^.*\//, '')
  return createHash('sha256').update(w.join('\0')).digest('hex').slice(0, 32)
}

function words(toks) {
  const out = []
  for (let i = 0; i < toks.length; i++) {
    const t = toks[i].text
    if (REDIRECT.test(t)) i++
    else if (!ATTACHED.test(t)) out.push(t)
  }
  return out
}

export function commandKey(command, at) {
  for (const toks of segments(command)) {
    const i = toks.findIndex(t => t.at === at)
    if (i >= 0) return keyOf(words(toks.slice(i)))
  }
  return null
}

export function headroomRunKey(command) {
  for (const toks of segments(command)) {
    const g = toks.findIndex(t => /(?:^|\/)headroom\.mjs$/.test(t.text))
    if (g < 0 || toks[g + 1]?.text !== 'run') continue
    let i = g + 2
    for (; i < toks.length; i++) {
      const t = toks[i].text
      if (t === '--') { i++; break }
      if (t === '--label') return null
      if (RUN_VALUED.has(t)) i++
      else if (!RUN_FLAGS.has(t)) break
    }
    return keyOf(words(toks.slice(i)))
  }
  return null
}

export function saveHint(db, { session, key, description }, now = Date.now()) {
  const name = cleanName(description)
  if (!name || !key || typeof session !== 'string' || !session) return false
  const sid = session.slice(0, 64)
  db.exec('PRAGMA busy_timeout = 200')
  tx(db, () => {
    db.prepare('DELETE FROM hints WHERE at < ? OR (session = ? AND key = ?)').run(now - HINT_MS, sid, key)
    db.prepare('INSERT INTO hints (session, key, description, at) VALUES (?, ?, ?, ?)').run(sid, key, name, now)
  })
  return true
}

export function findHint(db, key, { session = null, mine = null } = {}, now = Date.now()) {
  if (!key) return null
  const list = db.prepare('SELECT session, description FROM hints WHERE key = ? AND at >= ? ORDER BY at DESC, id DESC').all(key, now - HINT_MS)
  if (session) return list.find(h => h.session === session)?.description ?? null
  const own = mine ? list.find(h => h.session === mine) : null
  if (own) return own.description
  return list.length && new Set(list.map(h => h.session)).size === 1 ? list[0].description : null
}

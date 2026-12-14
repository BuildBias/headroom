const E = '(?=\\s|$)'
const NODE = 'node(?: -\\S+)*'

export const SEED = {
  'test-file': {
    heavy: false, memMB: 400, cpu: 1, minutes: 1, diskMB: 100,
    match: [`^${NODE} --test(?: -\\S+)* [^\\s*?\\[-][^\\s*?\\[]*\\.[cm]?[jt]sx?$`],
  },
  'test-suite': {
    heavy: true, memMB: 1500, cpu: 4, minutes: 10, diskMB: 400,
    match: [`^npm (?:run |run-script )?test${E}`, `^npm t${E}`, `^${NODE} --test${E}`],
  },
  'rust-build': {
    heavy: true, memMB: 2500, cpu: 6, minutes: 8, diskMB: 3000,
    match: [`^cargo(?: [+-]\\S+)* (?:build|check|test|clippy|run|b|c|t|r)${E}`, `^(?:npx |pnpm |yarn |cargo |npm exec )?tauri (?:build|dev)${E}`, `^npm run tauri (?:-- )?(?:build|dev)${E}`],
  },
  'browser-sweep': {
    heavy: true, memMB: 1500, cpu: 4, minutes: 10, diskMB: 200,
    match: [`^(?:npx |pnpm exec |yarn )?playwright${E}`],
  },
  bench: {
    heavy: true, memMB: 2500, cpu: 4, minutes: 15, diskMB: 5000,
    match: [`^npm run bench(?::\\S+)?${E}`, `^colima start${E}`, `^docker run${E}`, `^docker(?: |-)compose(?: \\S+)* up${E}`],
  },
  xcode: {
    heavy: true, memMB: 3000, cpu: 6, minutes: 10, diskMB: 3000,
    match: [`^xcodebuild${E}`, `^swift (?:build|test)${E}`],
  },
  install: {
    heavy: false, memMB: 600, cpu: 2, minutes: 2, diskMB: 500,
    match: [`^npm (?:ci|install|i)${E}`, `^pnpm (?:install|i)${E}`, '^yarn(?: install)?(?: --\\S+)*$'],
  },
}

export const OTHER = { name: 'other', heavy: false, memMB: 500, cpu: 2, minutes: 2, diskMB: 100, match: [] }

export function buildTypes(over = {}) {
  const make = (name, t) => ({ ...t, name, heavy: !!t.heavy, match: (t.match ?? []).map(m => (m instanceof RegExp ? m : new RegExp(m))) })
  const added = Object.entries(over).filter(([k]) => !(k in SEED) && k !== 'other').map(([k, t]) => make(k, { ...OTHER, match: [], ...t }))
  const seeded = Object.entries(SEED).map(([k, t]) => make(k, { ...t, ...over[k] }))
  return { list: [...added, ...seeded], other: make('other', { ...OTHER, ...over.other }) }
}

export function segments(cmd) {
  const segs = []
  let toks = [], cur = null, quote = null
  const end = () => { if (cur) toks.push(cur); cur = null }
  const cut = () => { end(); if (toks.length) segs.push(toks); toks = [] }
  const add = (ch, i) => { cur ??= { text: '', at: i }; cur.text += ch }
  for (let i = 0; i < cmd.length; i++) {
    const ch = cmd[i]
    if (quote) {
      if (ch === quote) quote = null
      else if (ch === '\\' && quote === '"' && i + 1 < cmd.length) cur.text += cmd[++i]
      else cur.text += ch
    } else if (ch === '\\') {
      if (cmd[i + 1] === '\n') i++
      else if (i + 1 < cmd.length) add(cmd[++i], i - 1)
    } else if (ch === "'" || ch === '"') {
      cur ??= { text: '', at: i }
      quote = ch
    } else if (ch === '\n') cut()
    else if (/\s/.test(ch)) end()
    else if (';|()'.includes(ch) || (ch === '&' && !/[<>]$/.test(cur?.text ?? ''))) {
      cut()
      if (cmd[i + 1] === ch) i++
    } else add(ch, i)
  }
  cut()
  return segs
}

const WRAPPERS = new Set(['time', 'nohup', 'command', 'exec', 'caffeinate'])

function verb(toks) {
  let i = 0
  const flags = () => { while (i < toks.length && toks[i].text.startsWith('-')) i++ }
  while (i < toks.length) {
    const t = toks[i].text
    if (/^[A-Za-z_]\w*=/.test(t)) i++
    else if (t === 'env' || WRAPPERS.has(t)) { i++; flags() }
    else if (t === 'nice') { i++; if (toks[i]?.text === '-n') i += 2; else flags() }
    else if (t === 'timeout' || t === 'gtimeout') { i++; flags(); i++ }
    else break
  }
  return i
}

function normal(toks, from) {
  const out = []
  for (let i = from; i < toks.length; i++) {
    const t = toks[i].text
    if (/^\d*(?:>>?|<<?|&>>?)$/.test(t)) i++
    else if (!/^\d*(?:>|<|&>)/.test(t)) out.push(out.length ? t : t.replace(/^.*\//, ''))
  }
  return out.join(' ')
}

export function locate(cmd, types = buildTypes()) {
  if (typeof cmd !== 'string' || !cmd.trim()) return null
  const segs = segments(cmd).map(toks => {
    const at = toks.find(t => !/^[A-Za-z_]\w*=/.test(t.text))?.at
    return { text: normal(toks, verb(toks)), at }
  })
  for (const t of types.list) for (const s of segs) if (s.at != null && !ASKING.test(s.text) && t.match.some(re => re.test(s.text))) return { type: t, at: s.at, text: s.text }
  return null
}

const ASKING = /\s(?:--help|-h|--version|-version|-V|--dry|--dry-run|-showBuildSettings|-list)(?:\s|$)/

export const describe = t => ({ type: t.name, heavy: t.heavy, guess: { memMB: t.memMB, cpu: t.cpu, minutes: t.minutes, diskMB: t.diskMB } })

export function classify(cmd, types = buildTypes()) {
  const hit = locate(cmd, types)
  return hit ? describe(hit.type) : null
}

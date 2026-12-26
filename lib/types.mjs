const E = '(?=\\s|$)'
const NODE = 'node(?: -\\S+)*'
const PM = '(?:npm|pnpm|yarn|bun)'
const SCRIPT = '(?:run |run-script )?'

export const SEED = {
  'test-file': {
    heavy: false, memMB: 400, cpu: 1, minutes: 1, diskMB: 100,
    match: [`^${NODE} --test(?: -\\S+)* [^\\s*?\\[-][^\\s*?\\[]*\\.[cm]?[jt]sx?$`],
  },
  'test-suite': {
    heavy: true, memMB: 1500, cpu: 4, minutes: 10, diskMB: 400,
    match: [`^${PM} ${SCRIPT}test\\S*${E}`, `^npm t${E}`, `^${NODE} --test${E}`, `^(?:vitest|jest|mocha|pytest)${E}`, `^python3? -m pytest${E}`, `^(?:go|deno) test${E}`],
  },
  'rust-build': {
    heavy: true, memMB: 2500, cpu: 6, minutes: 8, diskMB: 3000,
    match: [`^cargo(?: [+-]\\S+)* (?:build|check|test|clippy|run|b|c|t|r)${E}`, `^(?:npx |pnpm |yarn |cargo |npm exec )?tauri (?:build|dev)${E}`, `^${PM} ${SCRIPT}tauri (?:-- )?(?:build|dev)${E}`],
  },
  'js-build': {
    heavy: true, memMB: 1500, cpu: 4, minutes: 10, diskMB: 400,
    match: [`^${PM} ${SCRIPT}build\\S*${E}`, `^(?:vite|next) build${E}`],
  },
  'jvm-build': {
    heavy: true, memMB: 2500, cpu: 6, minutes: 8, diskMB: 3000,
    match: [`^(?:gradlew?|mvnw?)${E}`],
  },
  'image-build': {
    heavy: true, memMB: 2500, cpu: 6, minutes: 8, diskMB: 3000,
    match: [`^docker (?:buildx )?build${E}`],
  },
  'browser-sweep': {
    heavy: true, memMB: 1500, cpu: 4, minutes: 10, diskMB: 200,
    match: [`^(?:pnpm |yarn )?playwright test${E}`, `^cypress run${E}`],
  },
  bench: {
    heavy: true, memMB: 2500, cpu: 4, minutes: 15, diskMB: 5000,
    match: [`^${PM} ${SCRIPT}bench\\S*${E}`],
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

export function parse(cmd) {
  const out = [], pending = [], n = cmd.length
  const body = i => {
    for (const d of pending.splice(0)) {
      while (i < n) {
        let j = cmd.indexOf('\n', i)
        if (j < 0) j = n
        const line = cmd.slice(i, j)
        i = j + 1
        if ((d.dash ? line.replace(/^\t+/, '') : line) === d.word) break
      }
    }
    return Math.min(i, n)
  }
  const lex = (i, parent, close) => {
    let toks = [], cur = null, slot = out.push(null) - 1
    const end = () => { if (cur) toks.push(cur); cur = null }
    const cut = (sep, next) => {
      end()
      if (toks.length) out[slot] = { toks, parent, sep, next }
      toks = []
      slot = out.push(null) - 1
    }
    const add = (s, at) => { cur ??= { text: '', at }; cur.text += s }
    const sub = (j, to) => lex(j, slot, to)
    while (i < n) {
      const ch = cmd[i], nx = cmd[i + 1]
      if (ch === close) { cut(close, i + 1); return i + 1 }
      if (ch === '\\') {
        if (nx !== '\n' && i + 1 < n) add(nx, i)
        i += 2
      } else if (ch === "'") {
        let j = cmd.indexOf("'", i + 1)
        if (j < 0) j = n
        add(cmd.slice(i + 1, j), i)
        i = j + 1
      } else if (ch === '"') {
        add('', i)
        i++
        while (i < n && cmd[i] !== '"') {
          const c = cmd[i]
          if (c === '\\' && i + 1 < n) {
            const e = cmd[i + 1]
            if (e !== '\n') cur.text += '$`"\\'.includes(e) ? e : c + e
            i += 2
          } else if (c === '$' && cmd[i + 1] === '(' && cmd[i + 2] !== '(') {
            const j = sub(i + 2, ')')
            cur.text += cmd.slice(i, j)
            i = j
          } else if (c === '`') {
            const j = sub(i + 1, '`')
            cur.text += cmd.slice(i, j)
            i = j
          } else { cur.text += c; i++ }
        }
        i++
      } else if (ch === '$' && nx === '(' && cmd[i + 2] === '(') {
        let d = 0, j = i + 1
        for (; j < n; j++) if (cmd[j] === '(') d++; else if (cmd[j] === ')' && --d === 0) break
        add(cmd.slice(i, j + 1), i)
        i = j + 1
      } else if ((ch === '$' || ch === '<' || ch === '>') && nx === '(') {
        const j = sub(i + 2, ')')
        add(cmd.slice(i, j), i)
        i = j
      } else if (ch === '$' && nx === '{') {
        let d = 0, j = i + 1
        for (; j < n; j++) if (cmd[j] === '{') d++; else if (cmd[j] === '}' && --d === 0) break
        add(cmd.slice(i, j + 1), i)
        i = j + 1
      } else if (ch === '`') {
        const j = sub(i + 1, '`')
        add(cmd.slice(i, j), i)
        i = j
      } else if (ch === '#' && !cur) {
        while (i < n && cmd[i] !== '\n') i++
      } else if (ch === '\n') {
        cut('\n', i + 1)
        i = body(i + 1)
      } else if (ch === '<' && nx === '<' && cmd[i + 2] !== '<') {
        end()
        let j = i + 2, word = ''
        const dash = cmd[j] === '-'
        if (dash) j++
        while (cmd[j] === ' ' || cmd[j] === '\t') j++
        while (j < n && !/[\s;&|()<>]/.test(cmd[j])) {
          const c = cmd[j]
          if (c === "'" || c === '"') {
            let k = cmd.indexOf(c, j + 1)
            if (k < 0) k = n
            word += cmd.slice(j + 1, k)
            j = k + 1
          } else if (c === '\\') { word += cmd[j + 1] ?? ''; j += 2 }
          else { word += c; j++ }
        }
        if (word) pending.push({ word, dash })
        i = j
      } else if (/\s/.test(ch)) { end(); i++ }
      else if (ch === '&' && (nx === '>' || /[<>]$/.test(cur?.text ?? ''))) { add(ch, i); i++ }
      else if (';&|()'.includes(ch)) {
        const two = nx === ch || (ch === '|' && nx === '&')
        cut(two ? ch + nx : ch, i + (two ? 2 : 1))
        i += two ? 2 : 1
      } else { add(ch, i); i++ }
    }
    cut('', n)
    return n
  }
  lex(0, null, null)
  for (const s of out) if (s && s.parent != null) s.parent = out[s.parent]
  return out.filter(Boolean)
}

export const segments = cmd => parse(cmd).map(s => s.toks)

const WRAPPERS = new Set(['time', 'nohup', 'command', 'exec', 'caffeinate'])
const KEYWORDS = new Set(['!', '{', 'if', 'then', 'else', 'elif', 'while', 'until', 'do'])
const ASSIGN = /^[A-Za-z_]\w*=/

function verb(toks) {
  let i = 0
  const flags = () => { while (i < toks.length && toks[i].text.startsWith('-')) i++ }
  while (i < toks.length) {
    const t = toks[i].text
    if (ASSIGN.test(t) || KEYWORDS.has(t)) i++
    else if (t === 'env' || WRAPPERS.has(t)) { i++; flags() }
    else if (t === 'nice') { i++; if (toks[i]?.text === '-n') i += 2; else flags() }
    else if (t === 'timeout' || t === 'gtimeout') { i++; flags(); i++ }
    else break
  }
  return i
}

function start(toks) {
  let i = 0
  while (i < toks.length) {
    const t = toks[i].text
    if (ASSIGN.test(t) || KEYWORDS.has(t) || t === 'exec' || t === 'command') i++
    else if (t === 'time') { i++; while (i < toks.length && toks[i].text.startsWith('-')) i++ }
    else break
  }
  return toks[i]?.at
}

function words(toks, from) {
  const out = []
  for (let i = from; i < toks.length; i++) {
    const t = toks[i].text
    if (/^\d*(?:>>?|<{1,3}|&>>?)$/.test(t)) i++
    else if (!/^\d*(?:>|<|&>)/.test(t)) out.push(out.length || /^[A-Za-z_]\w*=/.test(t) ? t : t.replace(/^.*\//, ''))
  }
  return out
}

function bare(w) {
  let i
  if (['npx', 'bunx', 'pnpx'].includes(w[0])) i = 1
  else if (['pnpm', 'yarn'].includes(w[0]) && ['dlx', 'exec'].includes(w[1])) i = 2
  else if (w[0] === 'npm' && ['exec', 'x'].includes(w[1])) i = 2
  else return w
  while (i < w.length && w[i].startsWith('-')) {
    if (w[i++] === '--') break
    if (['-p', '--package'].includes(w[i - 1])) i++
  }
  return i < w.length ? [w[i].replace(/^.*\//, ''), ...w.slice(i + 1)] : w
}

const PRINTS = new Set(['echo', 'printf', 'grep', 'egrep', 'fgrep', 'rg', 'ag', 'cat', 'sed', 'awk', 'head', 'tail', 'jq', 'tee', 'wc'])
const prints = w => PRINTS.has(w[0]) || (w[0] === 'git' && ['commit', 'tag', 'notes'].includes(w[1])) || (w[0] === 'gh' && ['pr', 'issue', 'release', 'api'].includes(w[1]))

const ASKING = /\s(?:--help|-h|--version|-version|-V|--dry|--dry-run|-showBuildSettings|-list)(?:\s|$)/

export function locate(cmd, types = buildTypes()) {
  if (typeof cmd !== 'string' || !cmd.trim()) return null
  const segs = parse(cmd)
  const info = new Map(segs.map(s => {
    const w = words(s.toks, verb(s.toks))
    return [s, { text: w.join(' '), bare: bare(w).join(' '), at: start(s.toks), prints: prints(w) }]
  }))
  const quiet = s => { for (let p = s.parent; p; p = p.parent) if (info.get(p).prints) return true; return false }
  const live = segs.filter(s => info.get(s).at != null && !quiet(s) && !ASKING.test(` ${info.get(s).bare}`))
  const typeOf = s => types.list.find(t => t.match.some(re => re.test(info.get(s).bare)))
  const hits = live.filter(typeOf).length
  for (const t of types.list) for (const s of live) {
    const x = info.get(s)
    if (t.match.some(re => re.test(x.bare))) return { type: t, at: x.at, text: x.text, nested: s.parent != null, hits }
  }
  return null
}

export const describe = t => ({ type: t.name, heavy: t.heavy, guess: { memMB: t.memMB, cpu: t.cpu, minutes: t.minutes, diskMB: t.diskMB } })

export function classify(cmd, types = buildTypes()) {
  const hit = locate(cmd, types)
  return hit ? describe(hit.type) : null
}

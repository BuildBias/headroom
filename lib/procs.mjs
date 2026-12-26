import path from 'node:path'
import { roughSpan, size, span } from './format.mjs'
import { QUIET_S, cutText, stale } from './sessions.mjs'

export const PROCS_ARGS = ['-Ao', 'pid,ppid,pgid,etime,time,pcpu,rss,comm']
const LONG = new Set(['node', 'cargo', 'rustc', 'postgres', 'sh', 'zsh', 'bash', '-zsh', '-bash', '-sh'])
const SHELLS = new Set(['sh', 'zsh', 'bash', 'dash', 'fish', '-zsh', '-bash', '-sh'])
export const AGENTS = { claude: 'claude', codex: 'codex', 'codex-code-mode-host': 'codex' }

export const cut = n => path.basename(String(n ?? '?')).replace(/^(npm|npx|pnpm|yarn|node|bun|deno|python3?|ruby|sh|bash|zsh)\s.*$/, '$1').slice(0, 60)
const spins = (r, after = 600, share = 0.8) => r.ageS > after && r.cpuS != null && r.cpuS >= share * r.ageS
const round1 = v => Math.round(v * 10) / 10

function childrenOf(rows) {
  const kids = new Map()
  for (const r of rows) if (r.ppid !== r.pid) kids.set(r.ppid, [...(kids.get(r.ppid) ?? []), r])
  return kids
}

export function agentProcs(rows) {
  const kids = childrenOf(rows)
  const keep = new Map()
  const todo = rows.filter(r => AGENTS[cut(r.name)])
  while (todo.length) {
    const r = todo.pop()
    if (keep.has(r.pid)) continue
    keep.set(r.pid, r)
    todo.push(...(kids.get(r.pid) ?? []))
  }
  return [...keep.values()].sort((a, b) => a.pid - b.pid)
    .map(({ pid, ppid, ageS, cpuS, pcpu, rssMB, name }) => ({ pid, ppid, ageS, cpuS, pcpu, rssMB, name: cut(name) }))
}

function group(list, name, extra) {
  return {
    name, count: list.length, mb: list.reduce((s, r) => s + (r.rssMB ?? 0), 0), cpu: round1(list.reduce((s, r) => s + (r.pcpu ?? 0), 0)),
    oldestS: list.length ? Math.max(...list.map(r => r.ageS ?? 0)) : null, ...extra,
  }
}

export const NAME_WINDOW = [-2, 10]

export function pairUp(recs, tops, [lo, hi] = NAME_WINDOW) {
  const R = [...recs].sort((a, b) => a.t - b.t || a.i - b.i)
  const T = [...tops].sort((a, b) => a.start - b.start || a.pid - b.pid)
  const zero = [0, 0], f = R.map(() => [])
  const at = (i, j) => (i < 0 || j < 0 ? zero : f[i][j])
  const better = (a, b) => a[0] > b[0] || (a[0] === b[0] && a[1] < b[1])
  R.forEach((r, i) => T.forEach((top, j) => {
    const up = at(i - 1, j), left = at(i, j - 1)
    let b = better(up, left) ? up : left
    const d = top.start - r.t
    if (d >= lo && d <= hi) {
      const p = at(i - 1, j - 1), c = [p[0] + 1, p[1] + Math.abs(d - 0.5)]
      if (better(c, b)) b = c
    }
    f[i][j] = b
  }))
  const pairs = new Map()
  for (let i = R.length - 1, j = T.length - 1; i >= 0 && j >= 0;) {
    if (f[i][j] === at(i - 1, j)) i--
    else if (f[i][j] === at(i, j - 1)) j--
    else {
      pairs.set(T[j].pid, R[i])
      i--
      j--
    }
  }
  return pairs
}

function nameTops(trees, byPid, names, atS) {
  const named = new Map(), mine = new Map(trees.map(t => [t, []])), free = new Map(trees.map(t => [t, []]))
  if (atS == null || !names.length) return { named, mine, free }
  const startOf = r => r.start ?? (r.ageS == null ? null : atS - r.ageS)
  const inWindow = (top, n) => top.start - n.t >= NAME_WINDOW[0] && top.start - n.t <= NAME_WINDOW[1]
  const owner = new Map()
  for (const t of trees) for (const p of t.chainPids) owner.set(p, t)
  const loose = []
  for (const n of names) {
    const p = byPid.get(n.ppid)
    if (!p) {
      if (n.u === undefined) loose.push(n)
      continue
    }
    if (startOf(p) != null && startOf(p) > n.t + 2) continue
    let t = null
    for (let q = p, hop = 0; q && !t && hop < 64; q = byPid.get(q.ppid), hop++) t = owner.get(q.pid) ?? null
    if (t) mine.get(t).push(n)
  }
  const all = []
  for (const t of trees) {
    const tops = t.desc.filter(d => t.chainPids.has(d.r.ppid) && startOf(d.r) != null).map(d => ({ pid: d.r.pid, start: startOf(d.r) }))
    const pairs = pairUp(mine.get(t), tops)
    for (const [pid, n] of pairs) named.set(pid, n)
    const left = tops.filter(x => !pairs.has(x.pid))
    free.set(t, left)
    all.push(...left)
  }
  const fits = loose.map(n => all.filter(x => inWindow(x, n)))
  loose.forEach((n, i) => {
    if (fits[i].length !== 1) return
    const x = fits[i][0]
    if (!named.has(x.pid) && fits.every((o, k) => k === i || !o.includes(x))) named.set(x.pid, n)
  })
  return { named, mine, free }
}

function counted(list) {
  const by = new Map()
  for (const r of list) {
    const n = cut(r.name).replace(/^-/, '')
    by.set(n, (by.get(n) ?? 0) + 1)
  }
  return [...by].map(([name, count]) => ({ name, count }))
}

const LOOP_S = 120
const ranFor = (job, atS, ageS) => atS == null || !job?.startedAt ? ageS : Math.max(0, Math.round(atS - job.startedAt / 1000))
const isLoop = (rs, ageS) => ageS > LOOP_S && rs.some(r => cut(r.name) === 'sleep') && rs.every(r => cut(r.name) === 'sleep' || SHELLS.has(cut(r.name)))
const headroomOf = job => (job ? { jobId: job.id, type: job.type, label: job.label ?? null, state: job.state } : null)

export function pickSession(list, chainPids) {
  let best = null
  for (const f of list) {
    if (!f.ppids.some(p => chainPids.has(p))) continue
    if (!best || (f.lastT ?? 0) > (best.lastT ?? 0)) best = f
  }
  return best
}

export function agents(rows, jobs = [], { names = null, at = null, sessions = [], recent = null } = {}) {
  const byPid = new Map(rows.map(r => [r.pid, r]))
  const kids = childrenOf(rows)
  const kind = r => (r ? AGENTS[cut(r.name)] : undefined)
  const atS = at == null ? null : at / 1000
  const facts = new Map(sessions.map(s => [s.sid, s]))
  const records = names ?? sessions.flatMap(s => s.records ?? [])
  const jobAt = new Map()
  for (const j of jobs) for (const p of [j.pid, j.childPid]) if (p) jobAt.set(p, j)
  const roots = rows.filter(r => kind(r) && kind(byPid.get(r.ppid)) !== kind(r))
  const trees = roots.map(root => {
    const k = kind(root)
    const chain = [], desc = [], seen = new Set()
    const todo = [[root, true, null]]
    while (todo.length) {
      const [r, inChain, job] = todo.pop()
      if (seen.has(r.pid)) continue
      seen.add(r.pid)
      if (inChain) chain.push(r)
      else desc.push({ r, job })
      for (const c of kids.get(r.pid) ?? []) {
        const same = inChain && kind(c) === k
        todo.push([c, same, same ? null : jobAt.get(c.pid) ?? job])
      }
    }
    return { root, k, chain, desc, chainPids: new Set(chain.map(r => r.pid)) }
  })
  const { named, mine, free } = nameTops(trees, byPid, records, atS)
  const out = trees.map(tree => {
    const { root, k, chain, desc, chainPids } = tree
    const descAt = new Map(desc.map(d => [d.r.pid, d]))
    const topOf = new Map()
    for (const d of desc) {
      const n = named.get(d.r.pid)
      if (n && chainPids.has(d.r.ppid)) topOf.set(n, d.r)
    }
    const recs = mine.get(tree) ?? []
    const modeOf = n => {
      if (n.u === undefined) return 'legacy'
      const f = facts.get(n.sid)
      if (n.bg || !n.u || !f || f.firstEventT == null || f.firstEventT > n.t) return 'live'
      return 'fg'
    }
    const open = recs.filter(n => modeOf(n) === 'fg' && !facts.get(n.sid).ends.has(n.u))
    const waitingFg = open.filter(n => !topOf.has(n))
    if (waitingFg.length === 1) {
      const n = waitingFg[0]
      const fit = (free.get(tree) ?? []).filter(x => x.start >= n.t - 2 && !named.has(x.pid))
      if (fit.length === 1) topOf.set(n, byPid.get(fit[0].pid))
    }
    const shown = []
    for (const n of recs) {
      const mode = modeOf(n)
      const top = topOf.get(n) ?? null
      if (mode === 'legacy' && (!n.name || !top)) continue
      if (mode === 'live' && !top) continue
      if (mode === 'fg') {
        const f = facts.get(n.sid)
        if (f.ends.has(n.u)) continue
        if (!top && stale(n, f, recs.filter(r => r.sid === n.sid), atS)) continue
      }
      shown.push({ n, top })
    }
    for (const [n, top] of topOf) if (n.u === undefined && n.name && !recs.includes(n)) shown.push({ n, top })
    const cmdOf = new Map(), cmds = []
    for (const { n, top } of shown) {
      const c = { n, top, list: [] }
      cmds.push(c)
      const todo = top ? [top.pid] : []
      while (todo.length) {
        const p = todo.pop()
        if (cmdOf.has(p) || !descAt.has(p)) continue
        cmdOf.set(p, c)
        c.list.push(descAt.get(p))
        todo.push(...(kids.get(p) ?? []).map(x => x.pid))
      }
      const rs = c.list.map(d => d.r)
      c.ageS = top ? top.ageS : atS == null ? null : Math.max(0, Math.round(atS - n.t))
      c.loop = !!top && isLoop(rs, c.ageS ?? 0)
    }
    const inDesc = new Set(desc.map(d => d.r.pid))
    const isLoopSleep = d => !d.job && (!cmdOf.has(d.r.pid) || cmdOf.get(d.r.pid).loop) && cut(d.r.name) === 'sleep' && inDesc.has(d.r.ppid) && SHELLS.has(cut(byPid.get(d.r.ppid)?.name))
    const sleeps = desc.filter(isLoopSleep)
    const shells = new Set(sleeps.map(d => d.r.ppid))
    const loopShells = [...shells].map(p => byPid.get(p))
    const loops = {
      count: sleeps.length, shell: loopShells.length ? cut(loopShells[0].name).replace(/^-/, '') : null,
      oldestS: loopShells.length ? Math.max(...loopShells.map(s => s.ageS ?? 0)) : null,
      mb: [...sleeps.map(d => d.r), ...loopShells].reduce((s, r) => s + (r.rssMB ?? 0), 0),
    }
    const plain = new Map(), gated = new Map()
    for (const d of desc) {
      if (cmdOf.has(d.r.pid)) continue
      if (d.job) {
        const g = gated.get(d.job.id) ?? { job: d.job, list: [] }
        g.list.push(d.r)
        gated.set(d.job.id, g)
      } else if (!isLoopSleep(d) && !shells.has(d.r.pid)) {
        const n = cut(d.r.name).replace(/^-/, '')
        plain.set(n, [...(plain.get(n) ?? []), d.r])
      }
    }
    const groups = [
      ...[...plain].map(([n, list]) => group(list, n)),
      ...[...gated.values()].map(({ job, list }) => {
        const g = group(list, cut((byPid.get(job.childPid) ?? byPid.get(job.pid) ?? list[0]).name), { headroom: headroomOf(job) })
        return { ...g, oldestS: ranFor(job, atS, g.oldestS) }
      }),
    ].sort((a, b) => b.cpu - a.cpu || b.mb - a.mb)
    const commands = cmds.map(({ n, list, ageS, loop }) => {
      const rs = list.map(d => d.r), job = list.find(d => d.job)?.job
      return {
        name: n.name ?? 'command', ageS: ranFor(job, atS, ageS), count: rs.length, mb: rs.reduce((s, r) => s + (r.rssMB ?? 0), 0), cpu: round1(rs.reduce((s, r) => s + (r.pcpu ?? 0), 0)),
        procs: counted(rs), headroom: headroomOf(job), agentId: n.agentId ?? null, loop,
      }
    }).sort((a, b) => (b.ageS ?? 0) - (a.ageS ?? 0))
    const work = desc.filter(d => d.job?.state !== 'waiting').map(d => d.r)
    const f = pickSession(sessions, chainPids)
    const subagents = (f?.subagents ?? []).map(s => ({ ...s, commands: [] }))
    const subAt = new Map(subagents.map(s => [s.id, s]))
    const main = []
    for (const c of commands) {
      if (!c.agentId) { main.push(c); continue }
      let s = subAt.get(c.agentId)
      if (!s) {
        s = { ...(f?.subFacts ? f.subFacts(c.agentId) : { id: c.agentId, description: null, agentType: null, model: null, effort: null, lastActiveS: null, startedS: null }), commands: [] }
        subAt.set(c.agentId, s)
        subagents.push(s)
      }
      s.commands.push(c)
    }
    for (const s of subagents) s.quiet = !s.commands.length && s.lastActiveS != null && s.lastActiveS >= QUIET_S
    const sum = (list, k) => list.reduce((s, d) => s + (d.r[k] ?? 0), 0)
    const done = recent ? recent(f, cmds.map(c => ({ id: c.n.u ?? null, sid: c.n.sid ?? null, agentId: c.n.agentId ?? null, count: c.list.length, mb: sum(c.list, 'rssMB'), cpu: sum(c.list, 'pcpu'), headroom: c.list.some(d => d.job) }))) : null
    for (const s of subagents) s.recent = done?.subs.get(s.id) ?? []
    return {
      kind: k, pid: root.pid, ageS: root.ageS, mb: chain.reduce((s, r) => s + (r.rssMB ?? 0), 0), cpu: round1(chain.reduce((s, r) => s + (r.pcpu ?? 0), 0)),
      idle: desc.length === 0 && !commands.length && !subagents.length && !f?.waiting,
      totals: { procs: work.length, mb: work.reduce((s, r) => s + (r.rssMB ?? 0), 0), cpu: round1(work.reduce((s, r) => s + (r.pcpu ?? 0), 0)) },
      session: f ? f.sid.slice(0, 8) : null, title: f?.title ?? null, project: f?.project ?? null, ended: f?.ended ?? false, waiting: f?.waiting ?? null,
      commands: main, recent: done?.main ?? [], subagents, groups, loops, spinning: desc.filter(d => spins(d.r)).length,
    }
  })
  return out.sort((a, b) => a.idle - b.idle || b.totals.cpu - a.totals.cpu || b.totals.mb - a.totals.mb || a.pid - b.pid)
}

const procNames = list => list.map(p => p.name + (p.count > 1 ? ` x${p.count}` : '')).join(' ')

const WAIT_TEXT = { permission: 'a permission prompt', idle: 'your next message', input: 'an answer' }

function cmdLine(c, pad) {
  const use = c.count ? `${size(c.mb)}, ${Math.round(c.cpu)}% CPU (${procNames(c.procs)})` : 'no process yet (it may wait for a permission prompt)'
  return `${pad}"${c.name}"  ${c.headroom ? `headroom: ${c.headroom.type} (job ${c.headroom.jobId}, ${c.headroom.state})` : 'not through Headroom'}  running ${roughSpan(c.ageS)}, ${use}${c.loop ? ', wait loop: only shells and sleep for over 2m' : ''}`
}

function subLine(s) {
  const what = [s.agentType, [s.model, s.effort].filter(Boolean).join(' ')].filter(Boolean).join(', ')
  const active = s.lastActiveS == null ? 'activity unknown' : `last active ${roughSpan(s.lastActiveS)} ago`
  return `    subagent "${s.description ?? s.id}"${what ? ` (${what})` : ''}  ${active}${s.quiet ? ', quiet: nothing running' : ''}`
}

export function sessionLine(a) {
  const subs = a.subagents ?? []
  const quiet = subs.filter(s => s.quiet).length
  const cmds = (a.commands?.length ?? 0) + subs.reduce((n, s) => n + s.commands.length, 0)
  const parts = [
    a.idle ? 'idle' : `${cmds} command${cmds === 1 ? '' : 's'} running, ${subs.length} subagent${subs.length === 1 ? '' : 's'}${quiet ? ` (${quiet} quiet)` : ''}`,
    a.waiting ? `waiting for ${WAIT_TEXT[a.waiting.kind]} for ${roughSpan(a.waiting.ageS)}` : null,
    a.loops?.count ? `${a.loops.count} wait loop${a.loops.count === 1 ? '' : 's'}` : null,
  ].filter(Boolean)
  return `${a.title ? `"${a.title}"` : `${a.kind} ${a.pid}`}${a.project ? ` in ${a.project}` : ''}${a.title ? ` (${a.kind} ${a.pid})` : ''}: ${parts.join(', ')}`
}

function agentsText(list) {
  const lines = ['agents (Claude Code and Codex sessions, titled when the session has a title; their running commands by the name the agent gave them, subagents and what they run, other processes by name only):']
  if (!list.length) return [...lines, '  none']
  for (const a of list) {
    const head = `${a.kind} (pid ${a.pid})${a.title ? ` "${a.title}"` : ''}${a.project ? ` in ${a.project}` : ''}`
    lines.push(`  ${head}  ${roughSpan(a.ageS)} old, ${size(a.mb)}${a.idle ? ', idle' : `; ${a.totals.procs} process${a.totals.procs === 1 ? '' : 'es'}, ${size(a.totals.mb)}, ${Math.round(a.totals.cpu)}% CPU${a.spinning ? `, ${a.spinning} spinning` : ''}`}`)
    const rows = []
    if (a.waiting) rows.push(`    waiting for you: ${WAIT_TEXT[a.waiting.kind]}, for ${roughSpan(a.waiting.ageS)}`)
    rows.push(...(a.commands ?? []).map(c => cmdLine(c, '    ')))
    for (const s of a.subagents ?? []) rows.push(subLine(s), ...(s.note ? [`      note: ${cutText(s.note, 100)}`] : []), ...s.commands.map(c => cmdLine(c, '      ')))
    if (a.loops.count) rows.push(`    ${a.loops.shell}+sleep x${a.loops.count} waiting loop${a.loops.count === 1 ? '' : 's'}, oldest ${roughSpan(a.loops.oldestS)}`)
    rows.push(...a.groups.map(g => `    ${g.name}${g.count > 1 ? ` x${g.count}` : ''}${g.headroom ? `  headroom: ${g.headroom.type}${g.headroom.label ? ` "${g.headroom.label}"` : ''} (job ${g.headroom.jobId}, ${g.headroom.state})` : ''}  ${size(g.mb)}, ${Math.round(g.cpu)}% CPU, oldest ${roughSpan(g.oldestS)}`))
    lines.push(...rows.slice(0, 16))
    if (rows.length > 16) lines.push(`    and ${rows.length - 16} more`)
  }
  return lines
}

export function parseClock(t) {
  if (!t || !/^(?:\d+-)?[\d:.]*\d$/.test(t)) return null
  const [d, rest] = t.includes('-') ? t.split('-') : [0, t]
  return +d * 86400 + rest.split(':').reverse().reduce((s, v, i) => s + +v * 60 ** i, 0)
}

export function parseProcs(text) {
  return String(text ?? '').split('\n').slice(1).map(l => l.match(/^\s*(\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)\s+([\d.,]+)\s+(\d+)\s+(.+?)\s*$/)).filter(Boolean)
    .map(m => ({
      pid: +m[1], ppid: +m[2], pgid: +m[3], ageS: parseClock(m[4]), cpuS: parseClock(m[5]), pcpu: +m[6].replace(',', '.'),
      rssMB: Math.round(+m[7] / 1024), name: path.basename(m[8]),
    }))
}

export function leftovers(rows, { spinAfterS = 600, spinShare = 0.8, top = 10 } = {}) {
  const byPid = new Map(rows.map(r => [r.pid, r]))
  const spinning = rows.filter(r => spins(r, spinAfterS, spinShare))
    .sort((a, b) => b.cpuS - a.cpuS).map(r => ({ pid: r.pid, name: r.name, ageS: r.ageS, cpuS: r.cpuS, mb: r.rssMB }))
  const shells = new Map()
  for (const r of rows) {
    if (r.name !== 'sleep') continue
    const p = byPid.get(r.ppid)
    const g = shells.get(r.ppid) ?? { pid: r.ppid, name: p?.name ?? 'unknown', ageS: p?.ageS ?? r.ageS, sleeps: 0 }
    g.sleeps++
    shells.set(r.ppid, g)
  }
  const loops = [...shells.values()].sort((a, b) => b.ageS - a.ageS)
  const longLived = rows.filter(r => LONG.has(r.name) && r.ppid !== 1).sort((a, b) => b.ageS - a.ageS).slice(0, top)
    .map(r => ({ pid: r.pid, name: r.name.replace(/^-/, ''), ageS: r.ageS, mb: r.rssMB }))
  const cores = Math.round(spinning.reduce((s, r) => s + r.cpuS / r.ageS, 0) * 10) / 10
  const ages = [...spinning, ...loops].map(r => r.ageS)
  const oldestS = ages.length ? Math.max(...ages) : null
  const summary = `${spinning.length} spinning (${cores.toFixed(1)} cores), ${loops.length} waiting loop${loops.length === 1 ? '' : 's'}${oldestS == null ? '' : `, oldest ${span(oldestS)}`}`
  return { summary, spinningCount: spinning.length, cores, loopCount: loops.length, oldestS, spinning, loops, longLived }
}

export function procsText(d) {
  const lines = [d.summary]
  lines.push('spinning (alive over 10 min, CPU time at least 80% of age: a full core the whole time):')
  lines.push(...(d.spinning.length ? d.spinning.map(r => `  ${r.name} (pid ${r.pid})  ${span(r.ageS)} old, ${span(r.cpuS)} CPU, ${size(r.mb)}`) : ['  none']))
  lines.push('waiting loops (shells with a sleep child; a pile of these means forgotten wait loops):')
  lines.push(...(d.loops.length ? d.loops.slice(0, 15).map(g => `  ${g.name} (pid ${g.pid})  ${g.sleeps} sleep${g.sleeps === 1 ? '' : 's'}, running ${roughSpan(g.ageS)}`) : ['  none']))
  if (d.loops.length > 15) lines.push(`  and ${d.loops.length - 15} more`)
  lines.push('long-lived node, cargo, rustc, postgres and shells (parent not launchd):')
  lines.push(...(d.longLived.length ? d.longLived.map(r => `  ${r.name} (pid ${r.pid})  ${span(r.ageS)} old, ${size(r.mb)}`) : ['  none']))
  if (d.agents) lines.push(...agentsText(d.agents))
  lines.push('Headroom only reports these; it stops nothing.')
  return lines.join('\n')
}

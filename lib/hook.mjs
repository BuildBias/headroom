import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { locate } from './types.mjs'
import { decide, expectedWait, remaining } from './admit.mjs'
import { adjust, estimateOf, forecast, slowdown } from './estimate.mjs'
import { instantFails, latest, loadEstimates, open, queue } from './store.mjs'
import { readDisk } from './read.mjs'
import { diskEffect, instantHereText } from './report.mjs'
import { active, noteLines } from './notes.mjs'
import { gb, size, span, who } from './format.mjs'
import { commandKey, headroomRunKey, saveHint } from './hints.mjs'

export const HEADROOM = fileURLToPath(new URL('../headroom.mjs', import.meta.url))
export const HOOKS = fileURLToPath(new URL('../hooks', import.meta.url))

export const stuckText = n => `stuck: needs ${gb(n.needMB)}${n.resource === 'disk' ? ' disk' : ''}, ${n.resource === 'disk' ? 'free above the floor' : 'room'} ${gb(n.afterMB)} even after Headroom jobs end`
export const usual = e => `${forecast(e)} and ${size(e.memMB)}; estimate: ${e.basis}`
export const HOOK_KEYWORDS = ['npm t', 'npm run', 'npm exec', '--test', 'test.mjs', 'cargo', 'tauri', 'bench', 'xcodebuild', 'swift ', 'docker', 'colima',
  'playwright', 'npm ci', 'npm i', 'pnpm ', 'yarn']
export const hookSees = command => !command.includes('headroom.mjs') && HOOK_KEYWORDS.some(k => command.includes(k))
export const liveCpu =() => ({ cpu: { cores: os.cpus().length, load: os.loadavg() } })

export function projectOf(cwd, prefix = '') {
  let dir = cwd
  for (const m of prefix.matchAll(/(?:^|&&|;|\(|\|\|)\s*cd\s+(?:"([^"]*)"|'([^']*)'|([^\s;&|)]+))/g)) {
    const to = m[1] ?? m[2] ?? m[3]
    if (to && !/^[~$-]/.test(to)) dir = path.resolve(dir, to)
  }
  return path.basename(dir)
}

export function redirect(command, at, session) {
  const sid = /^[\w-]+$/.test(session ?? '') ? ` --session ${session}` : ''
  return `${command.slice(0, at)}node "${HEADROOM}" run${sid} -- ${command.slice(at)}`.trim()
}

export function answer(input, limits, types) {
  const event = JSON.parse(input)
  const command = event?.tool_input?.command
  if (typeof command === 'string' && command.includes('headroom.mjs')) {
    rememberRun(event, command)
    return null
  }
  const hit = locate(command, types)
  if (!hit) return null
  let db
  try {
    db = open(undefined, 2000)
    const { waiting, running } = queue(db)
    if (!hit.type.heavy && !waiting.length && !running.length) return null
    const now = Date.now()
    const r = latest(db)
    const fresh = r && now - Date.parse(r.at) < 120000
    const estimates = adjust(loadEstimates(db, types, limits), slowdown(fresh ? r.readings : liveCpu(), limits.queue.maxSlowdown))
    const project = projectOf(typeof event.cwd === 'string' && event.cwd ? event.cwd : process.cwd(), command.slice(0, hit.at))
    const e = estimateOf(estimates, hit.type.name, project)
    let freeGB = fresh ? r.readings?.disk?.freeGB : null
    if (freeGB == null) try { freeGB = readDisk().freeGB } catch {}
    const d = diskEffect(freeGB, e.diskMB, limits)
    const me = { id: -1, type: hit.type.name, heavy: hit.type.heavy, project, priority: 0, arrivedAt: now }
    let wait = waiting.length || running.length ? 'unknown' : 'none from other jobs'
    if (fresh) {
      const all = [...waiting, me]
      const decision = decide({ waiting: all, running, reading: r.readings, verdict: r.verdict, estimates, limits, now })
      const w = expectedWait(me, { waiting: all, running, estimates, decision, now })
      const n = decision.need?.[me.id]
      wait = w === 0 ? 'none, it would start now' : decision.blocked[me.id] === 'stuck' && n ? stuckText(n) : w == null ? `unknown (${decision.blocked[me.id] === 'mac' ? "held by the Mac's state: " : ''}${decision.because[me.id]})` : `about ${span(w)}`
    }
    const busy = running.map(j => who(j, `${span(remaining(j, estimates, now))} left`)).join(', ') || 'nothing'
    const queued = waiting.length ? ` (${waiting.slice(0, 3).map(j => who(j)).join(', ')}${waiting.length > 3 ? ' and more' : ''})` : ''
    let notes = [], instant = []
    try {
      const all = active(db, { project, now, notSession: typeof event.session_id === 'string' ? event.session_id : null })
      notes = noteLines(all, all.length > 2 ? 1 : 2, now)
      instant = instantFails(db, project, now - limits.queue.instantFailWindowMinutes * 60000)
    } catch {}
    const head = hit.type.heavy
      ? `Headroom: this is a heavy ${hit.type.name} command (${usual(e)}); agents on this Mac take turns for heavy work.`
      : `Headroom: other jobs are running or queued on this Mac, so this ${hit.type.name} command (${usual(e)}) takes its turn too.`
    const reason = [
      head,
      `Run exactly this instead (keep any cd ... && in front, as shown): ${redirect(command, hit.at, event.session_id)}`,
      `Other Headroom jobs now running: ${busy}; ${waiting.length} waiting${queued}; estimated wait ${wait}${fresh ? '' : ' (no recent reading)'}.`,
      d.crosses ? `Disk (the Mac's state): ${d.nowGB} GB free now, about ${d.atPeakGB} GB at its peak (${size(e.diskMB)}), under the ${d.limitGB} GB ${d.crosses} limit.` : null,
      instant.length >= 2 ? `${instantHereText(instant.length, limits.queue.instantFailWindowMinutes)}.` : null,
      ...notes,
      `If the wait plus ${span(e.minutes * 60)} could exceed your command timeout, start it as a background command and check on it later.`,
      'Headroom never stops or kills your commands; if your own command timeout hits, the run is stopped with it and recorded (headroom last).',
      'You decide: add --force after "run" to start now regardless (not possible while the Mac says stop).',
    ].filter(Boolean).join('\n')
    try {
      saveHint(db, { session: event.session_id, key: commandKey(command, hit.at), description: event.tool_input.description }, now)
    } catch {}
    return { hookSpecificOutput: { hookEventName: 'PreToolUse', permissionDecision: 'deny', permissionDecisionReason: reason } }
  } finally {
    db?.close()
  }
}

function rememberRun(event, command) {
  let db
  try {
    if (typeof event.tool_input.description !== 'string' || typeof event.session_id !== 'string') return
    const key = headroomRunKey(command)
    if (!key) return
    db = open(undefined, 200)
    saveHint(db, { session: event.session_id, key, description: event.tool_input.description })
  } catch {
  } finally {
    try { db?.close() } catch {}
  }
}

export const PLUGIN_HOOKS = '${CLAUDE_PLUGIN_ROOT}/hooks'
const EVENTS = {
  claude: ['PostToolUse', 'PostToolUseFailure', 'SubagentStart', 'SubagentStop', 'Notification', 'SessionEnd'],
  codex: ['PostToolUse', 'SubagentStart', 'SubagentStop', 'SessionEnd'],
}

export function hookConfig(dir = HOOKS, agent = 'claude') {
  const cmd = (shell, f) => `${shell} "${dir}/${f}"`
  const event = { hooks: [{ type: 'command', command: cmd('bash', 'event.sh'), timeout: 5, async: true }] }
  return {
    hooks: {
      SessionStart: [{ hooks: [{ type: 'command', command: cmd('sh', 'session-start.sh'), timeout: 5 }] }],
      PreToolUse: [{ matcher: agent === 'codex' ? '^Bash$' : 'Bash', hooks: [{ type: 'command', command: cmd('sh', 'pretool.sh'), timeout: 20 }] }],
      ...Object.fromEntries(EVENTS[agent].map(e => [e, [event]])),
    },
  }
}

export function mergeHooks(current, add, dir = HOOKS) {
  const ours = g => Array.isArray(g?.hooks) && g.hooks.some(h => typeof h?.command === 'string' && h.command.includes(`"${dir}/`))
  const hooks = {}
  for (const [event, groups] of Object.entries(current?.hooks ?? {})) {
    const kept = Array.isArray(groups) ? groups.filter(g => !ours(g)) : groups
    if (!Array.isArray(kept) || kept.length) hooks[event] = kept
  }
  for (const [event, groups] of Object.entries(add.hooks)) hooks[event] = [...(hooks[event] ?? []), ...groups]
  return { ...current, hooks }
}

export function installText() {
  return [
    'Add to ~/.claude/settings.json (merge into an existing "hooks" object if there is one):',
    JSON.stringify(hookConfig(HOOKS, 'claude'), null, 2),
    '',
    'Content for ~/.codex/hooks.json:',
    JSON.stringify(hookConfig(HOOKS, 'codex'), null, 2),
    '',
    'Headroom wrote nothing. Install these yourself.',
  ].join('\n')
}

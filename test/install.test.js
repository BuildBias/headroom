import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { HOOKS, PLUGIN_HOOKS, hookConfig, mergeHooks } from '../lib/hook.mjs'
import { BIN } from './bin.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
const SID = '5e5510aa-1234-4cde-9abc-1234567890ab'
let dir

before(() => { dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-install-')) })
after(() => rmSync(dir, { recursive: true, force: true }))

const fresh = name => {
  const p = path.join(dir, name)
  mkdirSync(p, { recursive: true })
  return p
}
const clean = extra => {
  const env = { ...process.env, HEADROOM_NODE: '/nonexistent/node', HEADROOM_NO_FETCH: '1', ...extra }
  for (const k of ['HEADROOM_STATE', 'HEADROOM_CONFIG']) if (!(k in extra)) delete env[k]
  return env
}
const evalIn = (code, env) => {
  const r = spawnSync(process.execPath, ['--input-type=module', '-e', code], { cwd: ROOT, encoding: 'utf8', env: clean(env) })
  assert.equal(r.status, 0, r.stderr)
  return JSON.parse(r.stdout)
}
const appSupport = home => path.join(home, 'Library', 'Application Support', 'Headroom')

test('state lives in Application Support unless HEADROOM_STATE says otherwise', () => {
  const home = fresh('home')
  const code = `import { stateDir } from './lib/store.mjs'; console.log(JSON.stringify(stateDir()))`
  assert.equal(evalIn(code, { HOME: home }), appSupport(home))
  assert.equal(evalIn(code, { HOME: home, HEADROOM_STATE: path.join(dir, 'elsewhere') }), path.join(dir, 'elsewhere'))
})

test('config is read from the state folder first, then beside headroom.mjs, HEADROOM_CONFIG over both', () => {
  const state = fresh('cfg-state')
  const code = `import { configFile } from './lib/paths.mjs'; import { loadLimits } from './lib/limits.mjs'; console.log(JSON.stringify([configFile(), loadLimits().stop.diskFreeGB]))`
  const beside = path.join(ROOT, 'headroom.config.json')
  const [none] = evalIn(code, { HEADROOM_STATE: state })
  assert.equal(none, existsSync(beside) ? beside : path.join(state, 'headroom.config.json'))
  writeFileSync(path.join(state, 'headroom.config.json'), JSON.stringify({ stop: { diskFreeGB: 77 } }))
  assert.deepEqual(evalIn(code, { HEADROOM_STATE: state }), [path.join(state, 'headroom.config.json'), 77])
  const own = path.join(dir, 'own.json')
  writeFileSync(own, JSON.stringify({ stop: { diskFreeGB: 66 } }))
  assert.deepEqual(evalIn(code, { HEADROOM_STATE: state, HEADROOM_CONFIG: own }), [own, 66])
})

test('hook scripts default to the Application Support state folder', () => {
  const home = fresh('hook-home')
  const state = appSupport(home)
  mkdirSync(state, { recursive: true })
  writeFileSync(path.join(state, 'notes.txt'), 'note from another agent\n')
  const start = spawnSync('sh', [path.join(ROOT, 'hooks/session-start.sh')], { timeout: 120000, encoding: 'utf8', env: clean({ HOME: home }) })
  assert.equal(start.status, 0)
  assert.match(start.stdout, /note from another agent/)
  assert.ok(start.stdout.includes(`node "${HEADROOM}" run -- <command>`))
  const native = clean({ HOME: home, HEADROOM_NODE: '', HEADROOM_BIN: BIN })
  const input = JSON.stringify({ session_id: SID, hook_event_name: 'PreToolUse', tool_input: { command: 'ls', description: 'list' }, tool_use_id: 'toolu_1' })
  assert.equal(spawnSync('sh', [path.join(ROOT, 'hooks/pretool.sh')], { timeout: 120000, input, encoding: 'utf8', env: native }).status, 0)
  assert.deepEqual(readdirSync(path.join(state, 'now')), [SID])
  const ev = JSON.stringify({ session_id: SID, hook_event_name: 'PostToolUse', tool_use_id: 'toolu_1' })
  assert.equal(spawnSync('bash', [path.join(ROOT, 'hooks/event.sh')], { timeout: 120000, input: ev, encoding: 'utf8', env: native }).status, 0)
  assert.deepEqual(readdirSync(path.join(state, 'events')), [SID])
})

test('hooks/hooks.json is the Claude Code hook config, every command points at a file in the repo', () => {
  const file = JSON.parse(readFileSync(path.join(ROOT, 'hooks/hooks.json'), 'utf8'))
  assert.deepEqual(file, hookConfig(PLUGIN_HOOKS, 'claude'))
  const commands = Object.values(file.hooks).flat().flatMap(g => g.hooks.map(h => h.command))
  assert.ok(commands.length >= 8)
  for (const c of commands) {
    const m = c.match(/^(?:sh|bash) "\$\{CLAUDE_PLUGIN_ROOT\}\/(hooks\/[\w-]+\.sh)"(?: \d+)?$/)
    assert.ok(m, c)
    assert.ok(existsSync(path.join(ROOT, m[1])), m[1])
  }
  const state = fresh('every-event')
  for (const [event, groups] of Object.entries(file.hooks)) {
    if (!groups[0].hooks[0].command.includes('event.sh')) continue
    const input = JSON.stringify({ session_id: SID, hook_event_name: event })
    spawnSync('bash', [path.join(ROOT, 'hooks/event.sh')], { timeout: 120000, input, env: clean({ HEADROOM_STATE: state, HEADROOM_NODE: '', HEADROOM_BIN: BIN }) })
    assert.match(readFileSync(path.join(state, 'events', SID), 'utf8').trim().split('\n').at(-1), new RegExp(` ${event}\t:`))
  }
  const plugin = JSON.parse(readFileSync(path.join(ROOT, '.claude-plugin/plugin.json'), 'utf8'))
  const market = JSON.parse(readFileSync(path.join(ROOT, '.claude-plugin/marketplace.json'), 'utf8'))
  assert.equal(plugin.name, 'headroom')
  assert.equal(market.name, 'headroom')
  assert.deepEqual(market.plugins.map(p => [p.name, p.source]), [['headroom', './']])
})

test('install --print codex --into merges Headroom hooks, keeps others, runs twice the same', () => {
  const file = path.join(dir, 'hooks.json')
  const other = { matcher: 'Bash', hooks: [{ type: 'command', command: 'other-tool' }] }
  writeFileSync(file, JSON.stringify({ keep: 1, hooks: { PreToolUse: [other], Stop: [other] } }))
  const run = args => spawnSync(process.execPath, [HEADROOM, 'install', ...args], { encoding: 'utf8', env: clean({}) })
  const once = run(['--print', 'codex', '--into', file])
  assert.equal(once.status, 0, once.stderr)
  const merged = JSON.parse(once.stdout)
  assert.equal(merged.keep, 1)
  assert.deepEqual(merged.hooks.Stop, [other])
  assert.deepEqual(merged.hooks.PreToolUse[0], other)
  assert.equal(merged.hooks.PreToolUse[1].matcher, '^Bash$')
  assert.equal(merged.hooks.Notification, undefined)
  writeFileSync(file, once.stdout)
  assert.deepEqual(JSON.parse(run(['--print', 'codex', '--into', file]).stdout), merged)
  assert.deepEqual(JSON.parse(run(['--print', 'claude']).stdout), hookConfig(HOOKS, 'claude'))
  assert.deepEqual(JSON.parse(run(['--print', 'codex', '--into', path.join(dir, 'none.json')]).stdout), hookConfig(HOOKS, 'codex'))
  writeFileSync(file, once.stdout)
  assert.deepEqual(JSON.parse(run(['--print', 'codex', '--into', file, '--remove']).stdout), { keep: 1, hooks: { PreToolUse: [other], Stop: [other] } })
  writeFileSync(file, '{ broken')
  assert.equal(run(['--print', 'codex', '--into', file]).status, 2)
  assert.equal(run(['--print', '--into', file]).status, 2)
  assert.deepEqual(mergeHooks({}, hookConfig(HOOKS, 'codex')), hookConfig(HOOKS, 'codex'))
})

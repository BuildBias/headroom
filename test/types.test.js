import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { spawnSync } from 'node:child_process'
import { classify, buildTypes, locate, parse, segments } from '../lib/types.mjs'
import { HEADROOM, redirect, wrapped } from '../lib/hook.mjs'
import { PREFIX_CASES, SEED_CASES } from './cases.mjs'

const AGENT = JSON.parse(readFileSync(new URL('./agent-commands.json', import.meta.url), 'utf8'))

const type = c => classify(c)?.type ?? null

test('every seed type', () => {
  for (const [want, cmds] of Object.entries(SEED_CASES)) for (const c of cmds) assert.equal(type(c), want, c)
})

test('shape and seed guesses', () => {
  assert.deepEqual(classify('npm test'), { type: 'test-suite', heavy: true, guess: { memMB: 1500, cpu: 4, minutes: 10, diskMB: 400 } })
  assert.deepEqual(classify('node --test x.test.js'), { type: 'test-file', heavy: false, guess: { memMB: 400, cpu: 1, minutes: 1, diskMB: 100 } })
  assert.equal(classify('cargo build').heavy, true)
  assert.equal(classify('npm ci').heavy, false)
})

test('prefixes', () => {
  for (const [c, want] of PREFIX_CASES) assert.equal(type(c), want, c)
})

test('non-matches', () => {
  for (const c of ['cat package.json', 'git log --grep test', 'ls test', 'echo cargo', 'grep -r bench .', 'echo "npm test"', 'git commit -m "cargo build fix"',
    'rg playwright docs', 'node -e "1"', 'node headroom.mjs status', 'npm run lint', 'cat scripts/build.mjs', 'jq .scripts package.json', 'ls -la', '', '   ', null, undefined, 42])
    assert.equal(classify(c), null, String(c))
})

test('config adds and overrides types', () => {
  const types = buildTypes({ 'test-suite': { memMB: 2000 }, verify: { heavy: true, memMB: 900, match: ['^npm run verify(?=\\s|$)'] } })
  assert.equal(classify('npm test', types).guess.memMB, 2000)
  assert.equal(classify('npm test', types).guess.cpu, 4)
  assert.deepEqual(classify('npm run verify', types), { type: 'verify', heavy: true, guess: { memMB: 900, cpu: 2, minutes: 2, diskMB: 100 } })
  assert.equal(buildTypes({ other: { memMB: 700 } }).other.memMB, 700)
})

test('locate finds where to put headroom run', () => {
  const c = 'cd code && CI=1 npm test | tail'
  const hit = locate(c)
  assert.equal(c.slice(hit.at), 'npm test | tail')
  assert.equal(segments('a "b c" && d\'e\'').map(s => s.map(t => t.text)).join('|'), 'a,b c|de')
})

test('agent commands: type by real shell structure, not by words in text', () => {
  assert.ok(AGENT.length >= 30)
  for (const [c, want, how] of AGENT) {
    const hit = locate(c)
    assert.equal(hit?.type.name ?? null, want, c)
    if (hit) assert.equal(wrapped(c, hit) ? 'wrap' : 'prefix', how, c)
  }
})

const shape = cmd => parse(cmd).map(s => [s.toks.map(t => t.text).join(' '), s.sep, !!s.parent])
const sh = (...args) => spawnSync('/bin/sh', args, { encoding: 'utf8' })

test('the suggested command runs exactly what the agent wrote', () => {
  const run = `node "${HEADROOM}" run --session s1`
  for (const [c, want] of AGENT) {
    if (!want) continue
    const hit = locate(c), full = redirect(c, hit, 's1'), r = full.replace(/ --env \w+/g, ''), w = wrapped(c, hit)
    assert.equal(sh('-n', '-c', full).status, 0, full)
    if (!w) {
      assert.equal(r.replace(`${run} -- `, ''), c, r)
      assert.deepEqual(shape(r).map(([t, ...x]) => [t.replace(`node ${HEADROOM} run --session s1 -- `, ''), ...x]), shape(c), r)
      continue
    }
    const out = sh('-c', `node() { while [ "$1" != -- ]; do shift; done; shift; printf '%s\\0' "$@"; }; cd() { :; }; ${r}`)
    assert.deepEqual(out.stdout.split('\0').slice(0, -1), ['sh', '-c', w.body], r)
    assert.equal(sh('-n', '-c', w.body).status, 0, w.body)
    assert.deepEqual([...shape(w.head.replace(/&&$/, '')), ...shape(w.body)].map(([t, , p]) => [t, p]), shape(c).map(([t, , p]) => [t, p]), r)
    assert.match(r, new RegExp(`^${w.head ? `${w.head} ` : ''}node ".*" run --session s1 --type ${hit.type.name} -- sh -c '`))
  }
})

test('reviewer case: a script that only contains npm test passes through', () => {
  for (const c of ["cat > t.sh <<'EOF'\nnpm test\nEOF", 'echo "npm test" > t.sh', "printf '%s\\n' 'npm test' > t.sh", "tee t.sh <<EOF\nnpm test\nEOF"]) assert.equal(locate(c), null, c)
  const c = "cat > t.sh <<'EOF'\nnpm test\nEOF\nnpm test"
  const hit = locate(c)
  assert.equal(c.slice(hit.at), 'npm test')
  assert.equal(redirect(c, hit, null), `cat > t.sh <<'EOF'\nnpm test\nEOF\nnode "${HEADROOM}" run -- npm test`)
})

test('lexer: quotes, heredocs, comments, substitutions', () => {
  const texts = c => parse(c).map(s => s.toks.map(t => t.text).join(','))
  assert.deepEqual(texts("a 'b c' \"d $(e f) g\" # h\ni <<-X\n\tj\n\tX\nk"), ['a,b c,d $(e f) g', 'e,f', 'i', 'k'])
  assert.deepEqual(texts('a `b` <(c) $((1+2)) ${d:-e} 2>&1 &>/dev/null'), ['a,`b`,<(c),$((1+2)),${d:-e},2>&1,&>/dev/null', 'b', 'c'])
  assert.deepEqual(parse('a && b || c | d; e & f').map(s => s.sep), ['&&', '||', '|', ';', '&', ''])
})

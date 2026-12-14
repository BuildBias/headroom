import { test } from 'node:test'
import assert from 'node:assert/strict'
import { classify, buildTypes, locate, segments } from '../lib/types.mjs'
import { PREFIX_CASES, SEED_CASES } from './cases.mjs'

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

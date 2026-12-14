import { test, before, after } from 'node:test'
import assert from 'node:assert/strict'
import { spawn } from 'node:child_process'
import http from 'node:http'
import { appendFileSync, mkdirSync, mkdtempSync, renameSync, rmSync, statSync, utimesSync, writeFileSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'
import { open } from '../lib/store.mjs'
import { BRIEF_MAX, FIRST_TAIL, KEEP_ROWS, NOTES_KEEP, NOTE_MAX, REPORT_MAX, attachNotes, collect, readWork, refreshSubwork, saveWork, subwork } from '../lib/subwork.mjs'
import { procsText } from '../lib/procs.mjs'

const ROOT = fileURLToPath(new URL('..', import.meta.url))
const HEADROOM = path.join(ROOT, 'headroom.mjs')
const SID = '5e5510aa-1234-4cde-9abc-1234567890ab'
const ID = 'a1b2c3d4e5f6a7b8c'
let dir

before(() => { dir = mkdtempSync(path.join(os.tmpdir(), 'headroom-subwork-')) })
after(() => rmSync(dir, { recursive: true, force: true }))

const j = o => JSON.stringify(o) + '\n'
const user = content => j({ type: 'user', message: { role: 'user', content }, timestamp: '2026-12-10T10:00:00.000Z' })
const meta = content => j({ type: 'user', isMeta: true, message: { role: 'user', content } })
const said = content => j({ type: 'assistant', message: { role: 'assistant', content }, timestamp: '2026-12-10T10:00:01.000Z' })
const text = t => ({ type: 'text', text: t })

function setup(name) {
  const state = path.join(dir, name, 'state'), root = path.join(dir, name, 'projects')
  const folder = path.join(root, '-Users-x-Proj', SID)
  mkdirSync(path.join(folder, 'subagents'), { recursive: true })
  for (const d of ['now', 'events', 'sessions']) mkdirSync(path.join(state, d), { recursive: true })
  writeFileSync(path.join(state, 'sessions', SID), `4000\t${folder}.jsonl\t/Users/me/Proj\n`)
  return { state, root, folder, file: id => path.join(folder, 'subagents', `agent-${id}.jsonl`) }
}

const first = () => user('Find the slow query.\n\nLook in db.js only.') + meta('<system-reminder>ignored</system-reminder>') +
  said([{ type: 'thinking', thinking: 'SECRET_THINKING' }, text('Now the live evidence.'), { type: 'tool_use', id: 't1', name: 'Bash', input: { command: 'SECRET_CMD' } }]) +
  user([{ type: 'tool_result', tool_use_id: 't1', content: 'SECRET_OUTPUT' }]) + 'not json at all\n' + j([1, 2]) + j({ type: 'assistant', message: 'odd' }) +
  said('A string reply.\n\nWith   two paragraphs.')

test('readWork: brief, narration only, a partial last line, then only the appended tail, then a replaced file', () => {
  const { file } = setup('read')
  const f = file(ID)
  writeFileSync(f, first() + '{"type":"assistant","message":{"content":[{"type":"text","text":"half')
  const a = readWork(f)
  assert.equal(a.brief, 'Find the slow query.\n\nLook in db.js only.')
  assert.deepEqual(a.notes, ['Now the live evidence.', 'A string reply. With two paragraphs.'])
  assert.equal(a.report, 'A string reply.\n\nWith   two paragraphs.')
  assert.equal(a.offset, Buffer.byteLength(first()))
  assert.equal(a.done, false)
  assert.doesNotMatch(JSON.stringify(a), /SECRET|half/)
  appendFileSync(f, ' done"}]}}\n' + said([text('Second note.')]) + said([text('Here is the report.'), { type: 'tool_use', name: 'SubagentHandback', input: { message: 'Final report:\n- one\n- two' } }]))
  const b = readWork(f, a)
  assert.equal(b.read, statSync(f).size - a.offset)
  assert.deepEqual(b.notes, ['Now the live evidence.', 'A string reply. With two paragraphs.', 'half done', 'Second note.', 'Here is the report.'])
  assert.equal(b.report, 'Final report:\n- one\n- two')
  assert.equal(b.done, true)
  assert.equal(b.offset, statSync(f).size)
  const c = readWork(f, b)
  assert.deepEqual([c.read, c.notes.length, c.report], [0, 5, b.report])
  const tmp = f + '.new'
  writeFileSync(tmp, user([text('A new brief')]) + said([text('Fresh start.')]))
  renameSync(tmp, f)
  const d = readWork(f, b)
  assert.deepEqual([d.brief, d.notes, d.report, d.done], ['A new brief', ['Fresh start.'], 'Fresh start.', false])
  writeFileSync(f, user('Shrunk'))
  const e = readWork(f, { ...d, ino: d.ino })
  assert.deepEqual([e.brief, e.notes], ['Shrunk', []])
})

test('readWork: cut lengths, last 30 notes, and a big file read only at its tail the first time', () => {
  const { file } = setup('cut')
  const f = file(ID)
  const lines = [user('b'.repeat(BRIEF_MAX + 500))]
  for (let i = 0; i < 40; i++) lines.push(said([text(`note ${i} ` + 'n'.repeat(NOTE_MAX))]))
  lines.push(said([text('r'.repeat(REPORT_MAX + 50))]))
  writeFileSync(f, lines.join(''))
  const a = readWork(f)
  assert.equal([...a.brief].length, BRIEF_MAX)
  assert.ok(a.brief.endsWith('…'))
  assert.equal(a.notes.length, NOTES_KEEP)
  assert.ok(a.notes.every(n => [...n].length <= NOTE_MAX))
  assert.match(a.notes[0], /^note 11 /)
  assert.equal([...a.report].length, REPORT_MAX)
  const big = setup('big').file(ID)
  const pad = said([{ type: 'tool_use', name: 'Read', input: { x: 'p'.repeat(1000) } }])
  writeFileSync(big, user('Big brief') + said([text('early note')]) + pad.repeat(Math.ceil(FIRST_TAIL * 1.5 / pad.length)) + said([text('late note')]))
  const b = readWork(big)
  assert.deepEqual([b.brief, b.notes, b.read <= FIRST_TAIL, b.offset], ['Big brief', ['late note'], true, statSync(big).size])
})

test('refreshSubwork: stores per subagent, skips unchanged files, ends on SubagentStop or quiet, keeps 200 rows', () => {
  const { state, root, file, folder } = setup('store')
  const now = Date.now()
  writeFileSync(file(ID), first())
  writeFileSync(path.join(folder, 'subagents', `agent-${ID}.meta.json`), JSON.stringify({ description: 'Slow query', agentType: 'Explore', model: 'opus', effort: 'medium' }))
  writeFileSync(file('b2b2b2b2b2'), user('Other brief') + said([text('Working on it.')]))
  writeFileSync(file('Bad_Id'), user('x'))
  const old = (now - 700000) / 1000
  writeFileSync(file('c3c3c3c3c3'), user('Quiet brief') + said([text('Gone quiet.')]))
  utimesSync(file('c3c3c3c3c3'), old, old)
  writeFileSync(path.join(state, 'events', SID), `${Math.floor(now / 1000) - 5} 4000 SubagentStart\t: a=${ID} t=Explore\n${Math.floor(now / 1000) - 1} 4000 SubagentStop\t: a=${ID} t=Explore\n${Math.floor(now / 1000) - 1} 4000 SubagentStop\t: a=c3c3c3c3c3\n`)
  const db = open(state)
  const live = p => p === 4000
  assert.equal(refreshSubwork(db, { live, now, root }), 3)
  const w = subwork(db, ID)
  assert.deepEqual({ ...w, notes: w.notes.length }, {
    description: 'Slow query', agentType: 'Explore', model: 'opus', effort: 'medium', brief: 'Find the slow query.\n\nLook in db.js only.', notes: 2,
    report: 'A string reply.\n\nWith   two paragraphs.', startedAt: (Math.floor(now / 1000) - 5) * 1000, endedAt: (Math.floor(now / 1000) - 1) * 1000,
  })
  const o = subwork(db, 'b2b2b2b2b2')
  assert.deepEqual([o.brief, o.notes, o.report, o.endedAt], ['Other brief', ['Working on it.'], null, null])
  assert.equal(subwork(db, 'c3c3c3c3c3').report, 'Gone quiet.')
  assert.equal(subwork(db, 'zzzzzzzzzz'), null)
  assert.equal(subwork(db, 'Bad_Id'), null)
  assert.equal(refreshSubwork(db, { live, now: now + 1000, root }), 0)
  assert.equal(refreshSubwork(db, { live, now: now + 5000, root }), 0)
  appendFileSync(file('b2b2b2b2b2'), said([text('Next step.')]))
  assert.equal(refreshSubwork(db, { live, now: now + 10000, root }), 1)
  assert.deepEqual(subwork(db, 'b2b2b2b2b2').notes, ['Working on it.', 'Next step.'])
  const list = attachNotes(db, [{ subagents: [{ id: 'b2b2b2b2b2', commands: [] }, { id: 'ffffffffff', commands: [] }] }])
  assert.deepEqual(list[0].subagents.map(s => [s.note, s.notesCount]), [['Next step.', 2], [null, 0]])
  const rows = []
  for (let i = 0; i < KEEP_ROWS + 20; i++) rows.push({ id: `z${String(i).padStart(6, '0')}`, session: SID, notes: [], updatedAt: now + 20000 + i, checkedAt: now, offset: 0, mtime: now + 20000 })
  saveWork(db, rows, now + 30000)
  assert.equal(db.prepare('SELECT COUNT(*) AS n FROM subwork').get().n, KEEP_ROWS)
  assert.equal(subwork(db, 'z000000'), null)
  assert.equal(subwork(db, ID), null)
  assert.ok(subwork(db, `z${String(KEEP_ROWS + 19).padStart(6, '0')}`))
  db.close()
})

test('procs text shows the latest note under its subagent, cut to 100', () => {
  const a = { kind: 'claude', pid: 1, ageS: 60, mb: 10, totals: { procs: 0, mb: 0, cpu: 0 }, idle: false, commands: [], groups: [], loops: { count: 0 },
    subagents: [{ id: 'a1', description: 'Look', agentType: 'Explore', lastActiveS: 5, commands: [], note: 'Now the live evidence. ' + 'x'.repeat(200) }, { id: 'a2', description: 'Quiet one', lastActiveS: 5, commands: [], note: null }] }
  const out = procsText({ summary: '', spinning: [], loops: [], longLived: [], spinningCount: 0, loopCount: 0, agents: [a] })
  const line = out.split('\n').find(l => l.includes('note: '))
  assert.match(line, /^ {6}note: Now the live evidence\. x+…$/)
  assert.equal([...line.slice('      note: '.length)].length, 100)
  assert.equal(out.split('\n').filter(l => l.includes('note: ')).length, 1)
})

function get(port, p, { method = 'GET', host = `127.0.0.1:${port}` } = {}) {
  return new Promise((resolve, reject) => {
    const req = http.request({ host: '127.0.0.1', port, path: p, method, setHost: false, headers: { Host: host } }, res => {
      let body = ''
      res.setEncoding('utf8')
      res.on('data', d => { body += d })
      res.on('end', () => resolve({ status: res.statusCode, headers: res.headers, body }))
    })
    req.on('error', reject)
    req.end()
  })
}

test('view: /api/subagent returns one subagent, 404 when unknown, 400 for a bad id, same Host and method rules', async () => {
  const { state, root, file } = setup('view')
  writeFileSync(file(ID), first())
  const db = open(state)
  refreshSubwork(db, { live: p => p === 4000, root })
  db.close()
  const c = spawn(process.execPath, [HEADROOM, 'view', '--port', '0'], { env: { ...process.env, HEADROOM_STATE: state, HEADROOM_CLAUDE_PROJECTS: root, HEADROOM_TMP_ROOT: path.join(dir, 'gtmp'), HEADROOM_VIEW_IDLE_SECONDS: '' }, cwd: dir })
  try {
    const port = await new Promise((resolve, reject) => {
      let out = ''
      c.stdout.on('data', d => { out += d; const m = out.match(/:(\d+)\/\n/); if (m) resolve(+m[1]) })
      c.on('exit', code => reject(new Error(`view exited ${code}`)))
    })
    const r = await get(port, `/api/subagent?id=${ID}`)
    assert.equal(r.status, 200)
    assert.match(r.headers['content-type'], /^application\/json/)
    assert.equal(r.headers['cache-control'], 'no-store')
    assert.ok(r.headers['content-security-policy'])
    assert.deepEqual(Object.keys(JSON.parse(r.body)), ['description', 'agentType', 'model', 'effort', 'brief', 'notes', 'report', 'startedAt', 'endedAt'])
    assert.equal(JSON.parse(r.body).brief, 'Find the slow query.\n\nLook in db.js only.')
    assert.equal((await get(port, '/api/subagent?id=ffffffffffff')).status, 404)
    for (const bad of ['', 'ABCDEFGH', 'abc', 'a'.repeat(41), '..%2Fx', `${ID}%00`]) assert.equal((await get(port, `/api/subagent?id=${bad}`)).status, 400, bad)
    assert.equal((await get(port, '/api/subagent')).status, 400)
    assert.equal((await get(port, `/api/subagent?id=${ID}`, { host: 'evil.example:80' })).status, 403)
    assert.equal((await get(port, `/api/subagent?id=${ID}`, { method: 'POST' })).status, 405)
  } finally {
    c.kill()
  }
})

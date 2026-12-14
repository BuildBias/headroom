import { existsSync, lstatSync, readdirSync, rmSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { median } from './estimate.mjs'
import { entrySize, walk } from './measure.mjs'
import { leftBehind } from './report.mjs'
import { alive, legacyTmpRoot, rows, tmpRoot } from './store.mjs'
import { roughSpan, size } from './format.mjs'

const DAY = 86400000

function list(dir) {
  try {
    return readdirSync(dir, { withFileTypes: true })
  } catch {
    return []
  }
}

const NAME = /^(j\d+-[0-9a-z]+|job-\d+-[0-9a-z]+)$/
const keepS = limits => (limits.queue.tmpKeepHours ?? 24) * 3600

export function keptFolders(db, limits, now = Date.now(), { sized = true } = {}) {
  const active = new Set(db.prepare('SELECT tmp_dir FROM jobs WHERE tmp_dir IS NOT NULL').all().map(j => j.tmp_dir))
  const byPath = new Map()
  for (const r of db.prepare(`SELECT id, type, project, session, cmd, status, ended_at, tmp_path, pgid, left_procs FROM ledger
    WHERE tmp_path IS NOT NULL AND tmp_state IS NOT NULL AND tmp_state != 'removed' ORDER BY id DESC`).all()) if (!byPath.has(r.tmp_path)) byPath.set(r.tmp_path, r)
  const paths = new Set([...byPath.keys()].filter(p => existsSync(p)))
  for (const root of [tmpRoot(), legacyTmpRoot(db.dir)]) for (const e of list(root)) if (e.isDirectory() && NAME.test(e.name)) paths.add(path.join(root, e.name))
  return [...paths].filter(p => NAME.test(path.basename(p))).map(p => {
    const w = sized ? walk(p, { maxEntries: limits.queue.walkMaxEntries, maxMs: limits.queue.walkSeconds * 1000 }) : {}
    const r = byPath.get(p)
    let mtime = null
    try { mtime = lstatSync(p).mtimeMs } catch {}
    const since = r?.ended_at ? Date.parse(r.ended_at) : mtime
    const ageS = since == null ? null : Math.round((now - since) / 1000)
    const procs = [r?.pgid, ...(r?.left_procs ? JSON.parse(r.left_procs).map(x => x.pid) : [])]
    const inUse = active.has(p) ? 'its job is still running' : r && procs.some(pid => alive(pid)) ? 'processes the job started are still alive' : null
    return {
      path: p, mb: w.mb ?? null, files: w.files ?? null, atLeast: w.atLeast ?? null, ageS, inUse,
      removeInS: inUse || ageS == null ? null : Math.max(0, keepS(limits) - ageS), keepS: keepS(limits),
      job: r ? { id: r.id, type: r.type, project: r.project, session: r.session, cmd: r.cmd, status: r.status, endedAt: r.ended_at } : null,
    }
  })
}

export function expire(db, limits, now = Date.now()) {
  const removed = []
  for (const f of keptFolders(db, limits, now, { sized: false })) {
    if (!f.job || f.inUse || f.removeInS !== 0) continue
    try {
      rmSync(f.path, { recursive: true, force: true })
      removed.push(f.path)
    } catch {}
  }
  return removed
}

export function leftByType(db) {
  const by = new Map()
  for (const r of rows(db, "WHERE status IN ('done', 'lost')")) {
    const k = `${r.type}\u0000${r.project ?? '?'}`
    const g = by.get(k) ?? { type: r.type, project: r.project ?? '?', runs: 0, measured: [] }
    g.runs++
    const left = leftBehind(r)
    if (left != null) g.measured.push(left)
    by.set(k, g)
  }
  return [...by.values()].map(g => ({
    type: g.type, project: g.project, runs: g.runs, measuredRuns: g.measured.length,
    totalMB: g.measured.length ? Math.round(g.measured.reduce((a, b) => a + b, 0) * 10) / 10 : null,
    typicalMB: median(g.measured),
  }))
}

export function oldTmp(limits, { dir = os.tmpdir(), now = Date.now(), budgetMs = 10000, top = 10 } = {}) {
  const t0 = Date.now()
  const old = [], skipped = []
  for (const e of list(dir)) {
    if (path.join(dir, e.name) === tmpRoot()) continue
    let s
    try { s = lstatSync(path.join(dir, e.name)) } catch { continue }
    if (now - s.mtimeMs > DAY) old.push({ name: e.name, ageS: Math.round((now - s.mtimeMs) / 1000) })
  }
  const sized = []
  for (const o of old) {
    const left = budgetMs - (Date.now() - t0)
    if (left <= 0) { skipped.push(o.name); continue }
    const w = entrySize(path.join(dir, o.name), { maxEntries: limits.queue.walkMaxEntries, maxMs: Math.min(limits.queue.walkSeconds * 1000, left) })
    if (w) sized.push({ ...o, mb: w.mb, atLeast: w.atLeast })
  }
  return { dir, olderThanDay: old.length, notSized: skipped.length, largest: sized.sort((a, b) => b.mb - a.mb).slice(0, top) }
}

export function clean(db, limits) {
  const removed = [], kept = []
  for (const f of keptFolders(db, limits)) {
    if (f.inUse) { kept.push(f); continue }
    if (!f.job && f.removeInS > 0) { kept.push({ ...f, inUse: `no recorded run and under ${limits.queue.tmpKeepHours ?? 24}h old: it may belong to a Headroom run with another state folder` }); continue }
    try {
      rmSync(f.path, { recursive: true, force: true })
      removed.push(f)
    } catch (e) {
      kept.push({ ...f, inUse: `could not remove: ${e.code ?? e.message}` })
    }
  }
  return { removed, kept }
}

const removal = f => (f.inUse ? `kept: ${f.inUse}` : !f.job ? `not removed automatically (no recorded run); --clean-headroom-tmp removes it once it is ${roughSpan(f.keepS)} old`
  : f.removeInS ? `removed by a Headroom run in about ${roughSpan(f.removeInS)}` : 'removed by the next Headroom run')
const folderLine = f => `  ${f.path}  ${f.atLeast ? 'at least ' : ''}${size(f.mb)} in ${f.files} files, ${roughSpan(f.ageS)} old, ${f.job ? `from #${f.job.id} ${f.job.type} in ${f.job.project ?? '?'} (${f.job.status}): ${f.job.cmd ?? ''}` : 'no recorded run'}; ${removal(f)}`

export function residueText(d) {
  const lines = [`Headroom temp folders on disk (${d.root}):`]
  lines.push(...(d.kept.length ? d.kept.map(folderLine) : ['  none']))
  lines.push('Left behind per type and project (temp leftovers + folder growth, recorded runs only):')
  const measured = d.byType.filter(t => t.measuredRuns)
  lines.push(...(measured.length ? measured.map(t => `  ${t.type}  ${t.project}  ${t.measuredRuns} of ${t.runs} runs measured, ${size(t.totalMB)} total, typical ${size(t.typicalMB)}`) : ['  no measured runs yet']))
  lines.push(`Largest entries directly in ${d.tmp.dir} older than 1 day (${d.tmp.olderThanDay} such entries${d.tmp.notSized ? `, ${d.tmp.notSized} not sized: time budget used up` : ''}):`)
  lines.push(...(d.tmp.largest.length ? d.tmp.largest.map(o => `  ${o.name}  ${o.atLeast ? 'at least ' : ''}${size(o.mb)}, ${roughSpan(o.ageS)} old`) : ['  none']))
  lines.push('Headroom deletes nothing here except its own temp folders: when its runs leave them empty, after queue.tmpKeepHours otherwise, or at once with --clean-headroom-tmp.')
  return lines.join('\n')
}

export const cleanText = c => [
  ...c.removed.map(f => `removed ${f.path} (${size(f.mb)}, ${f.files} files)`),
  ...c.kept.map(f => `kept ${f.path}: ${f.inUse}`),
  ...(c.removed.length || c.kept.length ? [] : ['no Headroom temp folders to remove']),
].join('\n')

export function span(s) {
  if (s == null) return 'unknown'
  s = Math.round(s)
  if (s < 60) return `${s}s`
  if (s < 3600) return `${Math.floor(s / 60)}m${String(s % 60).padStart(2, '0')}s`
  return `${Math.floor(s / 3600)}h${String(Math.floor(s / 60) % 60).padStart(2, '0')}m`
}

export const roughSpan = s => (s == null ? 'unknown' : s < 60 ? `${Math.round(s)}s` : s < 3600 ? `${Math.round(s / 60)}m` : s < 172800 ? `${Math.round(s / 3600)}h` : `${Math.round(s / 86400)}d`)

export const size = mb => (mb == null ? 'unknown' : Math.abs(mb) >= 1000 ? `${(mb / 1000).toFixed(1)} GB` : `${Math.round(mb)} MB`)

export const gb = mb => `${(Math.max(0, mb ?? 0) / 1000).toFixed(1)} GB`

export const who = (j, extra) => {
  const more = [j.session ? `session ${j.session.slice(0, 8)}` : null, extra].filter(Boolean).join(', ')
  return `${j.type}${j.label ? ` "${j.label}"` : ''} in ${j.project ?? '?'}${more ? ` (${more})` : ''}`
}

export const plural =(n, w) => `${n} ${w}${n === 1 ? '' : 's'}`

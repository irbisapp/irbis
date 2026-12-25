const ANSI = /\x1b\[[0-?]*[ -/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[@-Z\\-_]/g
const BAR = /[█▉▊▋▌▍▎▏▓▒░■□━⣿⠿]{4,}|\[[#=\->. ]{8,}\]|^\s*[⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]\s|^\s*\d{1,3}(\.\d+)?%\s*(\||$)/
const ERROR = /\b\w*(Error|Exception)\b(?!s?\s*[:=]?\s*0\b)|\berror(\[|:| TS)|\bERR!|\bFAIL(ED|URE)?\b|^\s*[✖✘●×] |\bpanic(ked)?\b|Traceback|\bfatal:/
const REF = /(?:[\w@.~-]*\/)*[\w@.-]+\.[a-z]{1,5}(?::\d+(?::\d+)?|\(\d+,\d+\))|File "[^"]+", line \d+/i

/** Shortens command output for a model. The first error, every early file:line reference and the last lines always stay. */
export function trimOutput(raw: string, max = 160): string {
  const out: string[] = []; let same = 0
  const flush = () => { if (same > 0) out.push(`[the line above repeated ${same} more time${same === 1 ? '' : 's'}]`); same = 0 }
  for (const l0 of raw.replace(ANSI, '').replace(/\r\n/g, '\n').split('\n')) {
    const l = (l0.includes('\r') ? l0.split('\r').filter(Boolean).at(-1) ?? '' : l0).replace(/[\x00-\x08\x0b-\x1f\x7f]/g, '').trimEnd()
    if (BAR.test(l) && !ERROR.test(l) && !REF.test(l)) continue
    if (l === out.at(-1)) { if (l) same++; continue }
    flush(); out.push(l)
  }
  flush()
  if (out.length <= max) return out.join('\n').trim()
  const keep = new Set<number>(), add = (a: number, b: number) => { for (let i = Math.max(0, a); i < Math.min(out.length, b); i++) keep.add(i) }
  const tail = Math.floor(max * .35), first = out.findIndex(l => ERROR.test(l))
  add(out.length - tail, out.length); if (first >= 0) add(first - 6, first + Math.floor(max * .3))
  for (let i = 0; i < out.length && keep.size < max; i++) if (ERROR.test(out[i]!) || REF.test(out[i]!)) keep.add(i)
  const res: string[] = []; let at = 0
  for (const i of [...keep].sort((a, b) => a - b)) { if (i > at) res.push(`[${i - at} lines cut]`); res.push(out[i]!); at = i + 1 }
  return res.join('\n').trim()
}

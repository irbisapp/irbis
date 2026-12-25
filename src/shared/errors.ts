/** Finds errors in plain terminal text. Pure, so it runs in the interface and in tests. */
export interface DetectedError { start: number; end: number; tool: string; title: string; /** Name of the failing test, without its message */ test?: string; file?: string; line?: number }

const JS_FRAME = /^\s+at .*?\(?((?:file:\/\/)?[^\s():]+\.[cm]?[jt]sx?):(\d+)(?::\d+)?\)?/
const PATH = String.raw`((?:[A-Za-z]:)?[^\s:()'"]+\.[A-Za-z]\w{0,5})`
const clean = (p: string) => p.replace(/^file:\/\//, '').replace(/^\.\//, '')
const internal = (p: string) => /node_modules|^node:|internal\//.test(p)

export function detectErrors(lines: string[]): DetectedError[] {
  const out: DetectedError[] = []
  const at = (i: number) => lines[i] ?? ''
  let i = 0
  while (i < lines.length) {
    const found = python(i) ?? pytest(i) ?? jest(i) ?? vite(i) ?? typescript(i) ?? eslint(i) ?? node(i)
    if (found) { out.push(found); i = Math.max(found.end + 1, i + 1) } else i++
  }
  return out

  function python(i: number): DetectedError | null {
    if (!/^\s*Traceback \(most recent call last\):/.test(at(i))) return null
    let file: string | undefined, line: number | undefined, end = i
    for (let j = i + 1; j < Math.min(lines.length, i + 200); j++) {
      const f = at(j).match(/^\s*File "([^"]+)", line (\d+)/)
      if (f) { if (!/site-packages|lib\/python|<frozen/.test(f[1]!)|| !file) { file = f[1]; line = Number(f[2]) } end = j; continue }
      if (/^\S*(Error|Exception|Warning|Interrupt|Exit|Iteration)\b.*/.test(at(j)) || (/^[A-Za-z_][\w.]*(: .*)?$/.test(at(j)) && j > i + 1)) {
        return { start: i, end: j, tool: 'Python', title: at(j).trim(), file, line }
      }
      if (at(j).trim()) end = j
    }
    return { start: i, end, tool: 'Python', title: 'Python traceback', file, line }
  }

  function pytest(i: number): DetectedError | null {
    const head = at(i).match(/^_{3,} (.+?) _{3,}\s*$/)
    if (head) {
      let end = i, title = head[1]!, file: string | undefined, line: number | undefined
      for (let j = i + 1; j < Math.min(lines.length, i + 300); j++) {
        if (/^_{3,} .+ _{3,}\s*$/.test(at(j)) || /^=+ .*=+\s*$/.test(at(j))) break
        const e = at(j).match(/^E\s+(.+)/); if (e && title === head[1]) title = `${head[1]}: ${e[1]}`
        const loc = at(j).match(/^(\S+\.py):(\d+): /); if (loc) { file = loc[1]; line = Number(loc[2]) }
        if (at(j).trim()) end = j
      }
      return { start: i, end, tool: 'pytest', title, test: head[1], file, line }
    }
    const s = at(i).match(/^(?:FAILED|ERROR) (\S+\.py)(?:::(\S+))?(?: - (.+))?/)
    if (s) return { start: i, end: i, tool: 'pytest', title: [s[2], s[3]].filter(Boolean).join(': ') || at(i), test: s[2], file: s[1] }
    return null
  }

  function jest(i: number): DetectedError | null {
    // Jest: "  ● suite › name"   Vitest: " FAIL  file > suite > name"   node:test: "✖ name (1.2ms)" with a location
    const j = at(i).match(/^\s*● ([^●•\s].*)$/)
    const v = at(i).match(/^\s*(?:FAIL|❯ FAIL)\s+(?:\|[^|]+\|\s+)?(\S+\.[cm]?[jt]sx?)(?: > (.+))?\s*$/)
    const n = at(i).match(/^\s*✖ (.+?)(?: \([\d.]+m?s\))?\s*$/)
    if (!j && !v && !n) return null
    if (n && /^failing tests:?$/.test(n[1]!)) return null
    let end = i, file = v?.[1], line: number | undefined, title = (j?.[1] ?? v?.[2] ?? n?.[1] ?? v?.[1] ?? '').trim(), detail = ''
    for (let k = i + 1; k < Math.min(lines.length, i + 80); k++) {
      if (/^\s*● .+/.test(at(k)) || /^\s*(FAIL|PASS|Test Files|Tests:|Test Suites:)\b/.test(at(k)) || /^\s*[✖✔] /.test(at(k)) || /^⎯{5,}/.test(at(k)) || /^ℹ /.test(at(k))) break
      const fr = at(k).match(JS_FRAME) ?? at(k).match(/^\s*❯ (?:.*\s)?(\S+\.[cm]?[jt]sx?):(\d+)/) ?? at(k).match(/^test at (\S+\.[cm]?[jt]sx?):(\d+)/)
      if (fr && line === undefined && !internal(fr[1]!)) { file = clean(fr[1]!); line = Number(fr[2]) }
      if (!detail && /(Error|expect|Expected)/.test(at(k))) detail = at(k).trim()
      if (at(k).trim()) end = k
    }
    if ((n || j) && end === i) return null
    if (j && !detail && line === undefined) return null // a bullet, not a failing test
    const test = title
    if (detail) title = `${title}: ${detail}`
    return { start: i, end, tool: j ? 'Jest' : v ? 'Vitest' : 'Node test', title, test, file, line }
  }

  function vite(i: number): DetectedError | null {
    if (!/\[vite\].*(error|failed)|\[plugin:vite|^✘ \[ERROR\]|^\s*error during build/i.test(at(i))) return null
    let file: string | undefined, line: number | undefined, end = i
    for (let j = i; j < Math.min(lines.length, i + 25); j++) {
      if (j > i && !at(j).trim() && file) break
      const f = at(j).match(/(?:File:\s*)?(\/?[^\s:()]+\.\w{1,6}):(\d+)(?::\d+)?/)
      if (f && !file && !internal(f[1]!)) { file = clean(f[1]!); line = Number(f[2]) }
      if (at(j).trim()) end = j
    }
    return { start: i, end, tool: 'Vite', title: at(i).trim(), file, line }
  }

  function typescript(i: number): DetectedError | null {
    const m = at(i).match(new RegExp(`^${PATH}(?:\\((\\d+),\\d+\\):|:(\\d+):\\d+ -) error (TS\\d+: .+)`))
    if (!m) return null
    let end = i
    // Indented lines directly under a message explain it.
    while (end + 1 < lines.length && /^\s{2,}\S/.test(at(end + 1))) end++
    return { start: i, end, tool: 'TypeScript', title: m[4]!, file: clean(m[1]!), line: Number(m[2] ?? m[3]) }
  }

  function eslint(i: number): DetectedError | null {
    const m = at(i).match(/^\s+(\d+):(\d+)\s+error\s+(.+?)(?:\s{2,}(\S+))?\s*$/)
    if (!m) return null
    let file: string | undefined
    for (let j = i - 1; j >= Math.max(0, i - 200); j--) {
      if (/^\s+\d+:\d+\s/.test(at(j))) continue
      const f = at(j).trim(); if (/\.[a-z]{1,5}$/i.test(f)) file = f
      break
    }
    return { start: i, end: i, tool: 'ESLint', title: m[4] ? `${m[3]} (${m[4]})` : m[3]!, file, line: Number(m[1]) }
  }

  function node(i: number): DetectedError | null {
    const m = at(i).match(/^(?:Uncaught )?(?:\w+ \[\w+\]|(?:[A-Z]\w*)?(?:Error|Exception))(?: \[\w+\])?: .+/)
    if (!m) return null
    let end = i, file: string | undefined, line: number | undefined, start = i
    let j = i + 1
    // The message may run over several lines before the stack begins.
    while (j < Math.min(lines.length, i + 12) && at(j).trim() && !JS_FRAME.test(at(j)) && !/^\s+at /.test(at(j))) j++
    let frames = 0
    while (j < lines.length && /^\s+at /.test(at(j))) {
      const f = at(j).match(JS_FRAME)
      if (f && !file && !internal(f[1]!)) { file = clean(f[1]!); line = Number(f[2]) }
      end = j; j++; frames++
    }
    if (!frames) end = i
    // Node prints "file:line" and a source excerpt above the message.
    for (let k = i - 1; k >= Math.max(0, i - 6); k--) {
      const f = at(k).match(/^((?:file:\/\/)?\/\S+?):(\d+)$/)
      if (f) { start = k; if (!file) { file = clean(f[1]!); line = Number(f[2]) } break }
    }
    return { start, end, tool: 'Node', title: m[0].trim(), file, line }
  }
}

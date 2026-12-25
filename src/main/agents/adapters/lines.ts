import type { Readable } from 'node:stream'
import { StringDecoder } from 'node:string_decoder'

/** Calls back once per JSON line. Lines that are not JSON go to `other`. */
export function jsonLines(s: Readable, on: (m: any) => void, other: (line: string) => void) {
  const d = new StringDecoder('utf8'); let buf = ''
  const take = (l: string) => { if (!l.trim()) return; let m; try { m = JSON.parse(l) } catch { return other(l) } on(m) }
  s.on('data', c => { buf += d.write(c); let i; while ((i = buf.indexOf('\n')) >= 0) { const l = buf.slice(0, i); buf = buf.slice(i + 1); take(l) } })
  s.on('end', () => { take(buf); buf = '' })
}
export const short = (s: string, n = 100) => { const one = s.replace(/\s+/g, ' ').trim(); return one.length > n ? one.slice(0, n - 1) + '…' : one }
export const relTo = (cwd: string, p?: string) => !p ? '' : p.startsWith(cwd + '/') ? p.slice(cwd.length + 1) : p

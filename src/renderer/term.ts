import { Terminal, type IMarker } from '@xterm/xterm'
import { FitAddon } from '@xterm/addon-fit'
import { SearchAddon } from '@xterm/addon-search'
import { WebglAddon } from '@xterm/addon-webgl'
import { WebLinksAddon } from '@xterm/addon-web-links'
import '@xterm/xterm/css/xterm.css'
import { detectErrors } from '../shared/errors'
import type { ContextItem } from '../shared/types'
import { act, call, get, on, set, setTabs, leaves, mapPane } from './state'

interface Block { start: IMarker; end?: IMarker; command: string; cwd?: string; exitCode?: number }
export interface Term { id: string; x: Terminal; el: HTMLDivElement; fit: FitAddon; search: SearchAddon; blocks: Block[]; cwd?: string; command?: string; opened: boolean }
const terms = new Map<string, Term>()
export const term = (id: string) => terms.get(id)
const v = (n: string) => getComputedStyle(document.documentElement).getPropertyValue(n).trim()

/** Terminals live outside React, so moving a pane never loses its screen. */
export function ensure(id: string, cwd?: string): Term {
  const had = terms.get(id); if (had) return had
  const x = new Terminal({
    fontFamily: "'Geist Mono', 'GeistMono Nerd Font Mono', 'GeistMono Nerd Font', 'Symbols Nerd Font Mono', 'Symbols Nerd Font', 'MesloLGS NF', 'Hack Nerd Font', 'JetBrainsMono Nerd Font', Menlo, monospace", fontSize: get().settings.fontSize, lineHeight: 1.25, scrollback: 10_000, cursorBlink: true, allowProposedApi: true, allowTransparency: true, macOptionIsMeta: true,
    theme: { background: '#00000000', foreground: v('--text'), cursor: v('--text'), cursorAccent: '#000', selectionBackground: '#FFFFFF38', black: '#1F1F1F', red: v('--red'), green: v('--green'), yellow: v('--yellow'), blue: v('--blue'), magenta: v('--magenta'), cyan: v('--cyan'), white: '#D4D4D4', brightBlack: '#8C8C8C', brightRed: v('--red'), brightGreen: v('--green'), brightYellow: v('--yellow'), brightBlue: v('--blue'), brightMagenta: v('--magenta'), brightCyan: v('--cyan'), brightWhite: '#FFFFFF' }
  })
  const el = document.createElement('div'); el.className = 'host'
  const t: Term = { id, x, el, fit: new FitAddon(), search: new SearchAddon(), blocks: [], cwd, opened: false }
  terms.set(id, t)
  x.loadAddon(t.fit); x.loadAddon(t.search); x.loadAddon(new WebLinksAddon((_e, url) => void act(call('openLink', { url }))))
  let pending = ''
  x.parser.registerOscHandler(633, d => { if (d.startsWith('E;')) pending = d.slice(2).replace(/\\x([0-9a-f]{2})/g, (_, h) => String.fromCharCode(parseInt(h, 16))).replace(/\\\\/g, '\\'); return true })
  x.parser.registerOscHandler(133, d => {
    const last = t.blocks.at(-1)
    if (d === 'C') { const start = x.registerMarker(0); if (start) t.blocks.push({ start, command: pending, cwd: t.cwd }); t.command = pending; title(t); if (t.cwd) void call('commandStart', { id, command: pending.slice(0, 90_000), cwd: t.cwd }).catch(() => {}) }
    if (d.startsWith('D') && last && !last.end) { last.end = x.registerMarker(0) ?? undefined; last.exitCode = Number(d.slice(2)) || 0; t.command = undefined; title(t); void call('commandEnd', { id, exitCode: last.exitCode }).catch(() => {}) }
    // `clear` or very long output can remove a start. The end still matters, and so does a command that is running.
    t.blocks = t.blocks.filter((b, i, all) => !b.start.isDisposed || (b.end ? !b.end.isDisposed : i === all.length - 1)).slice(-300); return true
  })
  x.parser.registerOscHandler(7, d => { try { t.cwd = decodeURIComponent(new URL(d).pathname) } catch { return true } title(t); return true })
  x.onData(data => void call('termWrite', { id, data }).catch(() => {})); x.onBinary(data => void call('termWrite', { id, data }).catch(() => {}))
  x.onResize(({ cols, rows }) => void call('termResize', { id, cols, rows }).catch(() => {}))
  return t
}
/** Tab titles and saved folders follow the shell. */
function title(t: Term) {
  const s = get(), tab = s.tabs.find(b => leaves(b.root).some(l => l.id === t.id)); if (!tab) return
  const root = mapPane(tab.root, t.id, n => n.type === 'term' && n.cwd !== t.cwd ? { ...n, cwd: t.cwd } : n)!
  const name = s.tab === tab.id && s.pane !== t.id ? tab.title : (t.command?.trim().split(/\s+/).slice(0, 2).join(' ') || t.cwd?.split('/').pop() || 'Terminal').slice(0, 60)
  if (root !== tab.root || name !== tab.title) setTabs(s.tabs.map(b => b === tab ? { ...b, root, title: name } : b), s.tab, s.pane)
}
export function attach(id: string, host: HTMLElement, cwd?: string) {
  const t = ensure(id, cwd); host.appendChild(t.el)
  if (!t.opened) {
    t.opened = true; t.x.open(t.el)
    try { const g = new WebglAddon(); g.onContextLoss(() => g.dispose()); t.x.loadAddon(g) } catch { /* the DOM renderer still works */ }
    t.x.textarea?.addEventListener('focus', () => { if (get().pane !== id) set({ pane: id }) })
    fit(t); void act(call('termCreate', { id, cwd, cols: t.x.cols, rows: t.x.rows }))
  } else fit(t)
  return t
}
export const fit = (t: Term) => { if (t.el.isConnected && t.el.clientWidth > 40 && t.el.clientHeight > 20) t.fit.fit() }
export function drop(id: string) { const t = terms.get(id); if (!t) return; terms.delete(id); t.x.dispose(); t.el.remove(); void call('termKill', { id }).catch(() => {}) }
export const dropAll = () => [...terms.keys()].forEach(drop)
export const focusTerm = (id = get().pane) => terms.get(id)?.x.focus()
on('pty-data', ({ id, data }) => { const t = terms.get(id); const done = () => void call('termAck', { id, n: data.length }).catch(() => {}); if (t) t.x.write(data, done); else done() })

/** Buffer rows joined back into the lines the program printed. */
function lines(t: Term, from: number, to: number) {
  const b = t.x.buffer.active, text: string[] = [], rows: [number, number][] = []
  for (let i = Math.max(0, from); i < Math.min(to, b.length); i++) {
    const l = b.getLine(i); if (!l) break
    if (l.isWrapped && text.length) { text[text.length - 1] += l.translateToString(true); rows[rows.length - 1]![1] = i } else { text.push(l.translateToString(true)); rows.push([i, i]) }
  }
  return { text, rows }
}
const blockAt = (t: Term, row: number) => t.blocks.findLast(b => b.start.line <= row && (!b.end || b.end.line >= row))
function tailOf(t: Term, b: Block | undefined, row: number) { const b2 = t.x.buffer.active, end = b?.end ? b.end.line : b ? b2.baseY + b2.cursorY + 1 : row + 40; return lines(t, Math.max(b?.start.line ?? 0, end - 100), end).text.join('\n').trimEnd() }

/** Everything the command printed, cut in the middle only when very long. */
function whole(t: Term, b?: Block) { if (!b) return undefined; const s = lines(t, Math.max(0, b.start.line), b.end ? b.end.line : t.x.buffer.active.length).text.join('\n').trimEnd(); return s.length > 90_000 ? `${s.slice(0, 40_000)}\n[cut]\n${s.slice(-49_000)}` : s }

export interface Spot { item: ContextItem; rect: DOMRect; order: number }
/** Everything on screen in this terminal that can be pointed at. */
export function spots(t: Term): Spot[] {
  const screen = t.el.querySelector('.xterm-screen'); if (!screen || t.x.buffer.active.type === 'alternate' && !t.x.hasSelection()) return []
  const box = screen.getBoundingClientRect(), h = box.height / t.x.rows, top = t.x.buffer.active.viewportY, bottom = top + t.x.rows, out: Spot[] = []
  const rect = (a: number, b: number) => { const y0 = Math.max(a, top) - top, y1 = Math.min(b + 1, bottom) - top; return new DOMRect(box.x - 4, box.y + y0 * h - 1, box.width + 4, (y1 - y0) * h + 2) }
  const sel = t.x.getSelectionPosition()
  if (sel && t.x.hasSelection()) {
    const text = t.x.getSelection(), b = blockAt(t, sel.start.y)
    if (text.trim() && sel.end.y >= top && sel.start.y < bottom) out.push({ item: { type: 'text', label: label(text), text: text.slice(0, 90_000), command: b?.command }, rect: rect(sel.start.y, sel.end.y), order: 0 })
  }
  // Read a little beyond the screen, so an error that starts above it is still whole.
  const seen = lines(t, top - 150, bottom)
  // An error stays inside its own command, away from prompts, greetings and other commands.
  const ends = new Set(t.blocks.flatMap(b => [b.start.line, ...(b.end ? [b.end.line] : [])])), parts: number[] = [0]
  seen.rows.forEach(([a], i) => { if (i && ends.has(a)) parts.push(i) })
  const found = parts.flatMap((from, i) => detectErrors(seen.text.slice(from, parts[i + 1])).map(e => ({ ...e, start: e.start + from, end: e.end + from })))
  for (const e of found) {
    const a = seen.rows[e.start]![0], z = seen.rows[e.end]![1]; if (z < top || a >= bottom) continue
    const b = blockAt(t, a)
    out.push({ item: { type: 'error', label: `${e.tool}: ${label(e.title)}`, text: seen.text.slice(e.start, e.end + 1).join('\n').slice(0, 90_000), file: e.file, line: e.line, command: b?.command, cwd: b?.cwd, exitCode: b?.exitCode, title: e.title.slice(0, 2000), test: e.test?.slice(0, 2000), tail: tailOf(t, b, z).slice(0, 90_000), log: whole(t, b) }, rect: rect(a, z), order: 1 + (bottom - z) })
  }
  return out
}
const label = (s: string) => { const l = s.trim().split('\n')[0]!.trim(); return l.length > 80 ? l.slice(0, 79) + '…' : l }
export const screenText = (id = get().pane) => { const t = terms.get(id); return t ? lines(t, 0, t.x.buffer.active.length).text.join('\n').trimEnd() : '' }
/** Screen row holding some text. Used by the end-to-end tests. */
export const rowOf = (s: string, id = get().pane) => { const t = terms.get(id)!, b = t.x.buffer.active; for (let i = 0; i < t.x.rows; i++) if (b.getLine(b.viewportY + i)?.translateToString(true).includes(s)) return { row: i, rows: t.x.rows }; return { row: -1, rows: t.x.rows } }

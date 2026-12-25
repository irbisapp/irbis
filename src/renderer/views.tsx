import { useVirtualizer } from '@tanstack/react-virtual'
import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import type { FileEntry, LogLine, PaneNode } from '../shared/types'
import { POINT_KEYS, SAY_KEYS, SHORTCUTS } from '../shared/shortcuts'
import { Icon } from './icons'
import { closeViewer, focusCard, openProject, run } from './actions'
import { pointable } from './point'
import { act, call, get, on, saveUi, set, setTabs, sorted, use } from './state'
import { UsagePanel } from './usage'
import { attach, fit, focusTerm, term } from './term'

export function VList({ n, size, row, stick, label }: { n: number; size: number; row: (i: number) => ReactNode; stick?: boolean; label: string }) {
  const box = useRef<HTMLDivElement>(null), low = useRef(true)
  const v = useVirtualizer({ count: n, getScrollElement: () => box.current, estimateSize: () => size, overscan: 12 })
  useEffect(() => { if (stick && low.current && n) v.scrollToIndex(n - 1, { align: 'end' }) }, [n])
  return <div className="vl" ref={box} aria-label={label} tabIndex={stick === undefined ? undefined : 0} onScroll={e => { const t = e.currentTarget; low.current = t.scrollHeight - t.scrollTop - t.clientHeight < 40 }}><div style={{ height: v.getTotalSize(), position: 'relative' }}>{v.getVirtualItems().map(i => <div key={i.key} data-index={i.index} ref={v.measureElement} style={{ position: 'absolute', top: 0, left: 0, width: '100%', transform: `translateY(${i.start}px)` }}>{row(i.index)}</div>)}</div></div>
}

// ---- sidebar ------------------------------------------------------------------------------------
export function Sidebar() {
  const p = use(s => s.project)!, [open, setOpen] = useState<Record<string, FileEntry[]>>({}), [root, setRoot] = useState<FileEntry[] | null>(null), [err, setErr] = useState('')
  useEffect(() => { // refresh whatever is unfolded when files change
    let live = true
    void call('listDir', { path: '' }).then(r => { if (live) { setRoot(r); setErr('') } }, e => live && setErr(e.message))
    for (const d of Object.keys(open)) void call('listDir', { path: d }).then(r => live && setOpen(o => o[d] ? { ...o, [d]: r } : o), () => live && setOpen(({ [d]: _, ...o }) => o))
    return () => { live = false }
  }, [p])
  const rows = useMemo(() => { const out: { e: FileEntry; depth: number }[] = []; const go = (l: FileEntry[], depth: number) => l.forEach(e => { out.push({ e, depth }); if (open[e.path]) go(open[e.path]!, depth + 1) }); go(root ?? [], 0); return out }, [root, open])
  const status = useMemo(() => new Map(p.git.status.map(s => [s.path, s.code.trim()])), [p])
  const click = (e: FileEntry) => !e.dir ? set({ viewer: { type: 'file', path: e.path } }) : open[e.path] ? setOpen(({ [e.path]: _, ...o }) => o) : void act(call('listDir', { path: e.path })).then(r => r && setOpen(o => ({ ...o, [e.path]: r })))
  return <nav className="side" aria-label="Files">
    <div className="sect">Files</div>
    <div className="tree" style={{ display: 'flex', flexDirection: 'column' }}>{err ? <p className="dim" style={{ padding: 16 }}>{err}</p> : root && !root.length ? <p className="dim" style={{ padding: 16 }}>This folder is empty.</p> : <VList n={rows.length} size={26} label="Files" row={i => { const { e, depth } = rows[i]!; return <button key={e.path} className="item" ref={pointable({ type: 'path', label: e.path, path: e.path, dir: e.dir })} style={{ paddingLeft: 16 + depth * 12 }} aria-expanded={e.dir ? !!open[e.path] : undefined} onClick={() => click(e)}><span className="dim" style={{ display: 'flex' }}><Icon name={e.dir ? open[e.path] ? 'down' : 'chevron' : 'file'} size={12} /></span><span className="cut grow">{e.name}</span>{status.has(e.path) && <span className="code">{status.get(e.path)}</span>}</button> }} />}</div>
    <div className="changes"><div className="sect"><span>Changes</span>{p.git.isRepo && <span>{p.git.status.length}</span>}</div>
      {!p.git.isRepo ? <div style={{ padding: '0 16px 16px' }}><p className="dim" style={{ marginBottom: 12 }}>Agents need a git repository, so your files stay safe while they work.</p><button className="btn" onClick={() => void act(call('initGit'))}>Set up git here</button></div>
        : p.git.status.length ? <div className="vl" style={{ paddingBottom: 8 }}>{p.git.status.slice(0, 300).map(s => <button key={s.path} className="item" title={s.path} ref={pointable({ type: 'path', label: s.path, path: s.path, dir: s.path.endsWith('/') })} disabled={s.path.endsWith('/')} onClick={() => set({ viewer: { type: 'change', path: s.path } })}><span className="code">{s.code.trim()}</span><span className="cut">{s.path}</span></button>)}</div> : <p className="dim" style={{ padding: '0 16px 16px' }}>No changes</p>}</div>
  </nav>
}

// ---- terminals ----------------------------------------------------------------------------------
function TermPane({ id, cwd }: { id: string; cwd?: string }) {
  const host = useRef<HTMLDivElement>(null), on = use(s => s.pane === id), find = use(s => s.find && s.pane === id)
  useEffect(() => { const t = attach(id, host.current!, cwd), o = new ResizeObserver(() => fit(t)); o.observe(host.current!); return () => o.disconnect() }, [id])
  return <div className={`term ${on ? 'on' : ''}`} data-term={id} onMouseDown={() => { if (get().pane !== id) set({ pane: id }) }}><div className="host" ref={host} />{find && <Find id={id} />}</div>
}
function Find({ id }: { id: string }) {
  const [q, setQ] = useState(''), ref = useRef<HTMLInputElement>(null), s = term(id)!.search; useEffect(() => { ref.current?.focus(); return () => s.clearDecorations() }, [])
  const close = () => { set({ find: false }); focusTerm(id) }
  return <div className="find"><input ref={ref} aria-label="Search the terminal" placeholder="Search" value={q} onChange={e => { setQ(e.target.value); s.findPrevious(e.target.value, { incremental: true }) }} onKeyDown={e => { if (e.key === 'Escape') close(); if (e.key === 'Enter') e.shiftKey ? s.findNext(q) : s.findPrevious(q) }} /><button className="ghost" aria-label="Close search" onClick={close}><Icon name="close" size={12} /></button></div>
}
function Pane({ n, set: change }: { n: PaneNode; set: (n: PaneNode) => void }) {
  const box = useRef<HTMLDivElement>(null)
  if (n.type === 'term') return <TermPane key={n.id} id={n.id} cwd={n.cwd} />
  const drag = (e: React.PointerEvent) => { const el = e.currentTarget as HTMLElement; el.setPointerCapture(e.pointerId); const r = box.current!.getBoundingClientRect(), move = (m: PointerEvent) => change({ ...n, ratio: Math.max(.1, Math.min(.9, n.dir === 'row' ? (m.clientX - r.x) / r.width : (m.clientY - r.y) / r.height)) }); el.addEventListener('pointermove', move); el.addEventListener('pointerup', () => el.removeEventListener('pointermove', move), { once: true }) }
  return <div className={`split ${n.dir}`} ref={box}><div className="half" style={{ flex: n.ratio }}><Pane n={n.a} set={a => change({ ...n, a })} /></div><div className="bar" onPointerDown={drag} /><div className="half" style={{ flex: 1 - n.ratio }}><Pane n={n.b} set={b => change({ ...n, b })} /></div></div>
}
export function Panes() {
  const tabs = use(s => s.tabs), tab = use(s => s.tab)
  return <div className="panes">{tabs.map(t => <div key={t.id} className={`tabpage ${t.id === tab ? '' : 'off'} ${t.root.type === 'split' ? 'multi' : ''}`}><Pane n={t.root} set={root => { const s = get(); setTabs(s.tabs.map(x => x.id === t.id ? { ...x, root } : x), s.tab, s.pane) }} /></div>)}</div>
}

// ---- viewer -------------------------------------------------------------------------------------
type Row = { c: string; n?: string; m?: string; t: string }
function diffRows(d: string): Row[] {
  const out: Row[] = []; let a = 0, b = 0
  for (const l of d.replace(/\n$/, '').split('\n')) {
    const h = l.match(/^@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)/)
    if (l.startsWith('diff ')) out.push({ c: 'file', t: l.match(/ "?b\/(.+?)"?$/)?.[1] ?? l })
    else if (h) { a = +h[1]!; b = +h[2]!; out.push({ c: 'hunk', t: h[3]!.trim() || '⋯' }) }
    else if (/^(index|---|\+\+\+|old mode|similarity|new mode)/.test(l) && !a) continue
    else if (/^(new file|deleted file|rename|Binary)/.test(l)) { a = 0; out.push({ c: 'hunk', t: l.startsWith('new file') ? 'New file' : l.startsWith('deleted file') ? 'Deleted file' : l.startsWith('Binary') ? 'Binary file changed' : l.replace(/^rename (from|to) /, (_, w) => w === 'from' ? 'Renamed from ' : 'Renamed to ') }) }
    else if (/^(index|--- [a"/]|\+\+\+ [b"/])/.test(l)) continue
    else if (l[0] === '+') out.push({ c: 'add', n: String(b++), m: '+', t: l.slice(1) })
    else if (l[0] === '-') out.push({ c: 'del', n: String(a++), m: '−', t: l.slice(1) })
    else if (l[0] === ' ') { a++; out.push({ c: '', n: String(b++), t: l.slice(1) }) }
  }
  return out
}
export function Viewer() {
  const v = use(s => s.viewer)!, card = use(s => 'cardId' in v ? s.cards[v.cardId] : undefined), project = use(s => s.project), [rows, setRows] = useState<Row[] | null>(null), [logs, setLogs] = useState<LogLine[]>([]), [note, setNote] = useState(''), ref = useRef<HTMLDivElement>(null)
  useEffect(() => ref.current?.focus(), [v])
  useEffect(() => {
    let live = true; setNote('')
    const show = (r: Row[], empty: string) => { if (live) { setRows(r); setNote(r.length ? '' : empty) } }, bad = (e: Error) => { if (live) { setRows([]); setNote(e.message) } }, num = (t: string) => t.split('\n').map((t, i) => ({ c: '', n: String(i + 1), t }))
    if (v.type === 'file') void call('readFile', { path: v.path }).then(r => show(r.note || !r.text ? [] : num(r.text), r.note ?? 'This file is empty.'), bad)
    if (v.type === 'change') void call('fileDiff', { path: v.path }).then(d => show(diffRows(d), 'No difference to show.'), bad)
    if (v.type === 'diff') void call('cardDiff', { id: v.cardId }).then(d => show(diffRows(d), 'No changes were made.'), bad)
    if (v.type === 'proof') { const p = card?.proof, part = (n: string, r?: { exitCode: number; output: string }) => r ? `${n}, exit code ${r.exitCode}\n\n${r.output || 'It printed nothing.'}` : ''; show(num([part('Before', p?.before), part('After', p?.after)].filter(Boolean).join('\n\n\n')), '') }
    if (v.type === 'check') show(num((card?.checks.output ?? '').trimEnd()), 'The check printed nothing.')
    if (v.type !== 'log') return () => { live = false }
    const off = on('log', l => { if (l.cardId === v.cardId) setLogs(o => [...o, ...l.lines.filter(x => x.id > (o.at(-1)?.id ?? 0))]) })
    void call('cardLog', { id: v.cardId }).then(l => { if (live) { setRows([]); setLogs(l); setNote(l.length ? '' : 'Nothing logged yet.') } }, bad)
    return () => { live = false; off() }
  }, [v, v.type === 'change' || v.type === 'file' ? project : null])
  const title = 'path' in v ? v.path : v.type === 'proof' ? card?.proof?.command : v.type === 'check' ? card?.checks.command : card?.request
  return <div className="viewer" ref={ref} tabIndex={-1} style={{ outline: 'none' }} role="region" aria-label={title} onKeyDown={e => { if (e.key === 'Escape') closeViewer() }}>
    <header><span className="dim">{{ file: 'File', change: 'Change', diff: 'Change', log: 'Log', check: 'Check', proof: 'Proof' }[v.type]}</span><span className="cut grow">{title}</span><button className="ghost" aria-label="Close" onClick={closeViewer}><Icon name="close" /></button></header>
    {rows === null ? <div className="empty dim">Loading</div> : v.type === 'log' ? <VList stick label="Log" n={logs.length} size={26} row={i => <div className={`log ${logs[i]!.kind}`}>{logs[i]!.kind === 'you' ? `You: ${logs[i]!.text}` : logs[i]!.text}</div>} /> : note ? <div className="empty dim">{note}</div>
      : <VList stick={false} label={title ?? ''} n={rows.length} size={18} row={i => { const r = rows[i]!; return <div className={`ln ${r.c}`}>{r.c !== 'file' && r.c !== 'hunk' && <><span className="n">{r.n}</span><span className="m">{r.m}</span></>}<span>{r.t || ' '}</span></div> }} />}
  </div>
}

// ---- palette and shortcuts ----------------------------------------------------------------------
export function Sheet() {
  const kind = use(s => s.sheet)!, cards = use(sorted), [q, setQ] = useState(''), [i, setI] = useState(0), ref = useRef<HTMLDivElement>(null)
  useEffect(() => ref.current?.querySelector<HTMLElement>('input, .keys')?.focus(), [kind])
  const close = () => { set({ sheet: null }); focusTerm() }
  if (kind === 'shortcuts') return <div className="sheet" ref={ref} onMouseDown={e => e.target === e.currentTarget && close()} onKeyDown={e => e.key === 'Escape' && close()}><div role="dialog" aria-label="Shortcuts"><h2>Shortcuts</h2><div className="keys" tabIndex={0}>{([['Everywhere', SHORTCUTS.map(s => [s.keys, s.label])], ['Pointing', POINT_KEYS], ['Saying', SAY_KEYS]] as [string, string[][]][]).map(([h, l]) => <section key={h}><h3>{h}</h3>{l.map(([k, t]) => <div key={k}><span>{t}</span><span className="dim">{k}</span></div>)}</section>)}</div></div></div>
  if (kind === 'usage') return <div className="sheet" ref={ref} onMouseDown={e => e.target === e.currentTarget && close()} onKeyDown={e => e.key === 'Escape' && close()}><UsagePanel /></div>
  const all = [...SHORTCUTS.filter(s => s.command && s.command !== 'palette').map(s => ({ label: s.label, hint: s.keys, go: () => run(s.command!) })), ...[['More see-through', 15], ['Less see-through', -15]].map(([label, d]) => ({ label: label as string, hint: `${get().settings.seeThrough}%`, go: () => saveUi({ seeThrough: Math.max(0, Math.min(90, get().settings.seeThrough + (d as number))) }) })), { label: 'Check agent sign-in again', hint: '', go: () => void act(call('detectClis')) }, ...cards.map(c => ({ label: `Go to: ${c.request}`, hint: '', go: () => focusCard(c.id) }))]
  const hits = all.filter(a => q.toLowerCase().split(/\s+/).every(w => a.label.toLowerCase().includes(w))), n = Math.min(i, hits.length - 1)
  const go = (h?: (typeof all)[number]) => { if (h) { set({ sheet: null }); focusTerm(); h.go() } }
  return <div className="sheet" ref={ref} onMouseDown={e => e.target === e.currentTarget && close()}><div role="dialog" aria-label="Command palette"><input className="q" aria-label="Find an action" placeholder="Find an action" value={q} onChange={e => { setQ(e.target.value); setI(0) }} onKeyDown={e => { if (e.key === 'Escape') close(); if (e.key === 'ArrowDown') { e.preventDefault(); setI(Math.min(n + 1, hits.length - 1)) } if (e.key === 'ArrowUp') { e.preventDefault(); setI(Math.max(0, n - 1)) } if (e.key === 'Enter') go(hits[n]) }} />
    <div className="menu">{hits.length ? hits.map((h, j) => <button key={j} className={j === n ? 'on' : ''} ref={el => { if (j === n) el?.scrollIntoView({ block: 'nearest' }) }} onClick={() => go(h)}><span className="cut grow">{h.label}</span><span className="dim">{h.hint}</span></button>) : <p className="dim" style={{ padding: 12 }}>No action matches.</p>}</div></div></div>
}
export function Welcome() {
  const [recent, setRecent] = useState<{ path: string; name: string }[]>([]); useEffect(() => { void act(call('recentProjects')).then(r => r && setRecent(r)) }, [])
  return <div className="empty"><h1>Every click is an agent.</h1><button className="btn main" autoFocus onClick={() => void openProject()}>Open a project</button>{recent.length > 0 && <div className="list">{recent.map(r => <button key={r.path} className="item" style={{ height: 32 }} title={r.path} onClick={() => void openProject(r.path)}><span>{r.name}</span><span className="dim cut">{r.path}</span></button>)}</div>}</div>
}

import { useEffect, useLayoutEffect, useMemo, useRef, useState } from 'react'
import { kindOf, suggest } from '../shared/suggest'
import type { ContextItem, ModelInfo } from '../shared/types'
import { isSimple, lighter } from '../shared/guard'
import { Logo, Model } from './icons'
import { act, call, get, leaves, models, set, use } from './state'
import { focusTerm, spots, term } from './term'

interface Target { item: ContextItem; rect: DOMRect; order: number }
const registry = new WeakMap<Element, ContextItem>()
/** Marks an element as something that can be pointed at. */
export const pointable = (item: ContextItem) => (el: HTMLElement | null) => { if (el) { registry.set(el, item); el.dataset.point = '' } }

function collect(): Target[] {
  const s = get(), out: Target[] = [], tab = s.tabs.find(t => t.id === s.tab)
  if (tab && !s.viewer) for (const l of leaves(tab.root)) { const t = term(l.id); if (t) out.push(...spots(t).map(x => ({ ...x, order: x.order + (l.id === s.pane ? 0 : 1000) }))) }
  document.querySelectorAll('[data-point]').forEach((el, i) => {
    const item = registry.get(el), r = el.getBoundingClientRect(), clip = el.closest('.vl')?.getBoundingClientRect(); if (!item || !r.width) return
    if (clip && (r.top < clip.top - 1 || r.bottom > clip.bottom + 1)) return
    out.push({ item, rect: r, order: 10_000 + i })
  })
  return out.sort((a, b) => a.order - b.order)
}
/** Nearest target in a direction, preferring ones in line with the current one. */
function toward(ts: Target[], from: number, key: string): number {
  if (from < 0) return 0
  const c = ts[from]!.rect, cx = c.x + c.width / 2, cy = c.y + c.height / 2, horiz = key === 'ArrowLeft' || key === 'ArrowRight', sign = key === 'ArrowRight' || key === 'ArrowDown' ? 1 : -1
  let best = from, score = Infinity
  ts.forEach((t, i) => {
    if (i === from) return
    const x = t.rect.x + t.rect.width / 2, y = t.rect.y + t.rect.height / 2, d = horiz ? (x - cx) * sign : (y - cy) * sign; if (d <= 2) return
    const overlap = horiz ? t.rect.top < c.bottom && t.rect.bottom > c.top : t.rect.left < c.right && t.rect.right > c.left
    const v = d + (overlap ? 0 : 3000) + Math.abs(horiz ? y - cy : x - cx) * .3; if (v < score) { score = v; best = i }
  })
  return best
}

export function Point() {
  const t0 = useRef(performance.now())
  const targets = useMemo(collect, []), [hot, setHot] = useState(() => targets[0]?.item.type === 'path' ? -1 : targets.length ? 0 : -1)
  const [picks, setPicks] = useState<number[]>(() => targets[0]?.item.type === 'text' ? [0] : []), root = useRef<HTMLDivElement>(null)
  const saying = picks.length > 0
  useLayoutEffect(() => { document.body.dataset.pointMs = String(Math.round(performance.now() - t0.current)); if (!saying) root.current?.focus() }, [saying])
  const close = () => { set({ point: false }); requestAnimationFrame(() => focusTerm()) }
  const pick = (i: number, add: boolean) => { if (!targets[i]) return; setHot(i); setPicks(p => !add ? [i] : p.includes(i) ? p.filter(x => x !== i) : [...p, i]) }
  const at = (x: number, y: number) => { let b = -1, size = Infinity; targets.forEach((t, i) => { const r = t.rect; if (x >= r.left && x <= r.right && y >= r.top && y <= r.bottom && r.width * r.height < size) { size = r.width * r.height; b = i } }); return b }
  const key = (e: React.KeyboardEvent) => {
    if (e.key === 'Escape') { e.preventDefault(); return close() }
    const arrow = e.key.startsWith('Arrow')
    if (saying ? arrow && e.shiftKey : arrow) { e.preventDefault(); return setHot(h => toward(targets, h, e.key)) }
    if (!saying && e.key === 'Tab') { e.preventDefault(); return setHot(h => targets.length ? (h + (e.shiftKey ? -1 : 1) + targets.length) % targets.length : -1) }
    if (e.key === 'Enter' && (e.shiftKey || !saying)) { e.preventDefault(); if (hot >= 0) pick(hot, e.shiftKey || saying) }
  }
  return <div ref={root} className={`pointing ${saying ? 'say' : ''}`} tabIndex={-1} style={{ outline: 'none' }} role="application" aria-label="Point mode" onKeyDown={key}
    onMouseMove={e => { if (!(e.target as Element).closest('.saybox')) { const i = at(e.clientX, e.clientY); if (i >= 0) setHot(i) } }}
    onMouseDown={e => { if ((e.target as Element).closest('.saybox')) return; e.preventDefault(); const i = at(e.clientX, e.clientY); if (i >= 0) pick(i, e.shiftKey); else if (saying) close() }}>
    {targets.map((t, i) => <div key={i} data-target={t.item.type} className={`target ${i === hot ? 'hot' : ''} ${picks.includes(i) ? 'picked' : ''}`} style={{ left: t.rect.x, top: t.rect.y, width: t.rect.width, height: t.rect.height }}>{(i === hot || picks.includes(i)) && <><i /><i /><i /><i /></>}</div>)}
    <div className="sr" aria-live="polite">{hot >= 0 ? `${targets[hot]!.item.type}: ${targets[hot]!.item.label}` : ''}</div>
    {!saying && <div className="hint">{targets.length ? <><b>Click</b> or <b>Enter</b> to pick. <b>Shift</b> adds more. <b>Esc</b> leaves.</> : 'Nothing to point at here. Select text in the terminal first, or show the sidebar.'}</div>}
    {saying && <Say items={picks.map(i => targets[i]!.item)} rect={targets[picks[0]!]!.rect} close={close} />}
  </div>
}

function Say({ items, rect, close }: { items: ContextItem[]; rect: DOMRect; close: () => void }) {
  const list = use(models), ready = use(s => s.clisReady), wanted = use(s => s.settings.defaultModel), recents = use(s => s.recents), hint = use(s => s.clis.find(c => !c.signedIn))
  const [text, setText] = useState(''), [key, setKey] = useState(wanted), [menu, setMenu] = useState(false), [sug, setSug] = useState(-1), [rec, setRec] = useState(-1), [busy, setBusy] = useState(false)
  const input = useRef<HTMLInputElement>(null), box = useRef<HTMLDivElement>(null), [pos, setPos] = useState({ left: rect.x, top: rect.bottom + 8 })
  // Saver mode suggests a lighter model for simple tasks. Tab or the menu still wins.
  const saver = use(s => s.settings.saver), [chosen, setChosen] = useState(false), base: ModelInfo | undefined = list.find(m => m.key === key) ?? list[0]
  const pickFor = (t: string) => (saver && !chosen && isSimple(t, kindOf(t)) && lighter(list, base)) || base
  const model = pickFor(text), ideas = suggest(items)
  useEffect(() => { input.current?.focus() }, [items.length])
  useLayoutEffect(() => {
    const b = box.current!.getBoundingClientRect(), left = Math.max(16, Math.min(rect.x, innerWidth - b.width - 16)), below = rect.bottom + 8
    setPos({ left, top: below + b.height < innerHeight - 16 ? below : rect.top - b.height - 8 > 48 ? rect.top - b.height - 8 : innerHeight - b.height - 24 })
  }, [rect, menu, items.length])
  async function go(request: string) {
    const model = pickFor(request); if (!request.trim() || !model || busy) return
    setBusy(true)
    try {
      const card = await call('start', { request: request.trim(), kind: kindOf(request), items: items as never, model: model.key, keepDefault: model !== base })
      set({ recents: [request, ...get().recents.filter(r => r !== request)], arriving: card.id, cards: { ...get().cards, [card.id]: get().cards[card.id] ?? card }, settings: { ...get().settings, defaultModel: base!.key } })
      close(); fly(rect, card.id)
    } catch (e) { setBusy(false); void act(Promise.reject(e)) }
  }
  const down = (e: React.KeyboardEvent) => {
    if (e.nativeEvent.isComposing) return
    if (e.key === 'Enter' && !e.shiftKey && !e.metaKey) { e.preventDefault(); e.stopPropagation(); void go(text) }
    else if (e.key === 'Tab' && !e.shiftKey && list.length) { e.preventDefault(); setChosen(true); setKey(list[(list.indexOf(model!) + 1) % list.length]!.key) }
    else if (e.key === 'ArrowDown' && !e.shiftKey) { e.preventDefault(); const n = (sug + 1) % ideas.length; setSug(n); setText(ideas[n]!) }
    else if (e.key === 'ArrowUp' && !e.shiftKey && recents.length) { e.preventDefault(); const n = Math.min(rec + 1, recents.length - 1); setRec(n); setText(recents[n]!) }
  }
  return <div className="saybox" ref={box} style={pos}>
    <div className="ctx dim cut">{items.length > 1 ? `${items.length} items: ` : ''}{items.map(i => i.label).join(', ')}</div>
    <div className="sayin">
      <input ref={input} value={text} onChange={e => { setText(e.target.value); setSug(-1); setRec(-1) }} onKeyDown={down} placeholder="What should happen?" aria-label="Request" disabled={busy} />
      {model ? <button className="modelpick" onClick={() => setMenu(!menu)} aria-label={`Model: ${model.name}`} aria-expanded={menu}><Logo maker={model.maker} size={16} />{model.name}{model !== base && <span className="dim">Saver</span>}</button>
        : <span className="dim" style={{ fontSize: 12, paddingRight: 12 }}>{ready ? hint?.hint ?? 'No agent is ready' : 'Finding models…'}</span>}
      <button className="btn main" disabled={!text.trim() || !model || busy} onClick={() => void go(text)}>Start</button>
    </div>
    {menu ? <div className="menu" role="listbox" aria-label="Models">{list.map(m => <button key={m.key} role="option" aria-selected={m === model} className={m === model ? 'on' : ''} onClick={() => { setChosen(true); setKey(m.key); setMenu(false); input.current?.focus() }}><span className="grow"><Model model={m} size={20} /></span><span className="dim" style={{ fontSize: 12 }}>{m.billing === 'subscription' ? 'Your plan' : m.billing === 'per-use' ? 'Billed per use' : m.billing === 'free' ? 'Free' : 'Billing: check provider'}</span></button>)}</div>
      : <div className="chips">{ideas.map((s, i) => <button key={s} className={`chip ${i === sug ? 'on' : ''}`} onClick={() => void go(s)}>{s}</button>)}</div>}
  </div>
}
/** The corner brackets turn blue and travel into the card. Corners only move, so their lines never stretch. */
function fly(from: DOMRect, id: string) {
  requestAnimationFrame(() => requestAnimationFrame(() => {
    const to = document.getElementById(`card-${id}`)?.getBoundingClientRect(), done = () => set({ arriving: null })
    if (!to || matchMedia('(prefers-reduced-motion: reduce)').matches) return done()
    const el = document.createElement('div'); el.className = 'fly'; el.append(...[0, 1, 2, 3].map(() => document.createElement('i')))
    Object.assign(el.style, { left: `${to.x}px`, top: `${to.y}px`, width: `${to.width}px`, height: `${to.height}px` }); document.body.appendChild(el)
    const timing = { duration: 230, easing: 'cubic-bezier(.2,.8,.2,1)' }
    ;[...el.children].forEach((c, i) => c.animate([{ transform: `translate(${i % 2 ? from.right - to.right : from.x - to.x}px, ${i > 1 ? from.bottom - to.bottom : from.y - to.y}px)` }, { transform: 'none' }], timing))
    const a = el.animate([{ color: '#F5F5F5' }, { color: 'var(--blue)', offset: .3 }, { color: 'var(--blue)' }], timing)
    a.onfinish = a.oncancel = () => { el.remove(); done() }
  }))
}

import { act, call, get, leaves, mapPane, saveUi, set, setTabs, sorted, uid } from './state'
import { drop, dropAll, focusTerm, term } from './term'
import type { PaneNode, Project } from '../shared/types'

const later = (f: () => void) => requestAnimationFrame(() => requestAnimationFrame(f))
export function newTab(cwd?: string) { const s = get(); if (!s.project) return; const p: PaneNode = { type: 'term', id: uid(), cwd: cwd ?? s.project.path }, t = { id: uid(), root: p, title: s.project.name }; setTabs([...s.tabs, t], t.id, p.id); later(() => focusTerm()) }
export function goTab(id: string) { const t = get().tabs.find(x => x.id === id); if (!t) return; setTabs(get().tabs, id, leaves(t.root)[0]!.id); later(() => focusTerm()) }
export function split(dir: 'row' | 'col') {
  const s = get(), t = s.tabs.find(x => x.id === s.tab); if (!t) return
  const p: PaneNode = { type: 'term', id: uid(), cwd: term(s.pane)?.cwd ?? s.project!.path }
  setTabs(s.tabs.map(x => x === t ? { ...x, root: mapPane(x.root, s.pane, n => ({ type: 'split', dir, a: n, b: p, ratio: .5 }))! } : x), t.id, p.id); later(() => focusTerm())
}
export function closePane(id = get().pane) {
  const s = get(), i = s.tabs.findIndex(x => leaves(x.root).some(l => l.id === id)), t = s.tabs[i]; if (!t) return
  drop(id); const root = mapPane(t.root, id, () => null)
  if (root) { setTabs(s.tabs.map(x => x === t ? { ...x, root } : x), s.tab, s.pane === id ? leaves(root)[0]!.id : s.pane) }
  else { const tabs = s.tabs.filter(x => x !== t); if (!tabs.length) { set({ tabs: [] }); return newTab() } const n = s.tab === t.id ? tabs[Math.max(0, i - 1)]! : tabs.find(x => x.id === s.tab)!; setTabs(tabs, n.id, leaves(n.root)[0]!.id) }
  later(() => focusTerm())
}
export const closeTab = (id: string) => { const t = get().tabs.find(x => x.id === id); if (t) for (const l of leaves(t.root)) closePane(l.id) }
const step = (n: number) => { const s = get(), i = s.tabs.findIndex(x => x.id === s.tab), t = s.tabs[(i + n + s.tabs.length) % s.tabs.length]; if (t) goTab(t.id) }

export async function showProject(p: Project) {
  dropAll(); const saved = await call('projectTabs', { id: p.id }).catch(() => null)
  set({ project: p, tabs: [], viewer: null })
  const t = saved?.tabs.find(x => x.id === saved.active) ?? saved?.tabs[0]
  if (saved && t) { setTabs(saved.tabs, t.id, leaves(t.root)[0]!.id); later(() => focusTerm()) } else newTab()
}
export const openProject = async (path?: string) => { const p = await act(path ? call('openProject', { path }) : call('pickProject')); if (p) await showProject(p) }
export function focusCard(id: string) { if (!get().settings.cards) saveUi({ cards: true }); later(() => { const e = document.getElementById(`card-${id}`); e?.scrollIntoView({ block: 'nearest' }); e?.focus() }) }

export function run(name: string) {
  const s = get()
  if (name.startsWith('jump-')) { const c = sorted(s)[Number(name.slice(5)) - 1]; if (c) focusCard(c.id); return }
  if (name !== 'point' && s.point) set({ point: false })
  switch (name) {
    case 'point': return set({ point: !s.point && !!s.project, sheet: null })
    case 'palette': return set({ sheet: s.sheet === 'palette' ? null : 'palette' }); case 'shortcuts': return set({ sheet: s.sheet === 'shortcuts' ? null : 'shortcuts' })
    case 'usage': return set({ sheet: s.sheet === 'usage' ? null : 'usage' })
    case 'new-tab': return newTab(); case 'split-right': return split('row'); case 'split-down': return split('col')
    case 'close-pane': return s.viewer ? closeViewer() : closePane()
    case 'next-pane': { const t = s.tabs.find(x => x.id === s.tab); if (!t) return; const l = leaves(t.root), n = l[(l.findIndex(x => x.id === s.pane) + 1) % l.length]!; set({ pane: n.id }); return focusTerm(n.id) }
    case 'next-tab': return step(1); case 'prev-tab': return step(-1)
    case 'find': return set({ find: true })
    case 'toggle-sidebar': return saveUi({ sidebar: !s.settings.sidebar }); case 'toggle-cards': return saveUi({ cards: !s.settings.cards })
    case 'open-project': return void openProject()
  }
}
export const closeViewer = () => { set({ viewer: null }); later(() => focusTerm()) }

import { useSyncExternalStore } from 'react'
import type { Api, ApiArgs, ApiResult } from '../main/api'
import type { Card, CliStatus, CueEvents, ModelInfo, PaneNode, Project, Settings, TabState } from '../shared/types'
import type { Limits } from '../shared/guard'
import { DEFAULT_SETTINGS } from '../shared/types'

declare global { interface Window { cue: { invoke(m: string, a: unknown): Promise<{ ok?: unknown; error?: string }>; on(fn: (name: string, payload: unknown) => void): () => void }; __cue?: unknown } }

export async function call<K extends keyof Api>(method: K, ...a: undefined extends ApiArgs<K> ? [] : [ApiArgs<K>]): Promise<ApiResult<K>> {
  const r = await window.cue.invoke(method, a[0]); if (r.error) throw new Error(r.error); return r.ok as ApiResult<K>
}
/** For buttons: shows the reason when something fails. */
export const act = <T,>(p: Promise<T>): Promise<T | undefined> => p.catch(e => { toast((e as Error).message, 'error'); return undefined })

type Viewer = { type: 'file' | 'change'; path: string } | { type: 'log' | 'diff' | 'check' | 'proof'; cardId: string }
export interface State {
  ready: boolean; project: Project | null; settings: Settings; cards: Record<string, Card>; clis: CliStatus[]; clisReady: boolean; recents: string[]
  tabs: TabState[]; tab: string; pane: string; limits: Limits | null; sheet: 'palette' | 'shortcuts' | 'usage' | null; viewer: Viewer | null; point: boolean; find: boolean
  arriving: string | null; toast: { text: string; tone: 'info' | 'error' } | null; redirecting: string | null; /** The next message starts a new session with a short handoff */ fresh: boolean
}
let state: State = { ready: false, project: null, settings: DEFAULT_SETTINGS, cards: {}, clis: [], clisReady: false, recents: [], tabs: [], tab: '', pane: '', sheet: null, viewer: null, point: false, find: false, arriving: null, toast: null, redirecting: null, fresh: false, limits: null }
const subs = new Set<() => void>()
export const get = () => state
export const set = (p: Partial<State>) => { state = { ...state, ...p }; subs.forEach(f => f()) }
const sub = (f: () => void) => { subs.add(f); return () => { subs.delete(f) } }
export const use = <T,>(f: (s: State) => T): T => useSyncExternalStore(sub, () => f(state))
let tt: number | undefined
export function toast(text: string, tone: 'info' | 'error' = 'info') { clearTimeout(tt); set({ toast: { text, tone } }); tt = window.setTimeout(() => set({ toast: null }), tone === 'error' ? 6000 : 3000) }

const listeners = new Map<string, Set<(p: any) => void>>()
export function on<K extends keyof CueEvents>(n: K, f: (p: CueEvents[K]) => void) { const s = listeners.get(n) ?? new Set(); listeners.set(n, s); s.add(f); return () => { s.delete(f) } }
window.cue.on((n, p) => listeners.get(n)?.forEach(f => f(p)))

const RANK = (c: Card) => c.state === 'needs_me' ? 0 : c.state === 'failed' || (c.state === 'done' && c.checks.status === 'failed') ? 1 : c.state === 'done' ? 2 : c.state === 'working' ? 3 : c.state === 'queued' ? 4 : 5
let memo: { c: State['cards']; p?: string; out: Card[] } | null = null
export function sorted(s: State): Card[] {
  if (memo?.c === s.cards && memo.p === s.project?.id) return memo.out
  const out = Object.values(s.cards).filter(c => c.projectId === s.project?.id).sort((a, b) => RANK(a) - RANK(b) || (a.state === 'queued' ? a.createdAt - b.createdAt : b.createdAt - a.createdAt))
  memo = { c: s.cards, p: s.project?.id, out }; return out
}
let mm: { c: CliStatus[]; out: ModelInfo[] } | null = null
export const models = (s: State) => { if (mm?.c !== s.clis) mm = { c: s.clis, out: s.clis.filter(c => c.signedIn).flatMap(c => c.models) }; return mm!.out }
export const saveUi = (p: Partial<Settings>) => { set({ settings: { ...state.settings, ...p } }); void act(call('saveUi', p as ApiArgs<'saveUi'>)) }

// ---- tabs and panes -----------------------------------------------------------------------------
export const uid = () => Math.random().toString(36).slice(2, 10)
export const leaves = (n: PaneNode): Extract<PaneNode, { type: 'term' }>[] => n.type === 'term' ? [n] : [...leaves(n.a), ...leaves(n.b)]
export const mapPane = (n: PaneNode, id: string, f: (n: PaneNode) => PaneNode | null): PaneNode | null => {
  if (n.type === 'term') return n.id === id ? f(n) : n
  const a = mapPane(n.a, id, f), b = mapPane(n.b, id, f); return a && b ? (a === n.a && b === n.b ? n : { ...n, a, b }) : a ?? b
}
let saveTimer: number | undefined
export function setTabs(tabs: TabState[], tab: string, pane: string) {
  set({ tabs, tab, pane }); clearTimeout(saveTimer)
  saveTimer = window.setTimeout(() => { if (state.project && state.tabs.length) void call('saveTabs', { project: state.project.id, state: { tabs: state.tabs, active: state.tab } }).catch(() => {}) }, 300)
}

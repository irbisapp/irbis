import { useEffect } from 'react'
import { createRoot } from 'react-dom/client'
import './theme.css'
import './app.css'
import { closePane, closeTab, focusCard, goTab, newTab, run, showProject, split } from './actions'
import { Cards } from './cards'
import { Icon } from './icons'
import { Point } from './point'
import { call, get, on, set, sorted, toast, use } from './state'
import { rowOf, screenText, term } from './term'
import { commandFor } from '../shared/shortcuts'
import { Meter } from './usage'
import { Panes, Sheet, Sidebar, Viewer, Welcome } from './views'

function App() {
  const s = use(x => x), p = s.project, live = sorted(s), n = (...st: string[]) => live.filter(c => st.includes(c.state)).length
  const counts = [[n('working'), 'working'], [n('needs_me'), n('needs_me') === 1 ? 'needs you' : 'need you'], [n('queued'), 'queued'], [n('done', 'failed'), 'to review']].filter(x => x[0]).map(x => x.join(' ')).join(', ')
  useEffect(() => { document.documentElement.style.setProperty('--see', String(s.settings.seeThrough / 100)) }, [s.settings.seeThrough])
  if (!s.ready) return null
  return <div className="app">
    <header className="top">{p ? <button className="ghost" style={{ color: 'var(--text)' }} title={p.path} onClick={() => run('open-project')}>{p.name}</button> : <span>Cue</span>}{p?.git.branch && <span className="dim cut">{p.git.detached ? `detached at ${p.git.branch}` : p.git.branch}{p.git.operation ? `, ${p.git.operation} in progress` : ''}</span>}<span className="grow" /><span className="dim" role="status">{counts}</span><Meter /></header>
    {!p ? <Welcome /> : <div className="body">
      {s.settings.sidebar && <Sidebar />}
      <main className="center"><div className="tabs"><div className="tablist" role="tablist">{s.tabs.map(t => <div key={t.id} className={`tab ${t.id === s.tab ? 'on' : ''}`}><button role="tab" aria-selected={t.id === s.tab} className="cut" onClick={() => goTab(t.id)}>{t.title}</button><button className="ghost" aria-label={`Close ${t.title}`} onClick={() => closeTab(t.id)}><Icon name="close" size={10} /></button></div>)}</div><button className="ghost" style={{ alignSelf: 'center', marginLeft: 4 }} aria-label="New tab" title="New tab ⌘T" onClick={() => newTab()}><Icon name="plus" /></button><span className="grow" /><button className="ghost" style={{ alignSelf: 'center' }} aria-label="Split right" title="Split right ⌘D" onClick={() => split('row')}><Icon name="right" /></button><button className="ghost" style={{ alignSelf: 'center' }} aria-label="Split down" title="Split down ⌘⇧D" onClick={() => split('col')}><Icon name="below" /></button></div><Panes />{s.viewer && <Viewer />}</main>
      {s.settings.cards && <Cards />}
    </div>}
    {s.point && p && <Point />}{s.sheet && <Sheet />}{s.toast && <div className={`toast ${s.toast.tone}`} role="alert">{s.toast.text}</div>}
  </div>
}
on('card', c => set({ cards: { ...get().cards, [c.id]: c } }))
on('card-removed', ({ id }) => { const { [id]: _, ...cards } = get().cards, v = get().viewer; set({ cards, ...(v && 'cardId' in v && v.cardId === id ? { viewer: null } : {}) }) })
on('project', p => { if (p && p.id === get().project?.id) set({ project: p }) })
on('clis', clis => set({ clis, clisReady: true })); on('limits', limits => set({ limits })); on('command', c => run(c.name)); on('focus-card', c => focusCard(c.id)); on('toast', t => toast(t.text, t.tone)); on('pty-exit', e => closePane(e.id))
// The native hook normally takes these first. This catches keys it does not see, such as ones from assistive tools.
window.addEventListener('keydown', e => { const c = commandFor({ key: e.key, meta: e.metaKey, shift: e.shiftKey, alt: e.altKey, control: e.ctrlKey }); if (c) { e.preventDefault(); e.stopPropagation(); if (!e.repeat) run(c) } }, true)
void Promise.all([call('boot'), document.fonts.load("13px 'Geist Mono'"), document.fonts.load("13px 'Geist'")]).then(async ([b]) => {
  set({ settings: b.settings, cards: Object.fromEntries(b.cards.map(c => [c.id, c])), limits: b.limits, clis: b.clis, clisReady: b.clis.length > 0, recents: b.recents })
  if (b.test) window.__cue = { text: screenText, rowOf, get, term }
  if (b.project) await showProject(b.project)
  set({ ready: true }); document.body.dataset.ready = String(Math.round(performance.now()))
})
createRoot(document.getElementById('root')!).render(<App />)

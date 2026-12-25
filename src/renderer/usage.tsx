import { useEffect, useState } from 'react'
import { BUDGETS, budgetName, meter, type MeterRow } from '../shared/guard'
import type { NotifyType } from '../shared/types'
import { focusCard } from './actions'
import { Logo, Model } from './icons'
import { act, call, saveUi, set, sorted, use } from './state'
import { focusTerm } from './term'

export function useNow(ms: number) { const [n, f] = useState(Date.now()); useEffect(() => { const t = setInterval(() => f(Date.now()), ms); return () => clearInterval(t) }, [ms]); return n }
const pct = (r: MeterRow) => r.used === undefined ? r.tone === 'reached' ? 'Limit' : '–' : `${Math.round(r.used * 100)}%`
export const until = (t: number, now: number) => { const s = Math.max(0, Math.ceil((t - now) / 1000)), d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60); return d ? `${d}d ${h}h` : h ? `${h}h ${m}m` : m ? `${m}m ${s % 60}s` : `${s}s` }
const ago = (t: number, now: number) => { const m = Math.floor((now - t) / 60_000); return m < 1 ? 'just now' : m < 60 ? `${m}m ago` : m < 1440 ? `${Math.floor(m / 60)}h ago` : `${Math.floor(m / 1440)}d ago` }
const Bar = ({ r }: { r: MeterRow }) => <span className={`meterbar ${r.tone}`} role="progressbar" aria-label={`${r.label} limit used`} aria-valuemin={0} aria-valuemax={100} aria-valuenow={r.used === undefined ? undefined : Math.round(r.used * 100)}><i style={{ width: `${Math.min(100, (r.used ?? (r.tone === 'reached' ? 1 : 0)) * 100)}%` }} /></span>

export function Meter() {
  const limits = use(s => s.limits), claude = use(s => s.clis.some(c => c.signedIn && c.models.some(m => m.maker === 'claude'))), now = useNow(15_000), m = meter(limits, now)
  if (!claude && !m.rows.length) return null
  return <button className={`meter ${m.stale ? 'stale' : ''}`} aria-label="Claude usage" title={limits ? `Updated ${ago(limits.at, now)}. ⌘U for details` : 'Claude reports limits while an agent runs. ⌘U for details'} onClick={() => set({ sheet: 'usage' })}>
    <Logo maker="claude" size={14} />{m.rows.length ? m.rows.map(r => <span key={r.key} className="meterrow" data-tone={r.tone}><span className="dim">{r.label}</span><Bar r={r} /><span>{r.over ? 'Reset' : pct(r)}</span></span>) : <span className="dim">Limits not available</span>}
  </button>
}

export function SaverOffer() {
  const limits = use(s => s.limits), set_ = use(s => s.settings), now = useNow(15_000), w = meter(limits, now).worst
  if (!w || w.tone === 'ok' || set_.saver || set_.saverAnswered === (w.resetsAt ?? 1)) return null
  return <div className="offer" role="status"><p>Claude has used {pct(w)} of its {w.label === 'Week' ? 'weekly' : '5 hour'} limit. Turn on Saver mode?</p><p className="dim meta">Two agents at most, smaller budgets, and a lighter model for simple tasks.</p>
    <div className="acts"><button className="btn main" onClick={() => saveUi({ saver: true, saverAnswered: w.resetsAt ?? 1 })}>Turn on</button><button className="btn" onClick={() => saveUi({ saverAnswered: w.resetsAt ?? 1 })}>Not now</button></div></div>
}

const NOTES: [NotifyType, string][] = [['done', 'Done'], ['failed', 'Failed'], ['needs_me', 'Needs you'], ['stuck', 'May be stuck'], ['budget', '80% of budget'], ['limit75', 'Limit at 75%'], ['limit90', 'Limit at 90%'], ['reset', 'Limit reset']]
const Budget = ({ value, on, label }: { value: number; on: (n: number) => void; label: string }) => <select aria-label={label} value={value} onChange={e => on(Number(e.target.value))}>{[...new Set([...BUDGETS, value])].sort((a, b) => (a || Infinity) - (b || Infinity)).map(b => <option key={b} value={b}>{budgetName(b)}</option>)}</select>
export function UsagePanel() {
  const limits = use(s => s.limits), cards = use(sorted), s = use(x => x.settings), now = useNow(1000), m = meter(limits, now), close = () => { set({ sheet: null }); focusTerm() }
  const Switch = ({ on, label, flip }: { on: boolean; label: string; flip: () => void }) => <button role="switch" aria-checked={on} aria-label={label} className="switch" onClick={flip}><i /></button>
  return <div role="dialog" aria-label="Usage" className="usage"><h2>Usage</h2><div className="keys" tabIndex={0}>
    <section className="limits">{m.rows.length ? m.rows.map(r => <div key={r.key} className="limit"><div className="row"><Logo maker="claude" size={14} /><span className="grow">{r.key === 'five' ? '5 hour limit' : 'Weekly limit'}</span><b>{r.over ? 'Reset' : r.used === undefined ? 'Reached' : `${pct(r)} used`}</b></div><Bar r={r} /><p className="dim meta">{r.over ? 'It has reset since the last update. The new number comes with the next Claude run.' : r.resetsAt ? `Resets in ${until(r.resetsAt, now)}` : 'Reset time not reported'}</p></div>)
      : <p className="dim">Limits not available. Claude reports them while an agent runs, and Cue never asks just to refresh this.</p>}
      {limits && <p className={m.stale ? 'warn' : 'dim meta'}>Updated {ago(limits.at, now)}{m.stale ? '. This may be out of date.' : ''}</p>}</section>
    <h3>Agents</h3>
    {cards.length ? <table><thead><tr><th>Request</th><th>Tokens</th><th>Budget</th><th>Time</th><th title="What this would cost at list prices. Included in a subscription.">Est. cost</th></tr></thead><tbody>{cards.map(c => <tr key={c.id}><td><button className="cut" title={c.request} onClick={() => { set({ sheet: null }); focusCard(c.id) }}>{c.request}</button><span className="dim meta"><Model model={c.model} size={12} /></span></td><td>{c.usage?.outputTokens !== undefined ? ((c.usage.inputTokens ?? 0) + c.usage.outputTokens).toLocaleString() : '–'}</td><td><Budget label={`Budget for ${c.request}`} value={c.budget ?? 0} on={b => void act(call('setBudget', { id: c.id, budget: b }))} /></td><td>{c.startedAt ? until((c.doneAt ?? now) - c.startedAt, 0) : '–'}</td><td>{c.usage?.costUsd !== undefined ? c.usage.costUsd < .01 ? '<$0.01' : `$${c.usage.costUsd.toFixed(2)}` : '–'}</td></tr>)}</tbody></table> : <p className="dim">No agents yet.</p>}
    <h3>Guardrails</h3>
    <div><span>Agents at once{s.saver && s.agentLimit > 2 ? ' (2 in Saver mode)' : ''}</span><span className="row"><button className="ghost" aria-label="Fewer agents" disabled={s.agentLimit <= 1} onClick={() => saveUi({ agentLimit: s.agentLimit - 1 })}>−</button><span aria-label="Agent limit">{s.agentLimit}</span><button className="ghost" aria-label="More agents" disabled={s.agentLimit >= 8} onClick={() => saveUi({ agentLimit: s.agentLimit + 1 })}>+</button></span></div>
    <div><span>Token budget for new tasks</span><Budget label="Token budget for new tasks" value={s.taskBudget} on={n => saveUi({ taskBudget: n })} /></div>
    <div><span>Saver mode <span className="dim">2 agents, 40% budgets, lighter model for simple tasks</span></span><Switch label="Saver mode" on={s.saver} flip={() => saveUi({ saver: !s.saver })} /></div>
    <h3>Notify me, only while Cue is in the background</h3>
    <div className="notes">{NOTES.map(([k, l]) => <label key={k}><Switch label={`Notify: ${l}`} on={s.notifications && s.notify[k]} flip={() => saveUi({ notifications: true, notify: { ...(s.notifications ? s.notify : Object.fromEntries(NOTES.map(([x]) => [x, false])) as typeof s.notify), [k]: !(s.notifications && s.notify[k]) } })} /><span>{l}</span></label>)}</div>
    <p className="dim meta" style={{ paddingTop: 12 }}>Token counts include context the model reads again on each step. Estimated cost uses list prices, not what your plan charges.</p>
  </div><button className="sr" onClick={close}>Close usage</button></div>
}

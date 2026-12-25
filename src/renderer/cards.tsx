import { useEffect, useRef, useState } from 'react'
import type { Card, PendingRequest } from '../shared/types'
import { Icon, KIND_LABEL, Model } from './icons'
import { act, call, get, models, saveUi, set, sorted, toast, use } from './state'
import { focusCard } from './actions'
import { budgetName, contextFull } from '../shared/guard'
import { SaverOffer, until, useNow } from './usage'

const look = (c: Card): [string, string] => c.state === 'needs_me' ? ['yellow', c.pending?.type === 'pause' ? c.pending.why === 'stuck' ? 'Needs you: may be stuck' : 'Paused at its budget' : 'Needs you'] : c.state === 'failed' ? ['red', c.failure?.kind === 'stopped' ? 'Stopped' : 'Failed'] : c.state === 'working' ? ['blue', 'Working'] : c.state === 'queued' ? ['gray', 'Queued'] : c.state === 'kept' ? ['gray', 'Kept']
  : c.conflicts ? ['orange', 'Conflict'] : c.kind === 'explain' ? ['gray', 'Answered'] : c.proof?.state === 'broken' ? ['red', 'Still broken'] : c.proof?.state === 'partly' ? ['orange', 'Partly fixed'] : c.proof?.state === 'fixed' && c.checks.status !== 'failed' ? ['green', 'Fixed'] : c.checks.status === 'passed' ? ['green', 'Done'] : c.checks.status === 'failed' ? ['red', 'Check failed'] : ['gray', 'Done, not verified']
const time = (ms: number) => { const s = Math.max(0, Math.floor(ms / 1000)); return s < 60 ? `${s}s` : `${Math.floor(s / 60)}m ${s % 60}s` }
function Elapsed({ from }: { from: number }) { const [, f] = useState(0); useEffect(() => { const t = setInterval(() => f(x => x + 1), 1000); return () => clearInterval(t) }, []); return <>{time(Date.now() - from)}</> }
const plural = (n: number, w: string) => `${n} ${w}${n === 1 ? '' : 's'}`

/** Backticks and bold from an answer, as text nodes only. */
export const rich = (s: string) => s.replace(/^```\w*\n?|\n?```$/gm, '').split(/(`[^`\n]+`|\*\*[^*\n]+\*\*)/).map((t, i) => t.length > 2 && t[0] === '`' && t.endsWith('`') ? <code className="in" key={i}>{t.slice(1, -1)}</code> : t.length > 4 && t.startsWith('**') && t.endsWith('**') ? <b key={i}>{t.slice(2, -2)}</b> : t)

export function Cards() {
  const cards = use(sorted), saver = use(s => s.settings.saver), width = use(s => s.settings.cardsWidth), clis = use(s => s.clis), ready = use(s => s.clisReady), missing = ready && !clis.some(c => c.signedIn) ? clis[0] : null
  const drag = (e: React.PointerEvent) => { const el = e.currentTarget as HTMLElement; el.setPointerCapture(e.pointerId); const move = (m: PointerEvent) => set({ settings: { ...get().settings, cardsWidth: Math.round(Math.max(280, Math.min(720, innerWidth - m.clientX))) } }); el.addEventListener('pointermove', move); el.addEventListener('pointerup', () => { el.removeEventListener('pointermove', move); saveUi({ cardsWidth: get().settings.cardsWidth }) }, { once: true }) }
  return <aside className="cards" style={{ width }} aria-label="Agents"><div className="drag" onPointerDown={drag} />
    <div className="sect"><span>Agents</span>{saver && <button className="ghost" title="Saver mode is on. Click for details" onClick={() => set({ sheet: 'usage' })}>Saver</button>}</div><SaverOffer />
    {cards.length ? <div className="cardlist">{cards.map((c, i) => <CardView key={c.id} c={c} n={i + 1} />)}</div>
      : <div className="empty" style={{ justifyContent: 'flex-start', paddingTop: '30%' }}>{missing ? <><p>{missing.hint}</p>{missing.fixCommand && <code className="cmd">{missing.fixCommand}</code>}<button className="btn" onClick={() => void act(call('detectClis'))}>Check again</button></> : <><p>No agents yet</p><p className="dim">Press ⌘K, pick something, say what you want.</p></>}</div>}
  </aside>
}

function CardView({ c, n }: { c: Card; n: number }) {
  const arriving = use(s => s.arriving === c.id), redirecting = use(s => s.redirecting === c.id), [tone, word] = look(c), [sure, setSure] = useState(false), [wait, setWait] = useState(false)
  const on = async (f: () => Promise<unknown>) => { setWait(true); await act(f()); setWait(false) }
  const id = { id: c.id }, B = (p: { label: string; main?: boolean; go: () => void }) => <button className={`btn ${p.main ? 'main' : ''}`} disabled={wait} onClick={p.go}>{p.label}</button>
  const toss = <B label={sure ? 'Toss for good?' : 'Toss'} go={() => { if (!sure) { setSure(true); setTimeout(() => setSure(false), 4000) } else void on(() => call('toss', id)) }} />
  const redirect = <B label="Redirect" go={() => set({ redirecting: redirecting ? null : c.id, fresh: false })} />, log = <B label="Open log" go={() => set({ viewer: { type: 'log', cardId: c.id } })} />
  const keep = async () => { const r = await call('keep', id); if (r.ok) toast('Kept. The changes are in your folder, not staged.') }
  const undo = async () => { const r = await call('undo', id); if (r.ok) toast('Undone. Your earlier files are back.'); else toast(r.message, 'error') }
  const used = (c.usage?.inputTokens ?? 0) + (c.usage?.outputTokens ?? 0), full = contextFull(c.usage?.contextTokens, c.usage?.contextWindow), idle = c.state === 'done' || c.state === 'failed' || c.pending?.type === 'pause', now = useNow(c.hold ? 1000 : 60_000)
  const others = use(models).filter((m, i, all) => m.adapter !== c.model.adapter || m.maker !== c.model.maker ? all.findIndex(x => x.adapter === m.adapter && x.maker === m.maker) === i : false).slice(0, 3)
  const swap = others.map(m => <B key={m.key} label={`Use ${m.name}`} go={() => void on(() => call('switchModel', { id: c.id, model: m.key }))} />)
  const k = c.checks, add = c.files.reduce((t, f) => t + f.additions, 0), del = c.files.reduce((t, f) => t + f.deletions, 0)
  return <article id={`card-${c.id}`} data-card={c.id} data-state={c.state} className={`card ${arriving ? 'arriving' : ''}`} tabIndex={-1} style={{ '--tone': `var(--${c.overlaps.length && c.state !== 'needs_me' && c.state !== 'failed' ? 'orange' : tone})` } as React.CSSProperties} aria-label={`${word}: ${c.request}`}>
    <div className="row"><span className={`status ${c.state === 'working' ? 'live' : ''}`} style={{ '--tone': `var(--${tone})` } as React.CSSProperties}><i />{word}</span><span className="grow" /><span className="dim meta">{c.state === 'working' && c.startedAt ? <Elapsed from={c.startedAt} /> : c.doneAt && c.startedAt ? time(c.doneAt - c.startedAt) : ''}</span>{n < 10 && <span className="dim meta mono" title={`Jump with ⌘${n}`}>{n}</span>}</div>
    <div className="row" style={{ alignItems: 'flex-start' }}><span title={KIND_LABEL[c.kind]} aria-label={KIND_LABEL[c.kind]} style={{ paddingTop: 3 }}><Icon name={c.kind} /></span><div className="req" title={c.request}>{c.redirects.at(-1) ?? c.request}</div></div>
    <div className="meta" data-model={c.model.id}><Model model={c.model} /></div>
    {c.state === 'queued' && <p className="dim">{c.hold ? c.hold.why === 'reached' ? `Claude's ${c.hold.label === 'Week' ? 'weekly' : '5 hour'} limit is reached. ${c.hold.resetsAt ? `This starts by itself in ${until(c.hold.resetsAt, now)}.` : ''}` : `Claude is at ${Math.round((c.hold.used ?? 0) * 100)}% of its ${c.hold.label === 'Week' ? 'weekly' : '5 hour'} limit. Start another agent now, or let it wait for the one running?` : c.notices.includes('Paused when Cue closed') ? 'Paused when Cue closed' : `Number ${c.queuePosition ?? 1} in the queue`}</p>}
    {c.state === 'working' && <p className="dim mono cut" title={c.action}>{c.action}</p>}
    {c.state === 'needs_me' && c.pending && <Ask c={c} p={c.pending} wait={wait} on={on} />}
    {c.failure && c.state === 'failed' && <><p>{c.failure.message}</p>{c.failure.output && <pre className="cmd">{c.failure.output.split('\n').slice(-6).join('\n')}</pre>}</>}
    {c.summary && (c.state === 'done' || c.state === 'kept') && <p>{rich(c.summary)}</p>}
    {c.answer && <p className="answer">{rich(c.answer)}</p>}
    {c.files.length > 0 && <button className="meta dim" style={{ textAlign: 'left' }} disabled={c.state === 'working' || c.state === 'needs_me'} title={c.files.map(f => f.path).join('\n')} onClick={() => set({ viewer: { type: 'diff', cardId: c.id } })}>{c.files.length === 1 ? c.files[0]!.path : plural(c.files.length, 'file')}{add + del > 0 && ` +${add} −${del}`}</button>}
    {c.state === 'done' && c.kind !== 'explain' && <button className="check" style={{ textAlign: 'left' }} disabled={!k.command} onClick={() => set({ viewer: { type: 'check', cardId: c.id } })}>
      <span className="status" style={{ '--tone': `var(--${k.status === 'passed' ? 'green' : k.status === 'failed' ? 'red' : 'gray'})` } as React.CSSProperties}><i />{k.status === 'none' ? 'Not verified' : `Exit ${k.exitCode}`}</span><span className={`dim ${k.command ? 'mono' : ''}`} style={{ overflowWrap: 'anywhere' }}>{k.command ?? k.note}{k.failedBefore ? '\nAlso failed before this change' : ''}</span></button>}
    {c.proof && c.state !== 'queued' && <ProofView c={c} />}
    {k.warnings.map(w => <p className="warn" key={w}>{w}</p>)}
    {c.overlaps.map(o => <p className="warn" key={o.file}>Another agent also edits {o.file}</p>)}
    {c.conflicts && c.state === 'done' && <p className="warn">Nothing was changed. These files moved on since the agent started: {c.conflicts.join(', ')}</p>}
    {c.state !== 'kept' && c.leftOut.map(l => <div className="row meta dim" key={l.path}><span className="grow">Left out {l.path} ({l.why === 'secret' ? 'may hold secrets' : l.why === 'large' ? 'too large' : 'separate repo'})</span>{l.why === 'secret' && (c.state === 'working' || c.state === 'needs_me') && <button className="ghost" onClick={() => void on(() => call('giveSecret', { id: c.id, file: l.path }))}>Give to agent</button>}</div>)}
    {c.state !== 'kept' && c.notices.filter(x => x !== 'Paused when Cue closed').map(x => <p className="meta dim" key={x}>{x}</p>)}
    {c.usage?.outputTokens !== undefined && c.state !== 'kept' && <p className="meta dim">{used.toLocaleString()} {c.budget ? `of ${budgetName(c.budget)} ` : ''}tokens</p>}
    {full !== null && full > .7 && c.state !== 'kept' && <p className="warn">Context is {Math.round(full * 100)}% full.{idle ? ' Compact it, or continue in a fresh session with a short handoff.' : ' You can compact it once it stops.'}</p>}
    {redirecting && <Redirect id={c.id} />}
    <div className="acts">
      {c.state === 'queued' && <><B main={c.hold?.why === 'near'} label={c.hold?.why === 'reached' ? 'Try anyway' : 'Start now'} go={() => void on(() => call('startNow', id))} />{c.hold?.why === 'reached' && swap}<B label="Remove" go={() => void on(() => call('toss', id))} /></>}
      {c.pending?.type === 'pause' && <><B main label="Continue" go={() => void on(() => call('unpause', { ...id, how: 'continue' }))} /><B label="Wrap up" go={() => void on(() => call('unpause', { ...id, how: 'wrap' }))} /><B label="Stop" go={() => void on(() => call('unpause', { ...id, how: 'stop' }))} />{redirect}{log}</>}
      {idle && full !== null && full > .7 && c.sessionId && <><B label="Compact" go={() => void on(() => call('compact', id))} /><B label="Fresh session" go={() => set({ redirecting: c.id, fresh: true })} /></>}
      {(c.state === 'working' || c.state === 'needs_me') && c.pending?.type !== 'pause' && <>{log}<B label="Stop" go={() => void on(() => call('stop', id))} /></>}
      {c.state === 'done' && c.kind !== 'explain' && !c.conflicts && c.files.length > 0 && <B main label="Keep" go={() => void on(keep)} />}
      {c.state === 'done' && c.conflicts && <B main label="Resolve with an agent" go={() => void on(async () => focusCard((await call('resolve', id)).id))} />}
      {c.state === 'done' && (c.kind === 'explain' ? <><B main label="Done" go={() => void on(() => call('dismiss', id))} />{redirect}{log}</> : <>{redirect}{toss}{log}</>)}
      {c.state === 'failed' && <>{(c.failure?.kind === 'interrupted' || c.failure?.kind === 'limit') && c.sessionId && c.canResume ? <><B main label={c.failure.kind === 'limit' ? 'Continue' : 'Resume'} go={() => void on(() => call('resume', id))} /><B label="Retry" go={() => void on(() => call('retry', id))} /></> : <B main label="Retry" go={() => void on(() => call('retry', id))} />}{c.failure?.kind === 'limit' && swap}{redirect}{toss}{log}</>}
      {c.state === 'kept' && <><B label="Undo Keep" go={() => void on(undo)} />{log}</>}
    </div>
  </article>
}
/** Before and After of the command that was pointed at. */
function ProofView({ c }: { c: Card }) {
  const p = c.proof!, open = () => set({ viewer: { type: 'proof', cardId: c.id } })
  const run = (label: string, r: typeof p.before, bad: boolean) => <span className="run"><span className="dim">{label}</span><span className="status" style={{ '--tone': `var(--${!r ? 'gray' : bad ? 'red' : 'green'})` } as React.CSSProperties}><i />{!r ? 'Running' : r.timedOut ? 'Too long' : `Exit ${r.exitCode}`}</span></span>
  if (p.state === 'waiting') return null
  const note = p.state === 'not-reproduced' ? `Couldn't reproduce. ${p.note}` : p.note
  return <button className="proof" disabled={!p.before} onClick={open} aria-label={`Proof: ${p.state}`}><span className="dim mono cut" title={p.command}>{p.command}</span>
    {(p.before || p.state === 'before') && <span className="runs">{run('Before', p.before, p.before?.exitCode !== 0 || p.state !== 'not-reproduced')}{(p.after || p.state === 'after') && run('After', p.after, p.state !== 'fixed')}</span>}
    {note && <span className={p.state === 'not-reproduced' ? 'warn' : 'dim'}>{note}</span>}</button>
}
function Ask({ c, p, wait, on }: { c: Card; p: PendingRequest; wait: boolean; on: (f: () => Promise<unknown>) => Promise<void> }) {
  const [a, setA] = useState<Record<string, string>>({}), d = (decision: 'once' | 'agent' | 'deny') => void on(() => call('decide', { id: c.id, ask: p.id, decision }))
  if (p.type === 'permission') return <>{p.reason && <p className="dim">{p.reason}</p>}<pre className="cmd">{p.command}</pre>{p.risk && <p className="warn">{p.risk}</p>}<div className="acts"><button className="btn main" disabled={wait} onClick={() => d('once')}>Allow once</button>{p.canAlwaysAllow && <button className="btn" disabled={wait} onClick={() => d('agent')}>Allow for this agent</button>}<button className="btn" disabled={wait} onClick={() => d('deny')}>Deny</button></div></>
  if (p.type === 'rerun') return <><p>Rerun your command to prove the fix?</p><pre className="cmd">{p.command}</pre><p className="warn">{p.risk}</p><p className="dim meta">It runs in the agent's copy now, and again after the change.</p><div className="acts"><button className="btn main" disabled={wait} onClick={() => d('once')}>Rerun it</button><button className="btn" disabled={wait} onClick={() => d('deny')}>Skip proof</button></div></>
  if (p.type === 'pause') return <p>{p.message}</p>
  const all = p.questions.every(q => a[q.question]?.trim())
  return <>{p.questions.map(q => <div key={q.question}><p>{q.question}</p><div className="acts">{q.options.map(o => <button key={o.label} className={`chip ${a[q.question] === o.label ? 'on' : ''}`} title={o.description} onClick={() => setA({ ...a, [q.question]: o.label })}>{o.label}</button>)}</div><input className="field" style={{ marginTop: 8 }} aria-label="Your answer" placeholder="Or write your own" value={a[q.question] ?? ''} onChange={e => setA({ ...a, [q.question]: e.target.value })} /></div>)}<div className="acts"><button className="btn main" disabled={!all || wait} onClick={() => void on(() => call('answer', { id: c.id, ask: p.id, answers: a }))}>Answer</button></div></>
}
function Redirect({ id }: { id: string }) {
  const ref = useRef<HTMLInputElement>(null), fresh = use(s => s.fresh), [t, setT] = useState(''); useEffect(() => ref.current?.focus(), [])
  const back = () => { set({ redirecting: null }); focusCard(id) }
  return <input ref={ref} className="field" value={t} onChange={e => setT(e.target.value)} aria-label="New message for this agent" placeholder={fresh ? 'What should the fresh session do?' : 'Tell it what to change, then Enter'} onKeyDown={e => { if (e.key === 'Escape') back(); if (e.key === 'Enter' && t.trim()) { back(); void act(call('redirect', { id, message: t, fresh })) } }} />
}

import { dialog, shell, type BrowserWindow } from 'electron'
import { z } from 'zod'
import { adapters } from './agents/adapters'
import type { Manager } from './agents/manager'
import type { History } from './history'
import type { Projects } from './projects'
import type { Store } from './store'
import type { Terminals } from './terminals'
import type { CliStatus, ContextItem, ModelInfo, TabState } from '../shared/types'

const id = z.string().min(1).max(80), none = z.undefined(), text = z.string().max(100_000), rel = z.string().max(4096), dim = z.number().int().min(1).max(2000), num = z.number().int().optional()
const item = z.discriminatedUnion('type', [
  z.object({ type: z.literal('error'), label: text, text, file: rel.optional(), line: num, command: text.optional(), cwd: rel.optional(), exitCode: num, title: text.optional(), test: text.optional(), tail: text, log: text.optional() }),
  z.object({ type: z.literal('text'), label: text, text, command: text.optional() }),
  z.object({ type: z.literal('path'), label: text, path: rel, dir: z.boolean() })
])
const kind = z.enum(['fix', 'build', 'test', 'explain'])
const pane: z.ZodType<TabState['root']> = z.lazy(() => z.discriminatedUnion('type', [z.object({ type: z.literal('term'), id, cwd: rel.optional() }), z.object({ type: z.literal('split'), dir: z.enum(['row', 'col']), a: pane, b: pane, ratio: z.number().min(0.05).max(0.95) })])) as never
const tabs = z.object({ tabs: z.array(z.object({ id, root: pane, title: z.string().max(200) })).max(50), active: id })
const ui = z.object({ sidebar: z.boolean(), cards: z.boolean(), cardsWidth: z.number().min(280).max(720), fontSize: z.number().min(9).max(28), seeThrough: z.number().min(0).max(90), defaultModel: z.string().max(200).nullable(), agentLimit: z.number().int().min(1).max(8), taskBudget: z.number().int().min(0).max(50_000_000), saver: z.boolean(), saverAnswered: z.number(), notifications: z.boolean(), notify: z.object({ done: z.boolean(), failed: z.boolean(), needs_me: z.boolean(), stuck: z.boolean(), budget: z.boolean(), limit75: z.boolean(), limit90: z.boolean(), reset: z.boolean() }) }).partial()

const def = <S extends z.ZodType, R>(schema: S, run: (a: z.infer<S>) => R) => ({ schema, run })

export function createApi(c: { win: () => BrowserWindow | null; store: Store; manager: Manager; projects: Projects; history: History; terms: Terminals; emitClis: (c: CliStatus[]) => void }) {
  const { store, manager, projects, history, terms } = c
  const project = () => { if (!projects.current) throw new Error('Open a project first.'); return projects.current }
  const model = (key: string): ModelInfo => { const m = manager.clis.flatMap(x => x.models).find(x => x.key === key); if (!m) throw new Error('That model is not available right now.'); return m }
  const detect = async () => { manager.clis = await Promise.all(adapters.map(a => a.detect().catch((e): CliStatus => ({ id: a.id, name: a.name, installed: false, signedIn: false, models: [], limits: a.limits, hint: String(e.message) })))); c.emitClis(manager.clis); return manager.clis }
  const mine = (i: string) => { if (!manager.cards().some(x => x.id === i)) throw new Error('That card is gone.'); return i }
  return {
    boot: def(none, () => ({ settings: store.settings(), project: projects.current, cards: manager.cards(), clis: manager.clis, limits: manager.limits, tabs: projects.current ? store.tabs(projects.current.id) : null, recents: store.get<string[]>('recents', []), home: process.env.HOME ?? '/', test: !!process.env.CUE_FAKE_AGENT })),
    detectClis: def(none, detect),
    saveUi: def(ui, a => { const s = store.saveSettings(a); if ('agentLimit' in a || 'saver' in a) manager.pump(); return s }),
    pickProject: def(none, async () => { const w = c.win(); if (!w) return null; const r = await dialog.showOpenDialog(w, { properties: ['openDirectory', 'createDirectory'], message: 'Open a project' }); return r.canceled || !r.filePaths[0] ? null : projects.open(r.filePaths[0]) }),
    openProject: def(z.object({ path: rel }), a => projects.open(a.path)),
    recentProjects: def(none, () => store.projects().slice(0, 8).map(p => ({ path: p.path, name: p.name }))),
    projectTabs: def(z.object({ id }), a => store.tabs(a.id)),
    initGit: def(none, () => projects.init()),
    saveTabs: def(z.object({ project: id, state: tabs }), a => store.set(`tabs:${a.project}`, a.state)),
    listDir: def(z.object({ path: rel }), a => projects.list(a.path)),
    readFile: def(z.object({ path: rel }), a => projects.read(a.path)),
    fileDiff: def(z.object({ path: rel }), a => projects.diff(a.path)),
    termCreate: def(z.object({ id, cwd: rel.optional(), cols: dim, rows: dim }), a => terms.create(a.id, a.cwd ?? project().path, a.cols, a.rows)),
    termWrite: def(z.object({ id, data: z.string().max(5_000_000) }), a => terms.write(a.id, a.data)),
    termResize: def(z.object({ id, cols: dim, rows: dim }), a => terms.resize(a.id, a.cols, a.rows)),
    termAck: def(z.object({ id, n: z.number().min(0) }), a => terms.ack(a.id, a.n)),
    termKill: def(z.object({ id }), a => terms.kill(a.id)),
    commandStart: def(z.object({ id, command: text, cwd: rel }), a => history.start(a.id, a.command, a.cwd)),
    commandEnd: def(z.object({ id, exitCode: z.number().int() }), a => history.end(a.id, a.exitCode)),
    openLink: def(z.object({ url: z.string().url().max(4096) }), a => { if (/^https?:$/.test(new URL(a.url).protocol)) return shell.openExternal(a.url) }),
    start: def(z.object({ request: z.string().trim().min(1).max(20_000), kind, items: z.array(item).max(20), model: z.string(), keepDefault: z.boolean().optional() }), a => {
      store.set('recents', [a.request, ...store.get<string[]>('recents', []).filter(r => r !== a.request)].slice(0, 50)); if (!a.keepDefault) store.saveSettings({ defaultModel: a.model })
      return manager.start(project(), { request: a.request, kind: a.kind, items: a.items as ContextItem[], model: model(a.model) })
    }),
    decide: def(z.object({ id, ask: z.string(), decision: z.enum(['once', 'agent', 'deny']) }), a => manager.decide(mine(a.id), a.ask, a.decision)),
    answer: def(z.object({ id, ask: z.string(), answers: z.record(z.string(), text) }), a => manager.answer(mine(a.id), a.ask, a.answers)),
    stop: def(z.object({ id }), a => manager.stop(a.id)), startNow: def(z.object({ id }), a => manager.startNow(a.id)),
    retry: def(z.object({ id }), a => manager.retry(a.id)), resume: def(z.object({ id }), a => manager.resume(a.id)),
    redirect: def(z.object({ id, message: z.string().trim().min(1).max(20_000), fresh: z.boolean().optional() }), a => manager.redirect(a.id, a.message, a.fresh)),
    unpause: def(z.object({ id, how: z.enum(['continue', 'wrap', 'stop']) }), a => manager.unpause(a.id, a.how)), compact: def(z.object({ id }), a => manager.compact(a.id)),
    setBudget: def(z.object({ id, budget: z.number().int().min(0).max(50_000_000) }), a => manager.setBudget(a.id, a.budget)), switchModel: def(z.object({ id, model: z.string() }), a => manager.switchModel(a.id, model(a.model))),
    keep: def(z.object({ id }), a => manager.keep(a.id)), undo: def(z.object({ id }), a => manager.undo(a.id)), toss: def(z.object({ id }), a => manager.toss(a.id)), dismiss: def(z.object({ id }), a => manager.dismiss(a.id)), resolve: def(z.object({ id }), a => manager.resolve(a.id)),
    giveSecret: def(z.object({ id, file: rel }), a => manager.giveSecret(a.id, a.file)),
    cardDiff: def(z.object({ id }), a => manager.diff(a.id)), cardLog: def(z.object({ id }), a => store.logs(mine(a.id)))
  }
}
export type Api = ReturnType<typeof createApi>
export type ApiArgs<K extends keyof Api> = z.infer<Api[K]['schema']>
export type ApiResult<K extends keyof Api> = Awaited<ReturnType<Api[K]['run']>>

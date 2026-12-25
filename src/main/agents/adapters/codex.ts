import fs from 'node:fs'
import { exec } from '../../exec'
import { dirs, loginEnv, which } from '../../paths'
import { Tracked } from '../../proc'
import { explainFailure } from '../failures'
import { makerOf } from '../../../shared/makers'
import type { CliStatus, ModelInfo } from '../../../shared/types'
import { relTo, short } from './lines'
import { Rpc } from './rpc'
import type { AgentAdapter } from './types'

const LIMITS = ['Commands that stay inside the worktree run in Codex\'s own sandbox without asking. Network access and outside writes are blocked there or shown to you.', 'Model name comes from the Codex thread.']
const HELLO = { clientInfo: { name: 'cue', title: 'Cue', version: '0.1.0' } }

export const codex: AgentAdapter = {
  id: 'codex', name: 'Codex', canResume: true, canAskPermission: true, limits: LIMITS,

  async detect(): Promise<CliStatus> {
    const s: CliStatus = { id: 'codex', name: 'Codex', installed: false, signedIn: false, models: [], limits: LIMITS }
    const bin = await which('codex')
    if (!bin) return { ...s, hint: 'Install Codex, then sign in.', fixCommand: 'npm install -g @openai/codex' }
    const env = await loginEnv(), cwd = dirs.scratch()
    const v = await exec(bin, ['--version'], { cwd, env, timeout: 15_000 })
    s.installed = true; s.version = v.stdout.toString().trim().split(' ').pop()
    const run = new Tracked(bin, ['app-server'], { cwd, env }, 'detect-codex')
    try {
      const rpc = new Rpc(run, { notify: () => {}, request: (id) => rpc.refuse(id, 'not supported'), closed: () => {} })
      const limit = new Promise<never>((_, no) => setTimeout(() => no(new Error('timeout')), 20_000).unref())
      await Promise.race([(async () => {
        await rpc.call('initialize', HELLO); rpc.notify('initialized')
        const { account } = await rpc.call('account/read', {})
        if (!account) return
        s.signedIn = true
        const billing: ModelInfo['billing'] = account.type === 'chatgpt' ? 'subscription' : account.type === 'apiKey' ? 'per-use' : 'unknown'
        const { data } = await rpc.call('model/list', {})
        s.models = data.filter((m: any) => !m.hidden).map((m: any) => ({ key: `codex:${m.model}`, adapter: 'codex', id: m.model, name: m.displayName, maker: makerOf(m.model), billing, ...(makerOf(m.model) === 'openai' ? {} : { via: 'Codex' }) }))
      })(), limit])
    } catch { /* fall through to the hint */ } finally { void run.stop() }
    if (!s.signedIn) { s.hint = 'Sign in with your ChatGPT account.'; s.fixCommand = 'codex login' }
    return s
  },

  start(o, on) {
    let run: Tracked | null = null, rpc: Rpc | null = null, finished = false, stopped = false, last = ''
    const kinds = new Map<string, { rpcId: number | string; method: string; questions?: any[] }>()
    const fail = (t: string, code?: number | null) => { if (!finished && !stopped) { finished = true; on({ type: 'failed', failure: explainFailure(t, 'Codex', code) }) } }

    void (async () => {
      const bin = await which('codex')
      if (stopped) return
      if (!bin) return fail('Codex is not installed')
      run = new Tracked(bin, ['app-server'], { cwd: o.cwd, env: o.env }, o.owner)
      rpc = new Rpc(run, { notify, request, closed: (t, c) => fail(t, c) })
      await rpc.call('initialize', HELLO); rpc.notify('initialized')
      // approvalsReviewer "user" keeps approvals with the person, whatever config.toml says.
      const setup = { cwd: o.cwd, model: o.model, approvalPolicy: 'on-request', approvalsReviewer: 'user', sandbox: o.readOnly ? 'read-only' : 'workspace-write' }
      const t = o.resume ? await rpc.call('thread/resume', { threadId: o.resume, excludeTurns: true, ...setup }) : await rpc.call('thread/start', setup)
      on({ type: 'session', id: t.thread.id }); on({ type: 'model', id: t.model })
      const images = (o.images ?? []).filter(f => fs.existsSync(f)).map(path => ({ type: 'localImage', path }))
      await rpc.call('turn/start', { threadId: t.thread.id, input: [{ type: 'text', text: o.prompt, text_elements: [] }, ...images],
        sandboxPolicy: o.readOnly ? { type: 'readOnly', networkAccess: false } : { type: 'workspaceWrite', writableRoots: [o.cwd], networkAccess: false, excludeTmpdirEnvVar: false, excludeSlashTmp: false } })
    })().catch(e => fail(`${e.message}\n${rpc?.stderr ?? ''}`))

    function notify(method: string, p: any) {
      const it = p?.item
      if (method === 'model/rerouted' && p.toModel) return on({ type: 'model', id: p.toModel })
      if (method === 'thread/settings/updated' && p.threadSettings?.model) return on({ type: 'model', id: p.threadSettings.model })
      if (method === 'item/started') {
        if (it.type === 'commandExecution') { const c = plain(it); on({ type: 'action', text: `Running ${short(c, 80)}` }); on({ type: 'log', kind: 'tool', text: `$ ${c}` }) }
        if (it.type === 'fileChange') { const f = it.changes.map((c: any) => relTo(o.cwd, c.path)).join(', '); on({ type: 'action', text: `Editing ${short(f, 80)}` }); on({ type: 'log', kind: 'tool', text: `Edit ${f}` }) }
        if (it.type === 'reasoning') on({ type: 'action', text: 'Thinking' })
        if (it.type === 'webSearch') on({ type: 'action', text: `Searching the web for ${short(it.query ?? '', 60)}` })
      }
      if (method === 'item/completed') {
        if (it.type === 'agentMessage' && it.text?.trim()) { last = it.text; on({ type: 'text', text: it.text }) }
        if (it.type === 'commandExecution' && it.aggregatedOutput) on({ type: 'log', kind: it.exitCode ? 'error' : 'output', text: it.aggregatedOutput.slice(0, 8000) })
      }
      if (method === 'thread/tokenUsage/updated') { const u = p.tokenUsage.total; on({ type: 'usage', usage: { inputTokens: u.inputTokens, outputTokens: u.outputTokens } }) }
      if (method === 'error' && !p.willRetry) on({ type: 'log', kind: 'error', text: p.error?.message ?? 'Codex reported an error' })
      if (method === 'turn/completed') {
        if (p.turn.status === 'completed') { if (!finished) { finished = true; on({ type: 'done', summary: last }) } }
        else fail(`${p.turn.error?.message ?? 'The turn did not finish'}\n${JSON.stringify(p.turn.error?.codexErrorInfo ?? '')}`)
        void run?.stop()
      }
    }
    function request(id: number | string, method: string, p: any) {
      const key = String(id)
      if (method === 'item/commandExecution/requestApproval') { kinds.set(key, { rpcId: id, method }); return on({ type: 'permission', id: key, command: p.command ? plain(p) : `Network access to ${p.networkApprovalContext?.host ?? 'a server'}`, reason: p.reason ?? undefined }) }
      if (method === 'item/fileChange/requestApproval') { kinds.set(key, { rpcId: id, method }); return on({ type: 'permission', id: key, command: `Write files${p.grantRoot ? ` under ${p.grantRoot}` : ' outside the worktree'}`, reason: p.reason ?? undefined }) }
      if (method === 'item/tool/requestUserInput') { kinds.set(key, { rpcId: id, method, questions: p.questions }); return on({ type: 'question', id: key, questions: p.questions.map((q: any) => ({ question: q.question, multi: false, options: q.options ?? [] })) }) }
      rpc!.refuse(id, 'Cue does not support this request')
    }
    return {
      decide: (id, d) => { const k = kinds.get(id); if (k) { kinds.delete(id); rpc?.reply(k.rpcId, { decision: d === 'allow' ? 'accept' : 'decline' }) } },
      answer: (id, a) => { const k = kinds.get(id); if (k) { kinds.delete(id); rpc?.reply(k.rpcId, { answers: Object.fromEntries((k.questions ?? []).map(q => [q.id, { answers: [a[q.question] ?? ''] }])) }) } },
      stop: async () => { stopped = true; await run?.stop() }
    }
  }
}
/** Codex wraps commands in `zsh -lc '…'`. Its parsed form is what the person should read. */
const plain = (it: any): string => {
  const parts = (it.commandActions ?? []).map((a: any) => a.command).filter(Boolean)
  const m = String(it.command ?? '').match(/^\S*sh -l?c (['"])([\s\S]*)\1$/)
  return m ? (m[1] === '"' ? m[2]!.replace(/\\(["\\$`])/g, '$1') : m[2]!.replace(/'\\''/g, "'")) : it.command ?? parts.join(' && ')
}

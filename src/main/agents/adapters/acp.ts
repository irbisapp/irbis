import fs from 'node:fs'
import { Tracked } from '../../proc'
import { explainFailure } from '../failures'
import { relTo, short } from './lines'
import { Rpc } from './rpc'
import type { AgentEvent, AgentRun, RunOptions } from './types'

export const ACP_HELLO = { protocolVersion: 1, clientCapabilities: { fs: { readTextFile: false, writeTextFile: false }, terminal: false }, clientInfo: { name: 'cue', title: 'Cue', version: '0.1.0' } }

interface AcpSetup { cli: string; bin: () => Promise<string | null>; args: (o: RunOptions) => string[]; env?: (o: RunOptions) => NodeJS.ProcessEnv; mode?: (o: RunOptions) => string }

/** One run over the Agent Client Protocol. Gemini and OpenCode both speak it. */
export function startAcp(c: AcpSetup, o: RunOptions, on: (e: AgentEvent) => void): AgentRun {
  let run: Tracked | null = null, rpc: Rpc | null = null, finished = false, stopped = false, replaying = false
  let text = '', summary = '', cost: number | undefined
  const asks = new Map<string, { rpcId: number | string; options: any[] }>(), titles = new Map<string, string>()
  const fail = (t: string, code?: number | null) => { if (!finished && !stopped) { finished = true; on({ type: 'failed', failure: explainFailure(t, c.cli, code) }) } }
  const flush = () => { if (text.trim()) { summary = text.trim(); on({ type: 'text', text: summary }) } text = '' }
  const modelFrom = (s: any): string | undefined => s?.configOptions?.find((x: any) => x.id === 'model' || x.category === 'model')?.currentValue ?? s?.models?.currentModelId

  void (async () => {
    const bin = await c.bin()
    if (stopped) return
    if (!bin) return fail(`${c.cli} is not installed`)
    run = new Tracked(bin, c.args(o), { cwd: o.cwd, env: { ...o.env, ...c.env?.(o) } }, o.owner)
    rpc = new Rpc(run, { notify, request, closed: (t, code) => fail(t, code) })
    await rpc.call('initialize', ACP_HELLO)
    let sid = o.resume, s: any
    if (sid) { replaying = true; s = await rpc.call('session/load', { sessionId: sid, cwd: o.cwd, mcpServers: [] }); replaying = false }
    else { s = await rpc.call('session/new', { cwd: o.cwd, mcpServers: [] }); sid = s.sessionId as string }
    on({ type: 'session', id: sid! })
    let model = modelFrom(s)
    if (o.model && model !== o.model) {
      const byOption = s?.configOptions?.find((x: any) => x.id === 'model' || x.category === 'model')
      const r = byOption ? await rpc.call('session/set_config_option', { sessionId: sid, configId: byOption.id, value: o.model }) : s?.models ? await rpc.call('session/set_model', { sessionId: sid, modelId: o.model }) : null
      model = modelFrom(r) ?? o.model
    }
    if (model) on({ type: 'model', id: model })
    const mode = c.mode?.(o)
    if (mode && s?.modes?.availableModes?.some((m: any) => m.id === mode)) await rpc.call('session/set_mode', { sessionId: sid, modeId: mode })
    else if (mode && s?.configOptions?.some((x: any) => x.id === 'mode' && x.options?.some((y: any) => y.value === mode))) await rpc.call('session/set_config_option', { sessionId: sid, configId: 'mode', value: mode })
    const images = (o.images ?? []).filter(f => fs.existsSync(f)).map(f => ({ type: 'image', mimeType: 'image/png', data: fs.readFileSync(f).toString('base64') }))
    const r = await rpc.call('session/prompt', { sessionId: sid, prompt: [{ type: 'text', text: o.prompt }, ...images] })
    flush()
    if (r.usage) on({ type: 'usage', usage: { inputTokens: r.usage.inputTokens + (r.usage.cachedReadTokens ?? 0), outputTokens: r.usage.outputTokens, costUsd: cost } })
    if (finished || stopped) return
    if (r.stopReason === 'end_turn') { finished = true; on({ type: 'done', summary }) } else fail(`${c.cli} stopped early: ${r.stopReason}`)
    void run.stop()
  })().catch(e => fail(`${e.message}\n${rpc?.stderr ?? ''}`))

  function notify(method: string, p: any) {
    if (method !== 'session/update' || replaying) return
    const u = p.update
    switch (u.sessionUpdate) {
      case 'agent_message_chunk': text += u.content?.text ?? ''; break
      case 'agent_thought_chunk': on({ type: 'action', text: 'Thinking' }); break
      case 'config_option_update': { const m = modelFrom(u); if (m) on({ type: 'model', id: m }); break }
      case 'usage_update': cost = u.cost?.currency === 'USD' ? u.cost.amount : cost; break
      case 'tool_call': case 'tool_call_update': {
        const id = u.toolCallId, t = u.rawInput?.command ? `$ ${u.rawInput.command}` : label(u)
        if (t && titles.get(id) !== t && u.status !== 'completed' && u.status !== 'failed') { flush(); titles.set(id, t); on({ type: 'action', text: u.rawInput?.command ? `Running ${short(u.rawInput.command, 80)}` : short(t, 90) }); on({ type: 'log', kind: 'tool', text: t }) }
        if (u.status === 'completed' || u.status === 'failed') {
          const out = (u.content ?? []).map((x: any) => x.content?.text ?? (x.type === 'diff' ? `Changed ${relTo(o.cwd, x.path)}` : '')).filter(Boolean).join('\n')
          if (out) on({ type: 'log', kind: u.status === 'failed' ? 'error' : 'output', text: out.slice(0, 8000) })
        }
      }
    }
  }
  const label = (u: any) => { const f = u.locations?.map((l: any) => relTo(o.cwd, l.path)).filter((x: string) => x && x !== o.cwd).join(', '); const verb = u.kind === 'edit' ? 'Edit' : u.kind === 'read' ? 'Read' : u.kind === 'search' ? 'Search' : ''; return verb && f ? `${verb} ${f}` : u.title && u.title !== 'bash' ? u.title : '' }

  function request(id: number | string, method: string, p: any) {
    if (method !== 'session/request_permission') return rpc!.refuse(id, 'Cue does not support this request')
    const key = String(id), t = p.toolCall
    asks.set(key, { rpcId: id, options: p.options })
    on({ type: 'permission', id: key, command: t.rawInput?.command ?? (t.rawInput?.url ? `Fetch ${t.rawInput.url}` : label(t) || t.title || 'An action'), reason: t.rawInput?.description })
  }
  return {
    decide: (id, d) => {
      const a = asks.get(id); if (!a) return
      asks.delete(id)
      // Always the one-time option. Cue keeps its own memory of what is allowed.
      const opt = a.options.find(x => x.kind === (d === 'allow' ? 'allow_once' : 'reject_once'))
      rpc?.reply(a.rpcId, { outcome: opt ? { outcome: 'selected', optionId: opt.optionId } : { outcome: 'cancelled' } })
    },
    stop: async () => { stopped = true; await run?.stop() }
  }
}

/** Opens a session only to read the model list. */
export async function acpModels(bin: string, args: string[], env: NodeJS.ProcessEnv, cwd: string, owner: string): Promise<{ id: string; name: string }[]> {
  const run = new Tracked(bin, args, { cwd, env }, owner)
  try {
    const rpc = new Rpc(run, { notify: () => {}, request: id => rpc.refuse(id, 'no'), closed: () => {} })
    const work = (async () => {
      await rpc.call('initialize', ACP_HELLO)
      const s = await rpc.call('session/new', { cwd, mcpServers: [] })
      const opt = s.configOptions?.find((x: any) => x.id === 'model' || x.category === 'model')
      const flat = (l: any[]): any[] => l.flatMap(x => x.options ? flat(x.options) : [x])
      return opt ? flat(opt.options).map((x: any) => ({ id: x.value, name: x.name })) : (s.models?.availableModels ?? []).map((m: any) => ({ id: m.modelId, name: m.name }))
    })()
    return await Promise.race([work, new Promise<never>((_, no) => setTimeout(() => no(new Error('timeout')), 25_000).unref())])
  } finally { void run.stop() }
}

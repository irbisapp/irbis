import crypto from 'node:crypto'
import fs from 'node:fs'
import path from 'node:path'
import { exec } from '../../exec'
import { loginEnv, which } from '../../paths'
import { Tracked } from '../../proc'
import { explainFailure } from '../failures'
import type { CliStatus, ModelInfo, Question } from '../../../shared/types'
import type { Step } from '../../../shared/guard'
import { jsonLines, relTo, short } from './lines'
import type { AgentAdapter } from './types'

const TOOLS = 'Bash,Read,Edit,Write,NotebookEdit,WebFetch,WebSearch,AskUserQuestion,TodoWrite'
const READ_TOOLS = 'Read,Grep,Glob'
// Settings files are not loaded, so an allow rule or hook in one cannot get around Cue's approvals.
const COMMON = ['-p', '--input-format', 'stream-json', '--output-format', 'stream-json', '--verbose', '--setting-sources', '', '--strict-mcp-config', '--permission-prompt-tool', 'stdio']

const LIMITS = ['Personal Claude settings, hooks, skills and MCP servers are not loaded in Cue runs. The project CLAUDE.md is.']

export const claude: AgentAdapter = {
  id: 'claude', name: 'Claude Code', canResume: true, canAskPermission: true, limits: LIMITS,

  async detect(): Promise<CliStatus> {
    const s: CliStatus = { id: 'claude', name: 'Claude Code', installed: false, signedIn: false, models: [], limits: LIMITS }
    const bin = await which('claude')
    if (!bin) return { ...s, hint: 'Install Claude Code, then sign in.', fixCommand: 'curl -fsSL https://claude.ai/install.sh | bash' }
    const env = await loginEnv(), cwd = env.HOME!
    const [v, a] = await Promise.all([exec(bin, ['--version'], { cwd, env, timeout: 15_000 }), exec(bin, ['auth', 'status'], { cwd, env, timeout: 15_000 })])
    s.installed = true; s.version = v.stdout.toString().trim().split(' ')[0]
    let auth: any = {}; try { auth = JSON.parse(a.stdout.toString()) } catch { /* older CLI */ }
    if (!auth.loggedIn) return { ...s, hint: 'Sign in with your Claude account.', fixCommand: 'claude auth login' }
    s.signedIn = true
    const billing: ModelInfo['billing'] = auth.subscriptionType ? 'subscription' : auth.authMethod ? 'per-use' : 'unknown'
    s.models = await listModels(bin, env, billing)
    if (!s.models.length) s.hint = 'Signed in, but the model list could not be read. Reopen Settings to try again.'
    return s
  },

  start(o, on) {
    const stderr: string[] = [], pending = new Map<string, any>()
    const calls = new Map<string, Omit<Step, 'failed'>>(), seen = new Map<string, any>()
    let last = '', finished = false, stopped = false, run: Tracked | null = null, model = ''
    const send = (m: unknown) => run?.child.stdin?.writable && run.child.stdin.write(JSON.stringify(m) + '\n')
    const reply = (id: string, response: unknown) => { pending.delete(id); send({ type: 'control_response', response: { subtype: 'success', request_id: id, response } }) }
    const fail = (text: string, code?: number | null) => { if (!finished && !stopped) { finished = true; on({ type: 'failed', failure: explainFailure(text, 'Claude Code', code) }) } }

    void (async () => {
      const bin = await which('claude')
      if (stopped) return
      if (!bin) return fail('Claude Code is not installed')
      const memory = ['CLAUDE.md', '.claude/CLAUDE.md'].map(f => path.join(o.cwd, f)).filter(f => fs.existsSync(f)).map(f => fs.readFileSync(f, 'utf8').slice(0, 40_000)).join('\n\n')
      const args = [...COMMON, '--tools', o.readOnly ? READ_TOOLS : TOOLS, '--permission-mode', o.readOnly ? 'manual' : 'acceptEdits', '--disallowedTools', 'Bash(git push *)',
        ...(o.model && o.model !== 'default' ? ['--model', o.model] : []), ...(o.resume ? ['--resume', o.resume] : []), ...(o.dirs?.length ? ['--add-dir', ...o.dirs] : []), ...(memory ? ['--append-system-prompt', `Project instructions from CLAUDE.md:\n\n${memory}`] : [])]
      run = new Tracked(bin, args, { cwd: o.cwd, env: o.env }, o.owner)
      run.child.stdin?.on('error', () => { /* reported through exit */ })
      run.child.stderr?.on('data', d => { stderr.push(String(d)) })
      run.child.on('error', e => fail(e.message))
      run.child.on('exit', code => fail([last, stderr.join('')].join('\n'), code))
      jsonLines(run.child.stdout!, onMessage, l => stderr.push(l + '\n'))
      const images = (o.images ?? []).filter(f => fs.existsSync(f)).map(f => ({ type: 'image', source: { type: 'base64', media_type: 'image/png', data: fs.readFileSync(f).toString('base64') } }))
      send({ type: 'control_request', request_id: 'init', request: { subtype: 'initialize' } })
      send({ type: 'user', message: { role: 'user', content: [...images, { type: 'text', text: o.prompt }] } })
    })().catch(e => fail(String(e)))

    function onMessage(m: any) {
      if (m.type === 'system' && m.subtype === 'init') { on({ type: 'session', id: m.session_id }); return }
      if (m.type === 'assistant' && !m.parent_tool_use_id) {
        const id = m.message?.model
        if (id && id !== '<synthetic>' && id !== model) { model = id; on({ type: 'model', id }) }
        // Parallel tool calls repeat the same message, so each id counts once.
        if (m.message?.id && m.message.usage) {
          seen.set(m.message.id, m.message.usage); const now = tokens(m.message.usage), all = [...seen.values()].map(tokens)
          on({ type: 'usage', scope: 'run', usage: { inputTokens: all.reduce((t, x) => t + x.in, 0), outputTokens: all.reduce((t, x) => t + x.out, 0), contextTokens: now.in + now.out } })
        }
        for (const b of m.message?.content ?? []) {
          if (b.type === 'text' && b.text.trim()) { last = b.text; on({ type: 'text', text: b.text }) }
          if (b.type === 'tool_use') { const t = describe(b.name, b.input, o.cwd); on({ type: 'action', text: t.action }); on({ type: 'log', kind: 'tool', text: t.log }); calls.set(b.id, step(b.name, b.input, t.log)) }
        }
        return
      }
      if (m.type === 'user') {
        for (const b of Array.isArray(m.message?.content) ? m.message.content : []) if (b.type === 'tool_result') {
          const t = typeof b.content === 'string' ? b.content : (b.content ?? []).map((x: any) => x.text ?? '').join('\n')
          if (t.trim()) on({ type: 'log', kind: b.is_error ? 'error' : 'output', text: t.slice(0, 8000) })
          const c = calls.get(b.tool_use_id); if (c) { calls.delete(b.tool_use_id); on({ type: 'step', step: { ...c, failed: !!b.is_error } }) }
          if (!calls.size) on({ type: 'boundary' })
        }
        return
      }
      if (m.type === 'control_request' && m.request?.subtype === 'can_use_tool') {
        const { tool_name: tool, input } = m.request
        pending.set(m.request_id, m.request)
        if (tool === 'AskUserQuestion') {
          const questions: Question[] = (input.questions ?? []).map((q: any) => ({ question: q.question, multi: !!q.multiSelect, options: q.options ?? [] }))
          return on({ type: 'question', id: m.request_id, questions })
        }
        const command = tool === 'Bash' ? input.command : describe(tool, input, o.cwd).log
        return on({ type: 'permission', id: m.request_id, command, reason: m.request.description ?? input.description })
      }
      if (m.type === 'rate_limit_event') return on({ type: 'limits', info: m.rate_limit_info })
      if (m.type === 'control_cancel_request') { pending.delete(m.request_id); return }
      if (m.type === 'result' || (m.stop_reason && m.modelUsage)) {
        // modelUsage and the cost cover the whole session, even after a resume. usage covers only this run.
        const per = Object.entries((m.modelUsage ?? {}) as Record<string, any>), sum = (f: (x: any) => number | undefined) => per.reduce((t, [, x]) => t + (f(x) ?? 0), 0), window = (per.find(([k]) => k === model) ?? per[0])?.[1]?.contextWindow
        if (per.length) on({ type: 'usage', scope: 'session', usage: { inputTokens: sum(x => (x.inputTokens ?? 0) + (x.cacheReadInputTokens ?? 0) + (x.cacheCreationInputTokens ?? 0)), outputTokens: sum(x => x.outputTokens), costUsd: m.total_cost_usd, ...(window ? { contextWindow: window } : {}) } })
        else if (m.usage) { const u = tokens(m.usage); on({ type: 'usage', scope: 'run', usage: { inputTokens: u.in, outputTokens: u.out } }) }
        const text = m.result ?? last
        if (m.is_error || (m.subtype && m.subtype !== 'success')) fail(`${text}\n${(m.errors ?? []).join('\n')}`)
        else if (!finished) { finished = true; on({ type: 'done', summary: text }) }
        run?.child.stdin?.end()
      }
    }
    return {
      decide: (id, d, note) => { const r = pending.get(id); if (r) reply(id, d === 'allow' ? { behavior: 'allow', updatedInput: r.input } : { behavior: 'deny', message: note ?? 'The user denied this. Continue without it.' }) },
      answer: (id, answers) => { const r = pending.get(id); if (r) reply(id, { behavior: 'allow', updatedInput: { ...r.input, answers } }) },
      stop: async () => { stopped = true; await run?.stop() }
    }
  }
}

const tokens = (u: any) => ({ in: (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0), out: u.output_tokens ?? 0 })
const step = (tool: string, i: any, label: string): Omit<Step, 'failed'> => tool === 'Bash' ? { kind: 'command', key: String(i?.command ?? '').trim(), label: short(i?.command ?? '', 120) }
  : ['Edit', 'Write', 'NotebookEdit'].includes(tool) ? { kind: 'edit', key: crypto.createHash('sha1').update(JSON.stringify(i ?? {})).digest('hex'), label } : { kind: 'other', key: label, label }

function describe(tool: string, i: any, cwd: string): { action: string; log: string } {
  const f = relTo(cwd, i?.file_path ?? i?.notebook_path ?? i?.path)
  switch (tool) {
    case 'Bash': return { action: `Running ${short(i.command ?? '', 80)}`, log: `$ ${i.command}` }
    case 'Read': return { action: `Reading ${f}`, log: `Read ${f}` }
    case 'Edit': case 'NotebookEdit': return { action: `Editing ${f}`, log: `Edit ${f}` }
    case 'Write': return { action: `Writing ${f}`, log: `Write ${f}` }
    case 'Grep': case 'Glob': return { action: `Searching for ${short(i.pattern ?? '', 60)}`, log: `Search ${i.pattern}` }
    case 'WebFetch': return { action: `Reading ${short(i.url ?? '', 80)}`, log: `Fetch ${i.url}` }
    case 'WebSearch': return { action: `Searching the web for ${short(i.query ?? '', 60)}`, log: `Web search: ${i.query}` }
    default: return { action: tool, log: `${tool} ${short(JSON.stringify(i ?? {}), 300)}` }
  }
}

/** The CLI lists its models in the reply to `initialize`, without using any of the plan. */
function listModels(bin: string, env: NodeJS.ProcessEnv, billing: ModelInfo['billing']): Promise<ModelInfo[]> {
  return new Promise(resolve => {
    const run = new Tracked(bin, COMMON, { cwd: env.HOME, env }, 'detect-claude')
    const end = (m: ModelInfo[]) => { clearTimeout(t); resolve(m); void run.stop() }
    const t = setTimeout(() => end([]), 20_000)
    run.child.on('error', () => end([])); run.child.stdin?.on('error', () => end([]))
    jsonLines(run.child.stdout!, m => {
      if (m.type !== 'control_response') return
      const seen = new Set<string>(), out: ModelInfo[] = []
      for (const x of m.response?.response?.models ?? []) {
        if (x.value === 'default' || seen.has(x.resolvedModel ?? x.value)) continue
        seen.add(x.resolvedModel ?? x.value)
        const id = x.resolvedModel ?? x.value
        out.push({ key: `claude:${id}`, adapter: 'claude', id, name: /^claude/i.test(x.displayName) ? x.displayName : `Claude ${x.displayName}`, maker: 'claude', billing })
      }
      end(out)
    }, () => { /* not JSON */ })
    run.child.stdin?.write('{"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}\n')
  })
}

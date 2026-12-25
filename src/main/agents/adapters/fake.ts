import { Tracked } from '../../proc'
import { explainFailure } from '../failures'
import { makerOf } from '../../../shared/makers'
import type { CliStatus, ModelInfo } from '../../../shared/types'
import { jsonLines } from './lines'
import type { AgentAdapter } from './types'

/** Test double. Only listed when CUE_FAKE_AGENT points at the script. */
const M: [string, string, string?][] = [['claude-test-1', 'Claude Test 1'], ['gpt-test-2', 'GPT Test 2'], ['deepseek/deepseek-test', 'DeepSeek Test', 'OpenCode'], ['mystery-9', 'Mystery 9']]
const models: ModelInfo[] = M.map(([id, name, via]) => ({ key: `fake:${id}`, adapter: 'fake', id, name, maker: makerOf(id), billing: 'unknown', ...(via ? { via } : {}) }))
export const fake: AgentAdapter = {
  id: 'fake', name: 'Fake agent', canResume: true, canAskPermission: true, limits: [],
  detect: async (): Promise<CliStatus> => ({ id: 'fake', name: 'Fake agent', installed: true, signedIn: true, version: 'test', models, limits: [] }),
  start(o, on) {
    let over = false, err = ''
    const run = new Tracked(process.env.CUE_FAKE_NODE ?? 'node', [process.env.CUE_FAKE_AGENT!, o.model, o.resume ?? '', o.readOnly ? 'ro' : 'rw'], { cwd: o.cwd, env: o.env }, o.owner)
    const fail = (c: number | null) => { if (!over) { over = true; on({ type: 'failed', failure: explainFailure(err, 'Fake agent', c) }) } }
    run.child.on('error', e => { err += e.message; fail(null) }); run.child.on('exit', fail)
    run.child.stderr?.on('data', d => err += d)
    run.child.stdin?.on('error', () => {})
    jsonLines(run.child.stdout!, m => { if (over) return; if (m.type === 'done') over = true; on(m) }, () => {})
    const send = (m: unknown) => run.child.stdin?.write(JSON.stringify(m) + '\n')
    send({ prompt: o.prompt })
    return { decide: (id, d) => send({ id, decision: d }), answer: (id, answers) => send({ id, answers }), stop: async () => { over = true; await run.stop() } }
  }
}

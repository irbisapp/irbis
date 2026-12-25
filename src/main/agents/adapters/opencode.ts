import { exec } from '../../exec'
import { dirs, loginEnv, which } from '../../paths'
import { makerOf } from '../../../shared/makers'
import type { CliStatus } from '../../../shared/types'
import { acpModels, startAcp } from './acp'
import type { AgentAdapter } from './types'

const LIMITS = ['OpenCode cannot ask you multiple-choice questions through Cue.', 'Providers are the ones you set up in OpenCode with opencode auth login.']
const permission = (readOnly: boolean) => ({ '*': 'ask', read: 'allow', glob: 'allow', grep: 'allow', list: 'allow', todowrite: 'allow', todoread: 'allow', edit: readOnly ? 'deny' : 'allow', bash: readOnly ? 'deny' : 'ask', webfetch: 'ask', websearch: 'ask', external_directory: 'ask', doom_loop: 'ask', question: 'deny' })
const config = (readOnly: boolean) => ({ OPENCODE_CONFIG_CONTENT: JSON.stringify({ permission: permission(readOnly), share: 'disabled', autoupdate: false }) })

export const opencode: AgentAdapter = {
  id: 'opencode', name: 'OpenCode', canResume: true, canAskPermission: true, limits: LIMITS,
  async detect(): Promise<CliStatus> {
    const s: CliStatus = { id: 'opencode', name: 'OpenCode', installed: false, signedIn: false, models: [], limits: LIMITS }
    const bin = await which('opencode')
    if (!bin) return { ...s, hint: 'Install OpenCode for DeepSeek, MiniMax and other models, then add a provider.', fixCommand: 'npm install -g opencode-ai' }
    const env = await loginEnv(), cwd = dirs.scratch()
    s.installed = true; s.version = (await exec(bin, ['--version'], { cwd, env, timeout: 20_000 })).stdout.toString().trim()
    try {
      const models = await acpModels(bin, ['acp'], { ...env, ...config(true) }, cwd, 'detect-opencode')
      s.signedIn = models.length > 0
      s.models = models.map(m => ({ key: `opencode:${m.id}`, adapter: 'opencode', id: m.id, name: m.name.split('/').pop()!, maker: makerOf(m.id), via: 'OpenCode', billing: /^opencode\/.*-free$/.test(m.id) ? 'free' : 'unknown' }))
    } catch { /* hint below */ }
    if (!s.signedIn) { s.hint = 'Add a provider in OpenCode.'; s.fixCommand = 'opencode auth login' }
    return s
  },
  start: (o, on) => startAcp({ cli: 'OpenCode', bin: () => which('opencode'), args: () => ['acp'], env: x => config(x.readOnly), mode: x => x.readOnly ? 'plan' : 'build' }, o, on)
}

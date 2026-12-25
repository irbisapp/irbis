import { exec } from '../../exec'
import { dirs, loginEnv, which } from '../../paths'
import { makerOf } from '../../../shared/makers'
import type { CliStatus } from '../../../shared/types'
import { acpModels, startAcp } from './acp'
import type { AgentAdapter } from './types'

const LIMITS = ['Gemini cannot ask you multiple-choice questions through Cue.']

export const gemini: AgentAdapter = {
  id: 'gemini', name: 'Gemini', canResume: true, canAskPermission: true, limits: LIMITS,
  async detect(): Promise<CliStatus> {
    const s: CliStatus = { id: 'gemini', name: 'Gemini', installed: false, signedIn: false, models: [], limits: LIMITS }
    const bin = await which('gemini')
    if (!bin) return { ...s, hint: 'Install the Gemini CLI, then sign in.', fixCommand: 'npm install -g @google/gemini-cli' }
    const env = await loginEnv(), cwd = dirs.scratch()
    s.installed = true; s.version = (await exec(bin, ['--version'], { cwd, env, timeout: 20_000 })).stdout.toString().trim()
    try {
      // Opening a session fails unless the CLI is signed in.
      const models = await acpModels(bin, ['--acp'], env, cwd, 'detect-gemini'); s.signedIn = true
      s.models = models.map(m => ({ key: `gemini:${m.id}`, adapter: 'gemini', id: m.id, name: m.name, maker: 'gemini' as const, billing: 'unknown' as const, ...(makerOf(m.id) === 'gemini' ? {} : {}) }))
    } catch { s.hint = 'Run gemini once and sign in with Google.'; s.fixCommand = 'gemini' }
    return s
  },
  start: (o, on) => startAcp({ cli: 'Gemini', bin: () => which('gemini'), args: x => ['--acp', '--approval-mode', x.readOnly ? 'plan' : 'auto_edit'], mode: x => x.readOnly ? 'plan' : 'autoEdit' }, o, on)
}

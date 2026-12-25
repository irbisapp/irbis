import fs from 'node:fs'
import path from 'node:path'
import { spawn } from 'node:child_process'

let home = ''
export const setDataDir = (d: string) => { home = d; fs.mkdirSync(d, { recursive: true }) }
export const dataDir = () => home
export const dirs = {
  worktrees: () => path.join(home, 'worktrees'),
  cards: (id: string) => path.join(home, 'cards', id),
  shots: () => path.join(home, 'screenshots'),
  scratch: () => { const d = path.join(home, 'scratch'); fs.mkdirSync(d, { recursive: true }); return d }
}

// Variables that belong to whatever launched Cue, not to the user's shell.
const FOREIGN = /^(ELECTRON_|CHROME_|CLAUDE|CMUX|CODEX_|ANTHROPIC_|OPENAI_|GEMINI_|GOOGLE_API|VITEST|PLAYWRIGHT|PW_|NODE_OPTIONS$|npm_|INIT_CWD$|VSCODE_|TERM_PROGRAM|TERM_SESSION|ITERM|GHOSTTY|ZDOTDIR$|__CF|XPC_|SHLVL$|OLDPWD$|_$|CUE_)/
let shellEnv: NodeJS.ProcessEnv | null = null
let loading: Promise<NodeJS.ProcessEnv> | null = null

const cleaned = (e: NodeJS.ProcessEnv) => {
  const out = Object.fromEntries(Object.entries(e).filter(([k]) => !FOREIGN.test(k))) as NodeJS.ProcessEnv
  out.PATH = (out.PATH ?? '/usr/bin:/bin:/usr/sbin:/sbin').split(':').filter(p => p && !/cmux-cli-shims|rm-guard/.test(p)).join(':')
  return out
}
/** The environment for terminals: what Cue got from macOS, without Cue's or its launcher's own variables. */
export const baseEnv = () => cleaned(process.env)

/** The user's login shell environment, so the agent CLIs are found when Cue is opened from the Finder. */
export function loginEnv(): Promise<NodeJS.ProcessEnv> {
  if (shellEnv) return Promise.resolve(shellEnv)
  return loading ??= new Promise(resolve => {
    const shell = process.env.SHELL || '/bin/zsh', mark = `__CUE_ENV_${process.pid}__`
    const done = (e: NodeJS.ProcessEnv) => { shellEnv = e; resolve(e) }
    const p = spawn(shell, ['-ilc', `printf %s ${mark}; /usr/bin/env -0; printf %s ${mark}`], { env: { ...baseEnv(), TERM: 'dumb' }, stdio: ['ignore', 'pipe', 'ignore'], detached: true })
    let out = ''
    const t = setTimeout(() => { try { process.kill(-p.pid!, 'SIGKILL') } catch { /* gone */ } }, 8000)
    p.stdout.on('data', d => out += d)
    p.on('error', () => done(baseEnv()))
    p.on('close', () => {
      clearTimeout(t)
      const body = out.split(mark)[1]
      if (!body) return done(baseEnv())
      done(cleaned(Object.fromEntries(body.split('\0').filter(l => l.includes('=')).map(l => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]))))
    })
  })
}

export async function which(bin: string): Promise<string | null> {
  const override = process.env[`CUE_BIN_${bin.toUpperCase()}`] // lets tests point at a scratch install
  if (override) return override
  for (const d of ((await loginEnv()).PATH ?? '').split(':')) {
    const p = path.join(d, bin)
    try { fs.accessSync(p, fs.constants.X_OK); if (fs.statSync(p).isFile()) return p } catch { /* keep looking */ }
  }
  return null
}

import crypto from 'node:crypto'
import fsp from 'node:fs/promises'
import path from 'node:path'
import { gitRaw } from './git/git'
import { redact } from './secrets'
import type { Store } from './store'

const LOCKS = ['package-lock.json', 'npm-shrinkwrap.json', 'pnpm-lock.yaml', 'yarn.lock', 'bun.lock', 'bun.lockb', 'Cargo.lock', 'poetry.lock', 'uv.lock', 'Pipfile.lock', 'requirements.txt', 'Gemfile.lock', 'go.sum', 'composer.lock']

/** Records each command run in a Cue terminal, for the "What changed?" timeline in LATER.md. Never blocks the shell. */
export class History {
  private open = new Map<string, Promise<number | null>>()
  constructor(private store: Store) {}

  start(term: string, command: string, cwd: string) {
    // The usual shell habit: a leading space means "do not remember this".
    if (!command.trim() || /^\s/.test(command)) { this.open.delete(term); return }
    const at = Date.now()
    // Read git and lockfiles now, because the command itself may change them.
    this.open.set(term, state(cwd).then(s => this.store.commandStarted({ command: redact(command).slice(0, 10_000), cwd, at, ...s })).catch(() => null))
  }
  async end(term: string, exitCode: number) {
    const id = this.open.get(term), at = Date.now(); this.open.delete(term)
    const row = await id; if (row != null) try { this.store.commandEnded(row, exitCode, at) } catch { /* Cue is closing */ }
  }
}
async function state(cwd: string): Promise<{ commit: string | null; lock: string | null }> {
  const [head, top] = await Promise.all([gitRaw(cwd, ['rev-parse', '--verify', '-q', 'HEAD']), gitRaw(cwd, ['rev-parse', '--show-toplevel'])])
  const root = top.code === 0 ? top.stdout.toString().trim() : cwd, hash = crypto.createHash('sha256'); let any = false
  for (const dir of new Set([cwd, root])) for (const f of LOCKS) {
    const p = path.join(dir, f), st = await fsp.stat(p).catch(() => null)
    if (st?.isFile() && st.size < 30_000_000) { any = true; hash.update(`${path.relative(root, p)}\0`).update(await fsp.readFile(p)) }
  }
  return { commit: head.code === 0 ? head.stdout.toString().trim() : null, lock: any ? hash.digest('hex') : null }
}

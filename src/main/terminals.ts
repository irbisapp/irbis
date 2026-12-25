import fs from 'node:fs'
import path from 'node:path'
import * as pty from 'node-pty'
import { baseEnv } from './paths'

interface Term { p: pty.IPty; buf: string[]; size: number; timer?: NodeJS.Timeout; unacked: number; paused: boolean }
const HIGH = 400_000, LOW = 80_000

/** Real login shells. Output is batched, and a flood pauses the shell until the interface catches up. */
export class Terminals {
  private all = new Map<string, Term>()
  constructor(private shellDir: string, private data: (id: string, d: string) => void, private exit: (id: string, code: number) => void) {}

  create(id: string, cwd: string, cols: number, rows: number) {
    if (this.all.has(id)) return
    const env = baseEnv(), shell = env.SHELL || '/bin/zsh'
    Object.assign(env, { TERM: 'xterm-256color', COLORTERM: 'truecolor', TERM_PROGRAM: 'Cue', LANG: env.LANG || 'en_US.UTF-8' })
    if (path.basename(shell) === 'zsh' && fs.existsSync(path.join(this.shellDir, '.zshrc'))) {
      if (process.env.ZDOTDIR && !process.env.ZDOTDIR.includes('/ghostty/') && !process.env.ZDOTDIR.includes('cmux')) env.CUE_USER_ZDOTDIR = process.env.ZDOTDIR
      env.ZDOTDIR = this.shellDir
    }
    const p = pty.spawn(shell, ['-l'], { name: 'xterm-256color', cwd: fs.existsSync(cwd) ? cwd : env.HOME, cols, rows, env: env as Record<string, string> })
    const t: Term = { p, buf: [], size: 0, unacked: 0, paused: false }
    this.all.set(id, t)
    p.onData(d => { t.buf.push(d); t.size += d.length; if (t.size > 65_536) this.flush(id, t); else t.timer ??= setTimeout(() => this.flush(id, t), 5) })
    p.onExit(e => { this.flush(id, t); if (this.all.delete(id)) this.exit(id, e.exitCode) })
  }
  private flush(id: string, t: Term) {
    clearTimeout(t.timer); t.timer = undefined; if (!t.size) return
    const d = t.buf.join(''); t.buf = []; t.size = 0; t.unacked += d.length; this.data(id, d)
    if (t.unacked > HIGH && !t.paused) { t.paused = true; t.p.pause() }
  }
  ack(id: string, n: number) { const t = this.all.get(id); if (!t) return; t.unacked -= n; if (t.paused && t.unacked < LOW) { t.paused = false; t.p.resume() } }
  write(id: string, d: string) { this.all.get(id)?.p.write(d) }
  resize(id: string, cols: number, rows: number) { try { this.all.get(id)?.p.resize(cols, rows) } catch { /* shell is exiting */ } }
  kill(id: string) { const t = this.all.get(id); if (!t) return; this.all.delete(id); if (t.paused) t.p.resume(); t.p.kill('SIGHUP') }
  killAll() { for (const id of [...this.all.keys()]) this.kill(id) }
}

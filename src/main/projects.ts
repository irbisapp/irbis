import crypto from 'node:crypto'
import fs from 'node:fs'
import fsp from 'node:fs/promises'
import path from 'node:path'
import { detectCheck, detectDev } from './checks'
import { gitInfo, gitRaw } from './git/git'
import type { Store } from './store'
import type { FileEntry, Project } from '../shared/types'

/** The open project, kept fresh as files change. */
export class Projects {
  current: Project | null = null
  private watcher?: fs.FSWatcher
  private timer?: NodeJS.Timeout
  constructor(private store: Store, private changed: (p: Project | null) => void) {}

  async open(dir: string): Promise<Project> {
    const real = await fsp.realpath(dir); if (!(await fsp.stat(real)).isDirectory()) throw new Error('That is not a folder.')
    const row = this.store.openProject(crypto.randomBytes(5).toString('hex'), real, path.basename(real), false)
    this.store.set('lastProject', row.id)
    this.current = await this.describe(row.id); this.watch(real); this.changed(this.current); return this.current
  }
  private async describe(id: string): Promise<Project> {
    const r = this.store.project(id)!
    return { id, path: r.path, name: r.name, checkCommand: r.check_command, devCommand: r.dev_command, detectedCheck: detectCheck(r.path), detectedDev: detectDev(r.path), git: await gitInfo(r.path), demo: !!r.demo }
  }
  async refresh() { const c = this.current; if (!c) return; const n = await this.describe(c.id); if (this.current?.id === c.id) { this.current = n; this.changed(n) } }
  private watch(dir: string) {
    this.watcher?.close()
    this.watcher = fs.watch(dir, { recursive: true }, (_e, f) => {
      if (f && /(^|\/)node_modules\/|(^|\/)\.git\/(objects|logs|refs\/cue|worktrees|.*\.lock)/.test(f)) return
      this.timer ??= setTimeout(() => { this.timer = undefined; void this.refresh().catch(() => {}) }, 400)
    })
    this.watcher.on('error', () => { /* folder moved; the next open sets a new watcher */ })
  }
  /** Resolves a path from the interface and refuses anything outside the project. */
  async inside(rel: string): Promise<string> {
    if (!this.current) throw new Error('Open a project first.')
    const p = await fsp.realpath(path.resolve(this.current.path, rel)); if (p !== this.current.path && !p.startsWith(this.current.path + '/')) throw new Error('That is outside the project.')
    return p
  }
  async list(rel: string): Promise<FileEntry[]> {
    const dir = await this.inside(rel), es = await fsp.readdir(dir, { withFileTypes: true })
    const out = es.filter(e => e.name !== '.git' && e.name !== '.DS_Store').map(e => ({ name: e.name, path: path.join(rel, e.name), dir: e.isDirectory() }))
    return out.sort((a, b) => Number(b.dir) - Number(a.dir) || a.name.localeCompare(b.name, undefined, { numeric: true }))
  }
  async read(rel: string): Promise<{ text: string; note?: string }> {
    const p = await this.inside(rel), st = await fsp.stat(p)
    if (st.size > 2_000_000) return { text: '', note: 'This file is too large to show here.' }
    const b = await fsp.readFile(p); return b.subarray(0, 8000).includes(0) ? { text: '', note: 'This is a binary file.' } : { text: b.toString('utf8') }
  }
  /** Working change of one file against HEAD. */
  async diff(rel: string): Promise<string> {
    const c = this.current; if (!c?.git.root) return ''
    const abs = path.resolve(c.path, rel); if (!abs.startsWith(c.path + '/')) throw new Error('That is outside the project.')
    const r = path.relative(c.git.root, abs), tracked = (await gitRaw(c.git.root, ['ls-files', '--error-unmatch', '--', r])).code === 0
    const a = tracked && c.git.hasCommits ? ['diff', '--no-ext-diff', 'HEAD', '--', r] : ['diff', '--no-ext-diff', '--no-index', '--', '/dev/null', r]
    return (await gitRaw(c.git.root, a)).stdout.toString()
  }
  async init() { const c = this.current; if (!c) return; const r = await gitRaw(c.path, ['init']); if (r.code) throw new Error(r.stderr); await this.refresh() }
  close() { this.watcher?.close(); clearTimeout(this.timer) }
}

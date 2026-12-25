import fs from 'node:fs'
import fsp from 'node:fs/promises'
import os from 'node:os'
import path from 'node:path'
import crypto from 'node:crypto'
import { git, gitBuf, gitRaw, gitZ, GitError } from './git'
import { isSecretPath } from '../secrets'
import type { Card, FileChange, KeepResult } from '../../shared/types'

const LARGE = 50 * 1024 * 1024
/** Never copied, even when a project forgot to ignore them. */
const GENERATED = /(^|\/)(node_modules|\.venv|venv|__pycache__|\.pytest_cache|\.next|\.turbo)\//
const WHO = { GIT_AUTHOR_NAME: 'Cue', GIT_AUTHOR_EMAIL: 'cue@localhost', GIT_COMMITTER_NAME: 'Cue', GIT_COMMITTER_EMAIL: 'cue@localhost' }
export const ref = (id: string, what: 'base' | 'result') => `refs/cue/${id}/${what}`

export interface Snapshot { base: string; leftOut: Card['leftOut'] }

async function withIndex<T>(fn: (env: NodeJS.ProcessEnv) => Promise<T>): Promise<T> {
  const dir = await fsp.mkdtemp(path.join(os.tmpdir(), 'cue-index-'))
  try { return await fn({ GIT_INDEX_FILE: path.join(dir, 'index') }) } finally { await fsp.rm(dir, { recursive: true, force: true }) }
}

/** Writes the current files of `dir` as a tree on top of `from`, using only a temporary index. */
async function writeTree(dir: string, from: string | null, large: number): Promise<{ tree: string; leftOut: Card['leftOut'] }> {
  return withIndex(async env => {
    await git(dir, from ? ['read-tree', from] : ['read-tree', '--empty'], { env })
    await gitRaw(dir, ['update-index', '-q', '--refresh'], { env })
    const [tracked, changed, untracked] = await Promise.all([
      gitZ(dir, ['ls-files', '-z'], { env }),
      gitZ(dir, ['diff-files', '--name-only', '-z', '--ignore-submodules=dirty'], { env }),
      gitZ(dir, ['ls-files', '-z', '--others', '--exclude-standard'], { env })
    ])
    const leftOut: Card['leftOut'] = [], add: string[] = [], drop: string[] = []
    for (const p of tracked) if (isSecretPath(p)) { drop.push(p); leftOut.push({ path: p, why: 'secret' }) }
    for (const p of [...new Set([...changed, ...untracked])]) {
      if (GENERATED.test(p) || isSecretPath(p)) { if (isSecretPath(p) && !drop.includes(p)) leftOut.push({ path: p, why: 'secret' }); continue }
      if (p.endsWith('/')) { leftOut.push({ path: p, why: 'nested repo' }); continue }
      const st = await fsp.lstat(path.join(dir, p)).catch(() => null)
      if (st?.isFile() && st.size > large) { leftOut.push({ path: p, why: 'large' }); continue }
      add.push(p)
    }
    if (drop.length) await git(dir, ['update-index', '--force-remove', '-z', '--stdin'], { env, input: drop.join('\0') + '\0' })
    // A file that became a folder (or the reverse) needs its old entry removed first.
    if (add.length) await git(dir, ['update-index', '--add', '--remove', '--replace', '-z', '--stdin'], { env, input: add.join('\0') + '\0' })
    return { tree: await git(dir, ['write-tree'], { env }), leftOut }
  })
}

/** Spec 6: temporary index, tree, snapshot commit held by a ref under refs/cue/. */
export async function snapshot(root: string, id: string, large = LARGE): Promise<Snapshot> {
  const head = await gitRaw(root, ['rev-parse', '--verify', '-q', 'HEAD'])
  const parent = head.code === 0 ? head.stdout.toString().trim() : null
  const { tree, leftOut } = await writeTree(root, parent, large)
  const base = await git(root, ['commit-tree', tree, ...(parent ? ['-p', parent] : []), '-m', `Cue snapshot ${id}`], { env: WHO })
  await git(root, ['update-ref', ref(id, 'base'), base])
  return { base, leftOut }
}

export async function addWorktree(root: string, dir: string, commit: string): Promise<void> {
  await fsp.mkdir(path.dirname(dir), { recursive: true })
  await git(root, ['worktree', 'prune'])
  await git(root, ['worktree', 'add', '--detach', '--force', dir, commit])
}

/** Commits what the agent left behind and returns the change against the snapshot. */
export async function capture(root: string, dir: string, id: string, base: string): Promise<{ result: string; files: FileChange[]; hiddenSecrets: string[] }> {
  const { tree, leftOut } = await writeTree(dir, base, Infinity)
  const result = await git(root, ['commit-tree', tree, '-p', base, '-m', `Cue result ${id}`], { env: WHO })
  await git(root, ['update-ref', ref(id, 'result'), result])
  return { result, files: await changedFiles(root, base, result), hiddenSecrets: leftOut.filter(l => l.why === 'secret').map(l => l.path) }
}

/** Quick look at which files differ while the agent is still running. */
export async function liveFiles(dir: string, base: string): Promise<string[]> {
  const [a, b] = await Promise.all([gitZ(dir, ['diff', '--name-only', '-z', '--ignore-submodules', base]), gitZ(dir, ['ls-files', '-z', '--others', '--exclude-standard'])])
  return [...new Set([...a, ...b])].filter(p => !GENERATED.test(p) && !isSecretPath(p))
}

export async function changedFiles(root: string, a: string, b: string): Promise<FileChange[]> {
  const [names, nums] = await Promise.all([
    gitZ(root, ['diff', '-M', '--name-status', '-z', a, b]), gitBuf(root, ['diff', '-M', '--numstat', '-z', a, b]).then(x => x.toString().split('\0'))
  ])
  const stat = new Map<string, [number, number, boolean]>()
  for (let i = 0; i < nums.length; i++) {
    const m = nums[i]!.match(/^(-|\d+)\t(-|\d+)\t(.*)$/s); if (!m) continue
    const p = m[3] || nums[(i += 2)]!
    stat.set(p, [Number(m[1]) || 0, Number(m[2]) || 0, m[1] === '-'])
  }
  const out: FileChange[] = []
  for (let i = 0; i < names.length;) {
    const code = names[i++]!, first = names[i++]!
    const ren = /^[RC]/.test(code), p = ren ? names[i++]! : first
    const [additions, deletions, binary] = stat.get(p) ?? [0, 0, false]
    out.push({ path: p, ...(ren ? { oldPath: first } : {}), status: ren ? 'renamed' : code[0] === 'A' ? 'added' : code[0] === 'D' ? 'deleted' : 'modified', additions, deletions, binary })
  }
  return out
}

/** Patch for display (renames shown) or for applying (byte exact, every change spelled out). */
export const displayDiff = (root: string, a: string, b: string) => gitBuf(root, ['diff', '-M', '--no-color', '--no-ext-diff', a, b]).then(b => b.toString())
export const applyPatch = (root: string, a: string, b: string) => gitBuf(root, ['diff', '--no-renames', '--binary', '--full-index', '--no-color', '--no-ext-diff', '--no-textconv', a, b])

// ---- Keep and Undo ------------------------------------------------------------------------------

type Saved = { path: string; before: Entry; after: Entry }
type Entry = null | { hash: string; mode: number; link?: string; blob?: string }
export interface KeepRecord { root: string; files: Saved[] }

async function readEntry(file: string, blobDir?: string): Promise<Entry> {
  const st = await fsp.lstat(file).catch(() => null)
  if (!st) return null
  if (st.isSymbolicLink()) { const link = await fsp.readlink(file); return { hash: 'link:' + link, mode: 0, link } }
  if (!st.isFile()) return { hash: 'dir', mode: 0 }
  const data = await fsp.readFile(file), hash = crypto.createHash('sha256').update(data).digest('hex')
  if (blobDir) { await fsp.mkdir(blobDir, { recursive: true }); await fsp.writeFile(path.join(blobDir, hash), data) }
  return { hash, mode: st.mode & 0o777, ...(blobDir ? { blob: hash } : {}) }
}
async function writeEntry(root: string, rel: string, e: Entry, blobDir: string) {
  const file = path.join(root, rel)
  if (e?.hash === 'dir') return
  await fsp.rm(file, { force: true })
  if (!e) { // Remove folders this change created, but only when they are now empty.
    for (let d = path.dirname(file); d !== root && d.startsWith(root); d = path.dirname(d)) { try { await fsp.rmdir(d) } catch { break } }
    return
  }
  await fsp.mkdir(path.dirname(file), { recursive: true })
  if (e.link !== undefined) return fsp.symlink(e.link, file)
  await fsp.writeFile(file, await fsp.readFile(path.join(blobDir, e.blob!)), { mode: e.mode })
  await fsp.chmod(file, e.mode)
}
const same = (a: Entry, b: Entry) => (a === null || b === null ? a === b : a.hash === b.hash && a.mode === b.mode)

/** Paths named by a `git diff --no-renames` patch. */
export function patchPaths(patch: Buffer): string[] {
  const out = new Set<string>(), unq = (s: string) => s.startsWith('"') ? JSON.parse(s.replace(/\\([0-7]{3})/g, (_, o) => '\\u00' + parseInt(o, 8).toString(16).padStart(2, '0'))) as string : s
  for (const l of patch.toString('utf8').split('\n')) {
    const m = l.match(/^diff --git (?:"a\/(.*)" "b\/.*"|a\/(.*) b\/\2)$/)
    if (m) out.add(m[2] ?? unq(`"${m[1]}"`))
  }
  return [...out]
}

export function conflictFiles(stderr: string): string[] {
  const out = new Set<string>()
  for (const l of stderr.split('\n')) {
    const m = l.match(/^error: patch failed: (.+):\d+$/) ?? l.match(/^error: (.+): (?:patch does not apply|already exists in working directory|No such file or directory|does not (?:exist|match).*|wrong type|is a directory.*)$/)
    if (m) out.add(m[1]!)
  }
  return [...out]
}

/** Applies a patch to the working folder. Changes nothing unless every file applies. Never stages. */
export async function keep(root: string, patch: Buffer, backupDir: string): Promise<KeepResult & { record?: KeepRecord }> {
  if (!patch.length) return { ok: true, record: { root, files: [] } }
  const check = await gitRaw(root, ['apply', '--check', '--binary', '--whitespace=nowarn', '-'], { input: patch })
  if (check.code !== 0) {
    const conflicts = conflictFiles(check.stderr)
    return { ok: false, conflicts, message: conflicts.length ? 'These files changed since the agent started, so its changes no longer fit.' : check.stderr.trim() }
  }
  const paths = patchPaths(patch), blobs = path.join(backupDir, 'blobs')
  const files: Saved[] = []
  for (const p of paths) files.push({ path: p, before: await readEntry(path.join(root, p), blobs), after: null })
  const applied = await gitRaw(root, ['apply', '--binary', '--whitespace=nowarn', '-'], { input: patch })
  if (applied.code !== 0) {
    for (const f of files) await writeEntry(root, f.path, f.before, blobs)
    return { ok: false, conflicts: conflictFiles(applied.stderr), message: applied.stderr.trim() }
  }
  for (const f of files) f.after = await readEntry(path.join(root, f.path))
  const record = { root, files }
  await fsp.writeFile(path.join(backupDir, 'keep.json'), JSON.stringify(record))
  return { ok: true, record }
}

/** Reverses exactly what Keep did, unless one of those files has changed since. */
export async function undoKeep(backupDir: string): Promise<{ ok: true } | { ok: false; changed: string[]; message: string }> {
  const raw = await fsp.readFile(path.join(backupDir, 'keep.json'), 'utf8').catch(() => null)
  if (!raw) return { ok: false, changed: [], message: 'The saved copy of the earlier files is gone, so this can no longer be undone.' }
  const rec = JSON.parse(raw) as KeepRecord, changed: string[] = []
  for (const f of rec.files) if (!same(await readEntry(path.join(rec.root, f.path)), f.after)) changed.push(f.path)
  if (changed.length) return { ok: false, changed, message: `Can't undo: ${changed.join(', ')} changed after you kept this.` }
  const blobs = path.join(backupDir, 'blobs')
  // Removals first, so a path that turned from a file into a folder can turn back.
  for (const f of rec.files) if (!f.before) await writeEntry(rec.root, f.path, null, blobs)
  for (const f of rec.files) if (f.before) await writeEntry(rec.root, f.path, f.before, blobs)
  await fsp.rm(path.join(backupDir, 'keep.json'))
  return { ok: true }
}

// ---- Toss ---------------------------------------------------------------------------------------

export async function removeWorktree(root: string, dir: string, worktreesHome: string) {
  // Refuse anything that is not one of Cue's own worktrees.
  const rel = path.relative(worktreesHome, dir)
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) throw new Error(`Refusing to remove ${dir}`)
  if (fs.existsSync(root)) {
    const r = await gitRaw(root, ['worktree', 'remove', '--force', '--force', dir])
    if (r.code !== 0) { await fsp.rm(dir, { recursive: true, force: true, maxRetries: 3 }); await gitRaw(root, ['worktree', 'prune']) }
  }
  await fsp.rm(dir, { recursive: true, force: true, maxRetries: 3 })
}
export async function dropRefs(root: string, id: string) {
  if (!fs.existsSync(root)) return
  for (const w of ['base', 'result'] as const) await gitRaw(root, ['update-ref', '-d', ref(id, w)])
}
export { GitError }

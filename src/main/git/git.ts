import fs from 'node:fs'
import path from 'node:path'
import { exec, type ExecResult } from '../exec'
import type { GitInfo } from '../../shared/types'

// Hooks and config from the user's setup must not run or prompt during Cue's own plumbing.
const SAFE = ['-c', 'core.hooksPath=/dev/null', '-c', 'core.quotePath=false', '-c', 'commit.gpgSign=false', '-c', 'gc.auto=0', '-c', 'core.fsmonitor=false']
const strip = (env: NodeJS.ProcessEnv) => {
  const e: NodeJS.ProcessEnv = { ...env, GIT_TERMINAL_PROMPT: '0', GIT_OPTIONAL_LOCKS: '0', LC_ALL: 'C' }
  for (const k of ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_PREFIX', 'GIT_EXTERNAL_DIFF', 'GIT_CONFIG_COUNT']) delete e[k]
  return e
}

export class GitError extends Error {
  constructor(public args: string[], public result: ExecResult) { super(result.stderr.trim() || `git ${args[0]} failed (${result.code})`) }
}
export interface GitOpts { env?: NodeJS.ProcessEnv; input?: string | Buffer; ok?: number[] }

export async function gitRaw(cwd: string, args: string[], o: GitOpts = {}): Promise<ExecResult> {
  return exec('/usr/bin/git', [...SAFE, ...args], { cwd, env: { ...strip(process.env), ...o.env }, input: o.input })
}
export async function gitBuf(cwd: string, args: string[], o: GitOpts = {}): Promise<Buffer> {
  const r = await gitRaw(cwd, args, o)
  if (!(o.ok ?? [0]).includes(r.code)) throw new GitError(args, r)
  return r.stdout
}
export const git = async (cwd: string, args: string[], o?: GitOpts) => (await gitBuf(cwd, args, o)).toString().replace(/\n$/, '')
export const gitZ = async (cwd: string, args: string[], o?: GitOpts) => (await gitBuf(cwd, args, o)).toString().split('\0').filter(Boolean)

export async function repoRoot(dir: string): Promise<string | null> {
  const r = await gitRaw(dir, ['rev-parse', '--show-toplevel'])
  return r.code === 0 ? r.stdout.toString().trim() : null
}

export async function gitInfo(dir: string): Promise<GitInfo> {
  const root = await repoRoot(dir)
  if (!root) return { isRepo: false, detached: false, hasCommits: false, submodules: false, status: [] }
  const [head, ref, gd, st] = await Promise.all([
    gitRaw(root, ['rev-parse', '--verify', '-q', 'HEAD']),
    gitRaw(root, ['symbolic-ref', '-q', '--short', 'HEAD']),
    git(root, ['rev-parse', '--absolute-git-dir']),
    gitZ(root, ['status', '--porcelain=v1', '-z', '--untracked-files=normal'])
  ])
  const hasCommits = head.code === 0
  const detached = ref.code !== 0
  const has = (f: string) => fs.existsSync(path.join(gd, f))
  const operation = has('MERGE_HEAD') ? 'merge' : has('rebase-merge') || has('rebase-apply') ? 'rebase'
    : has('CHERRY_PICK_HEAD') ? 'cherry-pick' : has('REVERT_HEAD') ? 'revert' : undefined
  const status: GitInfo['status'] = []
  for (let i = 0; i < st.length; i++) {
    const e = st[i]!
    status.push({ code: e.slice(0, 2), path: e.slice(3) })
    if (/^[RC]/.test(e)) i++ // the next entry is the old name
  }
  return {
    isRepo: true, root, hasCommits, detached, operation, status,
    branch: detached ? (hasCommits ? head.stdout.toString().slice(0, 7) : undefined) : ref.stdout.toString().trim(),
    submodules: fs.existsSync(path.join(root, '.gitmodules'))
  }
}

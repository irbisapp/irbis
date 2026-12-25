import { execFileSync } from 'node:child_process'
import crypto from 'node:crypto'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'

const env = { ...process.env, GIT_AUTHOR_NAME: 't', GIT_AUTHOR_EMAIL: 't@t', GIT_COMMITTER_NAME: 't', GIT_COMMITTER_EMAIL: 't@t', GIT_CONFIG_GLOBAL: '/dev/null' }
export const g = (cwd: string, ...a: string[]) => execFileSync('/usr/bin/git', a, { cwd, env, stdio: ['ignore', 'pipe', 'pipe'] }).toString()
export const tmp = (n = 'cue-t-') => fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), n)))
export const write = (dir: string, p: string, d: string | Buffer) => { fs.mkdirSync(path.dirname(path.join(dir, p)), { recursive: true }); fs.writeFileSync(path.join(dir, p), d) }

export function repo(files: Record<string, string | Buffer> = { 'a.txt': 'one\ntwo\nthree\n', 'b.txt': 'b\n' }, commit = true) {
  const dir = tmp(); g(dir, 'init', '-q', '-b', 'main')
  for (const [p, d] of Object.entries(files)) write(dir, p, d)
  if (commit) { g(dir, 'add', '-A'); g(dir, 'commit', '-q', '-m', 'first') }
  return dir
}
/** Every working file by hash and mode, leaving out .git. */
export function files(dir: string): Record<string, string> {
  const out: Record<string, string> = {}
  const walk = (d: string) => {
    for (const e of fs.readdirSync(d, { withFileTypes: true })) {
      if (e.name === '.git') continue
      const p = path.join(d, e.name)
      if (e.isDirectory()) { out[path.relative(dir, p) + '/'] = 'dir'; walk(p) }
      else if (e.isSymbolicLink()) out[path.relative(dir, p)] = 'link ' + fs.readlinkSync(p)
      else out[path.relative(dir, p)] = crypto.createHash('sha1').update(fs.readFileSync(p)).digest('hex') + (fs.statSync(p).mode & 0o777).toString(8)
    }
  }
  walk(dir); return out
}
/** Everything the spec says must not move when an agent starts. */
export const fingerprint = (dir: string) => ({
  files: files(dir), head: fs.readFileSync(path.join(dir, '.git/HEAD'), 'utf8'),
  index: fs.existsSync(path.join(dir, '.git/index')) ? crypto.createHash('sha1').update(fs.readFileSync(path.join(dir, '.git/index'))).digest('hex') : 'none',
  refs: g(dir, 'for-each-ref').split('\n').filter(l => !l.includes('refs/cue/')), stash: g(dir, 'stash', 'list')
})

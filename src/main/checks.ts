import fs from 'node:fs'
import fsp from 'node:fs/promises'
import path from 'node:path'
import { execFile } from 'node:child_process'
import { Tracked } from './proc'
import { gitZ } from './git/git'

const read = (d: string, f: string) => { try { return fs.readFileSync(path.join(d, f), 'utf8') } catch { return null } }
export const pkg = (d: string): any => { try { return JSON.parse(read(d, 'package.json') ?? 'null') } catch { return null } }
const has = (d: string, f: string) => fs.existsSync(path.join(d, f))
const manager = (d: string) => has(d, 'pnpm-lock.yaml') ? 'pnpm' : has(d, 'yarn.lock') ? 'yarn' : has(d, 'bun.lockb') || has(d, 'bun.lock') ? 'bun' : 'npm'

export function detectCheck(d: string): string | null {
  const s = pkg(d)?.scripts ?? {}, pm = manager(d)
  if (s.test && !/no test specified/.test(s.test)) return pm === 'bun' ? 'bun run test' : `${pm} test`
  if (has(d, 'pytest.ini') || has(d, 'conftest.py') || /\[tool\.pytest/.test(read(d, 'pyproject.toml') ?? '') || /\[(tool:)?pytest\]/.test((read(d, 'setup.cfg') ?? '') + (read(d, 'tox.ini') ?? ''))) return 'pytest'
  if (has(d, 'Cargo.toml')) return 'cargo test'
  if (/^test\s*:/m.test(read(d, 'Makefile') ?? '')) return 'make test'
  for (const k of ['check', 'typecheck', 'lint', 'build']) if (s[k]) return `${pm} run ${k}`
  if (/^check\s*:/m.test(read(d, 'Makefile') ?? '')) return 'make check'
  return null
}
export function detectDev(d: string): string | null {
  const s = pkg(d)?.scripts ?? {}
  for (const k of ['dev', 'start', 'serve', 'preview']) if (s[k]) return `${manager(d)} run ${k}`
  return has(d, 'manage.py') ? 'python3 manage.py runserver $PORT' : null
}
/** Many dev servers ignore PORT, so the flag is added for the ones Cue knows. */
export function devOnPort(d: string, cmd: string, port: number): string {
  const m = cmd.match(/^(npm|pnpm|yarn|bun) run (\S+)$/), script: string = m ? pkg(d)?.scripts?.[m[2]!] ?? '' : cmd
  const dash = m?.[1] === 'npm' ? ' --' : ''
  if (/\bvite\b(?! build)|\bastro\b/.test(script)) return `${cmd}${dash} --port ${port}${/\bvite\b/.test(script) ? ' --strictPort' : ''}`
  if (/\bnext (dev|start)|\bnext$/.test(script)) return `${cmd}${dash} -p ${port}`
  return cmd
}

/** Follows relative imports to find the JS tests that reach a changed file. */
export async function relatedTests(d: string, changed: string[]): Promise<string[]> {
  const files = (await gitZ(d, ['ls-files', '-z', '--cached', '--others', '--exclude-standard'])).filter(f => /\.[cm]?[jt]sx?$/.test(f) && has(d, f))
  if (files.length > 5000) return []
  const set = new Set(files), users = new Map<string, string[]>()
  for (const f of files) for (const m of (read(d, f) ?? '').matchAll(/(?:from\s*|import\s*\(?\s*|require\(\s*)['"](\.{1,2}\/[^'"]+)['"]/g)) {
    const p = path.posix.join(path.posix.dirname(f), m[1]!), stem = p.replace(/\.[cm]?jsx?$/, '')
    const hit = [p, ...['.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.mts'].flatMap(x => [stem + x, p + x, `${p}/index${x}`])].find(x => set.has(x))
    if (hit) users.set(hit, [...(users.get(hit) ?? []), f])
  }
  const seen = new Set(changed), todo = [...changed]
  while (todo.length) for (const u of users.get(todo.pop()!) ?? []) if (!seen.has(u)) { seen.add(u); todo.push(u) }
  return [...seen].filter(f => set.has(f) && isTestFile(f))
}
export const isTestFile = (f: string) => /(^|\/)(test_[^/]+|[^/]+_test)\.py$|\.(test|spec)\.[cm]?[jt]sx?$|(^|\/)(__tests__|tests?)\/[^/]+\.[cm]?[jt]sx?$/.test(f)
const q = (f: string) => /^[\w./@-]+$/.test(f) ? f : `'${f.replace(/'/g, "'\\''")}'`

/** Narrows a plain JS test script to the tests that touch the change. Anything unusual runs in full. */
export async function narrow(d: string, cmd: string, changed: string[]): Promise<string | null> {
  if (!/^(npm|pnpm|yarn) (run )?test$|^bun run test$/.test(cmd) || changed.some(f => !/\.[cm]?[jt]sx?$/.test(f))) return null
  const s = String(pkg(d)?.scripts?.test ?? '').trim()
  const run = /^node --test( [\w./*"'-]+)?$/.test(s) ? 'node --test' : /^vitest( run)?$/.test(s) ? 'npx --no-install vitest run' : /^jest$/.test(s) ? 'npx --no-install jest' : null
  if (!run) return null
  const t = await relatedTests(d, changed)
  return t.length ? `${run} ${t.map(q).join(' ')}` : null
}

export interface RunResult { code: number; output: string; timedOut?: boolean }
export function runShell(cmd: string, cwd: string, env: NodeJS.ProcessEnv, owner: string, o: { timeout?: number; shell?: string; onStart?: (t: Tracked) => void } = {}): Promise<RunResult> {
  return new Promise(resolve => {
    const t = new Tracked(o.shell ?? '/bin/sh', ['-c', cmd], { cwd, env: { ...env, CI: '1', FORCE_COLOR: '0', NO_COLOR: '1' }, stdio: ['ignore', 'pipe', 'pipe'] }, owner)
    o.onStart?.(t)
    let out = '', late = false, over = false
    const add = (d: unknown) => { out += d; if (out.length > 400_000) out = out.slice(-300_000) }
    t.child.stdout?.on('data', add); t.child.stderr?.on('data', add)
    const timer = setTimeout(() => { late = true; void t.stop() }, o.timeout ?? 10 * 60_000)
    const end = (code: number) => { if (over) return; over = true; clearTimeout(timer); void t.reap(); resolve({ code: late ? 124 : code, timedOut: late, output: out + (late ? '\nCue stopped this check because it ran too long.' : '') }) }
    t.child.on('error', e => { out += e.message; end(127) })
    t.child.on('exit', c => setTimeout(() => end(c ?? 1), 30))
  })
}

/** The project's virtual environment, when it has one, so Python checks use the right packages. */
export function projectEnv(env: NodeJS.ProcessEnv, project: string): NodeJS.ProcessEnv {
  for (const v of ['.venv', 'venv']) if (has(project, `${v}/bin/python`)) return { ...env, VIRTUAL_ENV: path.join(project, v), PATH: `${path.join(project, v, 'bin')}:${env.PATH ?? ''}` }
  return env
}
export function needsModules(d: string): boolean { const p = pkg(d); return !!p && Object.keys({ ...p.dependencies, ...p.devDependencies }).length > 0 }
/** Clones node_modules with APFS copy-on-write. No network and almost no disk. */
export async function copyModules(from: string, to: string): Promise<boolean> {
  const found: string[] = []
  const walk = async (rel: string, depth: number) => {
    for (const e of await fsp.readdir(path.join(from, rel), { withFileTypes: true }).catch(() => [])) {
      if (!e.isDirectory() || e.name.startsWith('.')) continue
      const r = path.join(rel, e.name)
      if (e.name === 'node_modules') found.push(r); else if (depth < 2) await walk(r, depth + 1)
    }
  }
  await walk('', 0)
  for (const r of found) if (has(to, path.dirname(r)) && !has(to, r)) await new Promise<void>((ok, no) => execFile('/bin/cp', ['-cR', path.join(from, r), path.join(to, r)], e => e ? no(e) : ok()))
  return found.length > 0
}

/** Points out deleted, skipped or weakened tests in a diff. */
export function weakened(diff: string): string[] {
  const out: string[] = []
  for (const part of diff.split(/^diff --git /m).slice(1)) {
    const name = part.match(/^--- a\/(.+)$/m)?.[1] ?? part.match(/^\+\+\+ b\/(.+)$/m)?.[1] ?? part.match(/ b\/(.+)$/m)?.[1] ?? ''
    if (!isTestFile(name)) continue
    if (/^deleted file mode/m.test(part)) { out.push(`Deleted test file ${name}`); continue }
    const lines = part.split('\n'), add = lines.filter(l => /^\+(?!\+\+)/.test(l)), del = lines.filter(l => /^-(?!--)/.test(l))
    const n = (l: string[], r: RegExp) => l.filter(x => r.test(x)).length
    const cases = /^.\s*(?:(?:it|test)(?:\.\w+)*\s*\(|(?:async )?def test_)/, skip = /\b(?:it|test|describe|suite)\.(?:skip|todo)\b|\bx(?:it|describe|test)\s*\(|pytest\.(?:mark\.)?(?:skip|xfail)|@unittest\.skip|\bskip:\s*true/
    const only = /\b(?:it|test|describe)\.only\b/, asserts = /\bexpect\s*\(|\bassert/
    if (n(del, cases) > n(add, cases)) out.push(`Removed ${n(del, cases) - n(add, cases)} test${n(del, cases) - n(add, cases) > 1 ? 's' : ''} in ${name}`)
    if (n(add, skip) > n(del, skip)) out.push(`Skipped tests in ${name}`)
    if (n(add, only) > n(del, only)) out.push(`Limited the run with .only in ${name}`)
    if (n(del, asserts) > n(add, asserts)) out.push(`Fewer assertions in ${name}`)
  }
  return out
}

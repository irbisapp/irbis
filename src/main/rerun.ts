import fs from 'node:fs'
import path from 'node:path'
import { judge, simpleCommands, strip } from './agents/policy'

const has = (f: string) => { try { return fs.statSync(f).isFile() } catch { return false } }
const read = (f: string) => { try { return fs.statSync(f).size < 1_000_000 ? fs.readFileSync(f, 'utf8') : '' } catch { return '' } }
/** Words in a command or script name that suggest it changes something real. */
const WORDS = /(^|[^a-z])(deploy\w*|release\w*|publish\w*|migrat\w*|seed\w*|drop|delet\w*|destroy\w*|reset\w*|truncat\w*|prun\w*|clean\w*|purge\w*|wipe\w*|push\w*|sync\w*|upload\w*|send\w*|import\w*|provision\w*|rollback|restore|prod|production|live|staging|remote)(?![a-z])/i
/** Code that deletes, writes to a database, starts programs or talks to a service. */
const CODE = /\b(?:DROP\s+(?:TABLE|DATABASE)|DELETE\s+FROM|TRUNCATE\s|INSERT\s+INTO|UPDATE\s+\w+\s+SET)\b|\b(?:unlink|unlinkSync|rmSync|rmdir|rmdirSync|rmtree|removedirs)\s*\(|\bfs(?:p|\.promises)?\.rm\s*\(|\bos\.(?:remove|unlink|system)\b|\bshutil\b|\bfetch\s*\(|\b(?:axios|requests|httpx|urllib|aiohttp|boto3|paramiko|smtplib|psycopg2?|pymongo|sqlalchemy|sqlite3|redis|subprocess|child_process|nodemailer|stripe|mongoose|prisma|knex|sequelize|ioredis|mysql2?|pg)\b|aws-sdk|node:sqlite|\bhttps?\.(?:request|get)\s*\(/

/** The file a script runs, plus what it imports from the same project. */
function reaches(entry: string, root: string): string | null {
  const seen = new Set<string>(), todo = [entry]
  while (todo.length) {
    const f = todo.pop()!; if (seen.has(f)) continue; seen.add(f); if (seen.size > 200) return 'It loads too many files for Cue to look through'
    const s = read(f), hit = s.match(CODE); if (hit) return `${path.relative(root, f)} uses ${hit[0].trim().replace(/\s*\($/, '')}`
    if (!s) return `Cue could not read ${path.relative(root, f)}`
    for (const m of s.matchAll(/(?:from\s*|import\s*\(?\s*|require\(\s*)['"](\.{1,2}\/[^'"]+)['"]/g)) {
      const p = path.resolve(path.dirname(f), m[1]!), stem = p.replace(/\.[cm]?jsx?$/, ''), next = [p, ...['.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.mts'].flatMap(x => [stem + x, path.join(p, `index${x}`)])].find(has); if (next && /\.[cm]?[jt]sx?$/.test(next)) todo.push(next)
    }
    if (f.endsWith('.py')) for (const m of s.matchAll(/^\s*(?:from\s+\.*([\w.]*)\s+import|import\s+([\w.]+))/gm)) for (const at of [path.dirname(f), root]) { const n = (m[1] ?? m[2] ?? '').replaceAll('.', '/'), next = [`${n}.py`, `${n}/__init__.py`].map(x => path.join(at, x)).find(has); if (n && next && read(next)) todo.push(next) }
  }
  return null
}
const TOOLS = /^(tsc|vue-tsc|eslint|biome|ruff|mypy|pyright|flake8|pylint|jest|vitest|mocha|ava|tap|pytest|cat|ls|echo|true|false|test|\[|grep|rg|head|tail|wc|sort|uniq|diff|pwd|cd|export|set|sleep|exit)$/
const FIXES = /^(--fix|--write|-w|-u|--updateSnapshot|--update|-i)$/

/**
 * Says why rerunning a command needs a yes first, or null when it plainly only reads, builds or tests.
 * Anything Cue does not know is asked about.
 */
export function rerunRisk(command: string, cwd: string, root: string, depth = 0): string | null {
  // With --no-install, npx only runs what the project already has.
  const v = judge(command.replace(/\bnpx --no-install /g, ''), root); if (v.action === 'block') return v.reason ?? 'Cue blocks this command'; if (v.risk) return v.risk
  const word = command.match(WORDS); if (word) return `The command mentions "${word[2]}"`
  const cmds = simpleCommands(command).map(strip).filter(w => w.length); if (!cmds.length) return 'Cue could not read this command'
  for (const w of cmds) {
    let prog = w[0]!.split('/').pop()!, a = w.slice(1); if (prog === 'npx' && a[0] === '--no-install') { prog = a[1] ?? ''; a = a.slice(2) }
    if (prog === 'cd') { const to = path.resolve(cwd, a[0] ?? '/'); if (a.length !== 1 || /^[~$-]/.test(a[0]!) || (to !== root && !to.startsWith(root + '/'))) return 'It leaves the project folder'; continue }
    if (/^(npm|pnpm|yarn|bun)$/.test(prog)) {
      const run = a[0] === 'run' || a[0] === 'run-script', name = run ? a[1] : a[0] === 't' ? 'test' : a[0]; if (prog === 'bun' && !run) return 'Cue does not know what this runs'
      let s: Record<string, string> = {}; try { s = JSON.parse(read(path.join(cwd, 'package.json'))).scripts ?? {} } catch { /* reported below */ }
      if (!name || !s[name] || depth > 4) return 'Cue does not know what this runs'
      for (const k of [`pre${name}`, name, `post${name}`]) if (s[k]) { const r = rerunRisk(s[k]!, cwd, root, depth + 1); if (r) return `The "${k}" script: ${r}` }
      continue
    }
    if (/^(node|python3?(\.\d+)?|tsx|ts-node|bun|deno)$/.test(prog)) {
      if (prog === 'node' && a.includes('--test')) continue
      if (/^python/.test(prog) && a[0] === '-m') { if (/^(pytest|unittest|mypy|ruff|py_compile|compileall)$/.test(a[1] ?? '')) continue; return 'Cue does not know what this runs' }
      const f = a.find(x => !x.startsWith('-')); if (a.some(x => /^(-e|-c|-p|--eval|--print|-r|--require|--import)$/.test(x)) || !f) return 'It runs code Cue has not looked at'
      const full = path.resolve(cwd, f); if (!has(full)) return `Cue could not find ${f}`
      const r = reaches(full, root); if (r) return r; continue
    }
    if (prog === 'cargo' || prog === 'go' || prog === 'swift') { if (/^(test|build|check|clippy|vet)$/.test(a[0] ?? '')) continue; return 'Cue does not know what this runs' }
    if (prog === 'make') { if (a.length === 1 && /^(test|check|lint)$/.test(a[0]!)) continue; return 'Cue does not know what this make target does' }
    if (TOOLS.test(prog)) { if (a.some(x => FIXES.test(x))) return 'It rewrites files'; continue }
    if (prog === 'next' || prog === 'vite') { if (a[0] === 'build') continue }
    return `Cue does not know what "${prog}" does`
  }
  return null
}
/** Points a command at the agent's copy when it names the real folder. */
export function retarget(command: string, root: string, worktree: string, home: string): string {
  let c = command.split(root).join(worktree)
  if (root.startsWith(home + '/')) c = c.split(`~/${root.slice(home.length + 1)}`).join(worktree).split(`$HOME/${root.slice(home.length + 1)}`).join(worktree)
  return c
}

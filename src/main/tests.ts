import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { gitZ } from './git/git'
import { isTestFile, pkg, projectEnv, runShell } from './checks'
import type { TestCase, TestResult } from '../shared/types'

/** Reads test names straight from the files, so the list appears without running anything. */
export async function findTests(root: string): Promise<TestCase[]> {
  const files = (await gitZ(root, ['ls-files', '-z', '--cached', '--others', '--exclude-standard']).catch(() => [])).filter(isTestFile), out: TestCase[] = []
  for (const file of [...new Set(files)].slice(0, 3000)) {
    let src = ''; try { src = fs.readFileSync(path.join(root, file), 'utf8') } catch { continue }
    src.split('\n').forEach((l, i) => {
      const m = file.endsWith('.py') ? l.match(/^\s*(?:async )?def (test_\w+)/) : l.match(/^\s*(?:it|test)(?:\.\w+)*\s*\(\s*(['"`])((?:\\.|(?!\1).)+)\1/)
      const name = m && (file.endsWith('.py') ? m[1]! : m[2]!.replace(/\\(.)/g, '$1'))
      if (name) out.push({ id: `${file}:${name}`, name, file, line: i + 1 })
    })
  }
  return out
}
const unxml = (s: string) => s.replace(/&#(x?)([0-9a-f]+);/gi, (_, x, n) => String.fromCodePoint(parseInt(n, x ? 16 : 10))).replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, "'").replace(/&amp;/g, '&')
export function parseJUnit(xml: string, root: string): { file: string; name: string; result: TestResult }[] {
  const out = [], at = Date.now()
  for (const m of xml.matchAll(/<testcase\b([^>]*?)(?:\/>|>([\s\S]*?)<\/testcase>)/g)) {
    const attr = (k: string) => unxml(m[1]!.match(new RegExp(`\\b${k}="([^"]*)"`))?.[1] ?? ''), body = m[2] ?? ''
    let file = attr('file'); if (path.isAbsolute(file)) file = path.relative(root, file)
    if (!file && attr('classname')) { const p = attr('classname').split('.'); while (p.length && !fs.existsSync(path.join(root, p.join('/') + '.py'))) p.pop(); file = p.length ? p.join('/') + '.py' : '' }
    const f = body.match(/<(?:failure|error)\b([^>]*)>?([\s\S]*?)<\/(?:failure|error)>/)
    out.push({ file, name: attr('name').replace(/\[.*\]$/, ''), result: { status: f ? 'failed' as const : /<skipped/.test(body) ? 'skipped' as const : 'passed' as const, at, ...(f ? { output: unxml(f[2]!.replace(/<!\[CDATA\[|\]\]>/g, '')).trim() || unxml(f[1]!) } : {}) } })
  }
  return out
}
/** Runs the project's tests with a machine-readable report and matches results to names. */
export async function runTests(root: string, env: NodeJS.ProcessEnv, tests: TestCase[]): Promise<{ tests: TestCase[]; ran: boolean; note?: string }> {
  const s = String(pkg(root)?.scripts?.test ?? ''), rep = path.join(os.tmpdir(), `cue-tests-${process.pid}-${Date.now()}`)
  const cmd = /\bvitest\b/.test(s) ? `npx --no-install vitest run --reporter=json --outputFile='${rep}'` : /\bjest\b/.test(s) ? `npx --no-install jest --json --outputFile='${rep}'`
    : /\bnode\b.*--test\b/.test(s) ? `node --test --test-reporter=junit --test-reporter-destination='${rep}' ${s.match(/--test ([\w./* "'-]+)$/)?.[1] ?? ''}`
      : tests.some(t => t.file.endsWith('.py')) ? `python3 -m pytest -q --junitxml='${rep}'` : null
  if (!cmd) return { tests, ran: false, note: 'Cue can run tests from Vitest, Jest, node --test and pytest.' }
  const r = await runShell(cmd, root, projectEnv(env, root), 'project-tests')
  let raw = ''; try { raw = fs.readFileSync(rep, 'utf8'); fs.rmSync(rep) } catch { return { tests, ran: false, note: r.output.trim().split('\n').slice(-3).join(' ') || 'The test run produced no report.' } }
  const got = raw.trimStart().startsWith('{')
    ? (JSON.parse(raw).testResults as any[]).flatMap(f => f.assertionResults.map((a: any) => ({ file: path.relative(fs.realpathSync(root), f.name), name: a.title as string, result: { status: a.status === 'passed' ? 'passed' as const : a.status === 'failed' ? 'failed' as const : 'skipped' as const, at: Date.now(), ...(a.failureMessages?.length ? { output: a.failureMessages.join('\n') } : {}) } })))
    : parseJUnit(raw, fs.realpathSync(root))
  return { ran: true, tests: tests.map(t => { const m = got.filter(g => g.name === t.name && (!g.file || g.file === t.file)); return m.length ? { ...t, result: (m.find(x => x.result.status === 'failed') ?? m[0]!).result } : t }) }
}

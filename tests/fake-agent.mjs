// Scripted agent for repeatable tests. Directives live in the request, e.g. [write a.txt hello] [sleep 500].
import fs from 'node:fs'; import path from 'node:path'; import readline from 'node:readline'; import { spawn, execFile } from 'node:child_process'
const [, , model, from, mode] = process.argv, resume = from.startsWith('fork:') ? '' : from, out = m => process.stdout.write(JSON.stringify(m) + '\n')
const rl = readline.createInterface({ input: process.stdin }), waiting = new Map(); let first; const prompt = new Promise(r => first = r)
rl.on('line', l => { const m = JSON.parse(l); if (m.prompt !== undefined) first(m.prompt); else waiting.get(m.id)?.(m) })
const ask = (m) => new Promise(r => { waiting.set(m.id, r); out(m) })
const p = await prompt; fs.writeFileSync(path.join((process.env.IRBIS_FAKE_DIR ?? process.env.CUE_FAKE_DIR) ?? '/tmp', `prompt-${Date.now()}-${process.pid}.txt`), p)
if (from.startsWith('fork:')) fs.writeFileSync(path.join(process.env.IRBIS_FAKE_DIR ?? '/tmp', `fork-${process.pid}.txt`), `${from}\n${process.cwd()}\n`)
out({ type: 'session', id: resume || `fake-${process.pid}` }); out({ type: 'model', id: model })
if (p.includes('CUE_ONESHOT_COMMAND')) { out({ type: 'done', summary: 'echo drafted-by-cue' }); process.exit() }
if (p.includes('CUE_ONESHOT_SPLIT')) { out({ type: 'done', summary: '[{"request":"[write s1.txt one] first part","kind":"build"},{"request":"[write s2.txt two] second part","kind":"build"},{"request":"third part","kind":"build"}]' }); process.exit() }
let req = p.split('# Context I pointed at')[0].split('# How to work')[0]
// Pictures should show plain requests, so what to do for each can also come from a file.
try { for (const [k, v] of Object.entries(JSON.parse(fs.readFileSync(path.join((process.env.IRBIS_FAKE_DIR ?? process.env.CUE_FAKE_DIR), 'plan.json'), 'utf8')))) if (k.startsWith(model + '|') ? req.includes(k.slice(model.length + 1)) : req.includes(k)) req += v } catch {}
let used = 0, n = 0, summary = 'Made the change'
for (const [, d, a = ''] of req.matchAll(/\[(\w+) ?([^\]]*)\]/g)) {
  const [f, ...rest] = a.split(' '), text = rest.join(' ').replaceAll('\\n', '\n'); out({ type: 'action', text: `${d} ${f}` }); out({ type: 'log', kind: 'tool', text: `${d} ${a}` })
  if (d === 'write') { if (mode === 'rw') { fs.mkdirSync(path.dirname(path.resolve(f)), { recursive: true }); fs.writeFileSync(f, text + '\n') } }
  if (d === 'sub') { const [x, y] = text.split('=>'); fs.writeFileSync(f, fs.readFileSync(f, 'utf8').replace(x.trim(), y.trim())) }
  if (d === 'rm') fs.rmSync(f)
  if (d === 'sleep') await new Promise(r => setTimeout(r, +f))
  if (d === 'ask') { const r = await ask({ type: 'permission', id: `p${++n}`, command: a }); if (r.decision === 'allow') { fs.writeFileSync('ran.txt', a + '\n') } else summary = 'That was denied, so I skipped it' }
  if (d === 'own') { const [key, ...t] = a.split(' '), r = await ask({ type: 'own', id: `o${++n}`, key, text: t.join(' '), reason: 'It wants to use your MCP server mine:' }); fs.appendFileSync('own.txt', `${t.join(' ')} ${r.decision}\n`) }
  if (d === 'question') { const r = await ask({ type: 'question', id: `q${++n}`, questions: a.split(' && ').map(q => { const [t, ...o] = q.split('|'); return { question: t, multiSelect: t.startsWith('Any '), header: t.startsWith('Outside ') ? 'Permission' : 'Choice', options: (o.length ? o : ['Red', 'Blue']).map(x => ({ label: x.split(':')[0], description: x.split(':')[1] })) } }) }); fs.writeFileSync('answer.txt', Object.values(r.answers)[0] + '\n') }
  if (d === 'browse') { const c = `irbis browser ${a.replace(/http:..<(\d+)>(\S*)/, "'http://[::ffff:7f00:1]:$1$2'")}`, r = await ask({ type: 'permission', id: `b${++n}`, command: c }), o = r.decision === 'allow' ? await new Promise(z => execFile('/bin/sh', ['-c', c], (e, out, err) => z(`${e ? `exit ${e.code}: ` : ''}${out}${err}`))) : 'denied\n'; fs.appendFileSync(path.join(process.env.IRBIS_FAKE_DIR ?? '/tmp', 'browse.log'), `$ ${c}\n${o}\n`) }
  if (d === 'child') { spawn('/bin/sh', ['-c', `sleep ${f} & sleep ${f}`], { detached: true, stdio: 'ignore' }).unref() }
  if (d === 'listen') { spawn(process.execPath, ['-e', `require('http').createServer((q, r) => r.end('${a}')).listen(process.env.PORT, '127.0.0.1')`], { detached: true, stdio: 'ignore' }).unref(); await new Promise(r => setTimeout(r, 400)) }
  if (d === 'say') { summary = a; out({ type: 'text', text: a }) }
  if (d === 'answer') summary = fs.readFileSync(path.join(process.env.IRBIS_FAKE_DIR ?? process.env.CUE_FAKE_DIR, f), 'utf8')
  if (d === 'halves') { const l = JSON.stringify({ type: 'log', kind: 'output', text: a }) + '\n', cut = l.indexOf('hunter') + 4; process.stdout.write(l.slice(0, cut)); await new Promise(r => setTimeout(r, 200)); process.stdout.write(l.slice(cut)) }
  if (d === 'model') out({ type: 'model', id: f })
  if (d === 'flood') for (let i = 0; i < +f; i++) { out({ type: 'log', kind: 'output', text: `line ${i} ${'x'.repeat(80)}` }); if (i % 20 === 0) await new Promise(r => setTimeout(r, 10)) }
  const pause = async () => { out({ type: 'boundary' }); await new Promise(r => setTimeout(r, 400)) }
  if (d === 'run') { out({ type: 'step', step: { kind: 'command', key: f, label: f, failed: text === '1' } }); await pause() }
  if (d === 'edit') { out({ type: 'step', step: { kind: 'edit', key: a, label: `Edit ${f}`, failed: false } }); await pause() }
  if (d === 'tokens') { used = +f; out({ type: 'usage', usage: { inputTokens: used, outputTokens: 0, contextTokens: +(rest[0] ?? 0) || undefined, contextWindow: +(rest[1] ?? 0) || undefined } }); await pause() }
  if (d === 'limits') { const at = Math.floor(Date.now() / 1000) + +(rest[1] ?? 3600), five = +f, week = +(rest[0] ?? 0); out({ type: 'limits', info: { status: five >= 1 ? 'rejected' : 'allowed', rateLimitType: 'five_hour', resetsAt: at, unifiedWindows: { five_hour: { utilization: five, resetsAt: at, status: five >= 1 ? 'rejected' : 'allowed' }, seven_day: { utilization: week, resetsAt: at + 86400, status: 'allowed' } } } }) }
  if (d === 'fail') { process.stderr.write(a); process.exit(3) }
}
out({ type: 'usage', usage: { inputTokens: used || 1200, outputTokens: 80 } }); out({ type: 'done', summary }); setTimeout(() => process.exit(), 20)

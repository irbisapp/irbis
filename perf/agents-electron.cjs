// Memory with 4 real Claude Haiku agents working in a throwaway repo. Cue and agents are counted apart. Uses a little plan usage.
const { _electron } = require('@playwright/test'), path = require('path'), fs = require('fs'), os = require('os'), root = path.join(__dirname, '..'), { execFileSync } = require('child_process')
const PROBE = path.join(os.tmpdir(), `cue-probe-${process.getuid()}`), b = path.join(root, 'release/mac-arm64/Cue.app'), MB = 1048576
;(async () => {
  const d = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'cue-perf-')); fs.mkdirSync(d + '/shop'); for (let i = 0; i < 6; i++) fs.writeFileSync(`${d}/shop/part${i}.js`, `// part ${i}\nexports.f${i} = (a, b) => a * ${i} + b\n`)
  execFileSync('/bin/sh', ['-c', 'git init -qb main; git add -A; git -c user.name=p -c user.email=p@example.com commit -qm s'], { cwd: d + '/shop' })
  const env = { ...process.env, CUE_DATA_DIR: d + '/data' }; delete env.ELECTRON_RUN_AS_NODE
  const app = await _electron.launch({ executablePath: b + '/Contents/MacOS/Cue', args: ['-ApplePersistenceIgnoreState', 'YES'], env }), pid = app.process().pid, p = await app.firstWindow(); await p.waitForSelector('body[data-ready]')
  const inv = (m, a) => p.evaluate(([m, a]) => window.cue.invoke(m, a), [m, a])
  try {
    await inv('openProject', { path: d + '/shop' }); await p.reload(); await p.waitForSelector('.xterm-screen')
    let model; for (let i = 0; i < 60 && !model; i++) { await p.waitForTimeout(500); model = (await inv('boot')).ok.clis.flatMap(c => c.models).find(m => /haiku/.test(m.id)) }
    for (let i = 0; i < 4; i++) { const r = await inv('start', { request: `Write a detailed 3000 word guide to part${i}.js in a new file guide${i}.md. Take your time and be thorough.`, kind: 'build', items: [], model: model.key }); if (r.error) throw new Error(r.error) }
    const sample = () => {
      const rows = execFileSync('/bin/ps', ['-axo', 'pid=,ppid=,comm=']).toString().split('\n').map(l => l.trim().match(/^(\d+)\s+(\d+)\s+(.+)$/)).filter(Boolean), ids = [pid]; for (const x of ids) for (const r of rows) if (+r[2] === x) ids.push(+r[1])
      const mem = l => l.length ? execFileSync(PROBE, ['mem', ...l.map(String)]).toString().trim().split('\n').reduce((s, l) => s + +l.split(' ')[1], 0) / MB : 0, name = i => rows.find(r => +r[1] === i)?.[3] ?? '', mine = ids.filter(i => name(i).startsWith(b)), rest = ids.filter(i => !mine.includes(i)), agents = rest.filter(i => /claude|node/.test(name(i)))
      return { cue: Math.round(mem(mine)), agents: Math.round(mem(agents)), agentProcesses: agents.length }
    }
    const got = []; for (let i = 0; i < 45; i++) { await p.waitForTimeout(1000); const n = (await inv('boot')).ok.cards.filter(c => c.state === 'working' && c.sessionId).length, s = { working: n, ...sample() }; if (n === 4) got.push(s); else if (got.length) break; if (got.length >= 20) break }
    const med = k => got.map(g => g[k]).sort((a, b) => a - b)[got.length >> 1]
    console.log(JSON.stringify({ samples: got.length, cue_mb: med('cue'), agents_mb: med('agents'), agent_processes: med('agentProcesses'), cue_max: Math.max(...got.map(g => g.cue)), agents_max: Math.max(...got.map(g => g.agents)) }))
  } catch (e) { console.log('failed', e.message) }
  const gone = new Promise(r => app.process().once('exit', r)); await app.evaluate(({ app }) => app.quit()).catch(() => {}); await gone; fs.rmSync(d, { recursive: true, force: true }); process.exit()
})()

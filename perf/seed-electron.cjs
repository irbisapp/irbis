// Opens a small throwaway project once, so later plain launches start with one terminal tab.
const { _electron } = require('@playwright/test'), path = require('path'), root = path.join(__dirname, '..'), home = process.argv[2], { execFileSync } = require('child_process')
;(async () => {
  execFileSync('/bin/sh', ['-c', 'echo hi > a.txt; git init -qb main; git add -A; git -c user.name=p -c user.email=p@example.com commit -qm s'], { cwd: home + '/project' })
  const env = { PATH: process.env.PATH, HOME: home, SHELL: '/bin/zsh', USER: process.env.USER, CUE_DATA_DIR: home + '/cue-data' }
  const app = await _electron.launch({ executablePath: path.join(root, 'release/mac-arm64/Cue.app/Contents/MacOS/Cue'), args: ['-ApplePersistenceIgnoreState', 'YES'], env }), p = await app.firstWindow(); await p.waitForSelector('body[data-ready]')
  await p.evaluate(d => window.cue.invoke('openProject', { path: d }), home + '/project'); await p.reload(); await p.waitForSelector('.xterm-screen'); await p.waitForTimeout(800); const gone = new Promise(r => app.process().once('exit', r)); await app.evaluate(({ app }) => app.quit()).catch(() => {}); await gone; process.exit()
})()

// Drives the packaged prototype for load.py. Prints JSON lines and waits for "ok" after each mark.
const { _electron } = require('@playwright/test'), path = require('path'), fs = require('fs'), home = process.argv[2], rl = require('readline').createInterface({ input: process.stdin })
const say = o => console.log(JSON.stringify(o)), ok = () => new Promise(r => rl.once('line', r))
;(async () => {
  const app = await _electron.launch({ executablePath: path.join(__dirname, '../release/mac-arm64/Cue.app/Contents/MacOS/Cue'), args: ['-ApplePersistenceIgnoreState', 'YES'], cwd: home, env: { PATH: '/usr/bin:/bin:/usr/sbin:/sbin', HOME: home, SHELL: '/bin/zsh', USER: process.env.USER, CUE_DATA_DIR: home + '/cue-data' } })
  const p = await app.firstWindow(); await p.waitForSelector('.xterm-screen')
  await app.evaluate(({ BrowserWindow, screen }) => { const r = screen.getAllDisplays().find(d => d.scaleFactor === 2); if (r) BrowserWindow.getAllWindows()[0].setBounds({ x: r.bounds.x + 40, y: r.bounds.y + 60, width: 1412, height: 878 }) })
  const mark = async name => { say({ mark: name, pid: app.process().pid, scale: await p.evaluate(() => devicePixelRatio) }); await ok() }
  await p.waitForTimeout(5300); await mark('idle')
  // From the key event to the first WebGL draw after the shell's echo came back.
  const got = await p.evaluate(async () => {
    const el = document.querySelector('.xterm-helper-textarea'); el.focus(); let echoed = false, done; window.cue.on(n => { if (/data|term/i.test(n)) echoed = true })
    for (const k of ['drawElementsInstanced', 'drawArraysInstanced']) { const f = WebGL2RenderingContext.prototype[k]; WebGL2RenderingContext.prototype[k] = function (...a) { const r = f.apply(this, a); if (echoed && done) { const d = done; done = null; this.finish(); d(performance.now()) } return r } }
    const out = []; for (let i = 0; i < 60; i++) { echoed = false; const t = performance.now(), end = new Promise(r => { done = r; setTimeout(() => r(null), 500) }); const o = { key: 'x', code: 'KeyX', keyCode: 88, charCode: 120, which: 120, bubbles: true, cancelable: true }; el.dispatchEvent(new KeyboardEvent('keydown', { ...o, which: 88, charCode: 0 })); el.dispatchEvent(new KeyboardEvent('keypress', o)); el.dispatchEvent(new KeyboardEvent('keyup', o)); const e = await end; done = null; if (e) out.push(e - t); await new Promise(r => setTimeout(r, 60)) }
    return out.sort((a, b) => a - b)
  }); say(got.length ? { latency_ms: got[got.length >> 1], p95_ms: got[Math.floor(got.length * .95)], samples: got.length } : { latency_failed: true })
  await p.locator('.xterm-helper-textarea').first().press('Control+c'); await p.keyboard.type('zsh ~/b.sh'); await p.keyboard.press('Enter')
  for (let i = 0; i < 2000 && !fs.existsSync(home + '/took'); i++) await p.waitForTimeout(20)
  await mark('after_output'); await p.waitForTimeout(8000); await mark('after_output_settled')
  const gone = new Promise(r => app.process().once('exit', r)); await app.evaluate(({ app }) => app.quit()).catch(() => {}); await gone; process.exit()
})()

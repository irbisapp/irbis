import { expect, test } from '@playwright/test'
import fs from 'node:fs'
import path from 'node:path'
import { BUGGY, g, open, repo, sees, shell, shot, text } from './app'

test('15. Vim opens, edits, saves and quits', async () => {
  const c = await open(), { page: p } = c; await shell(p, 'vim -u NONE notes.txt', 'hello'); await p.keyboard.type('ggOfrom vim'); await p.keyboard.press('Escape'); await sees(p, 'from vim'); await p.keyboard.type(':wq'); await p.keyboard.press('Enter')
  await sees(p, /% $|%$/); expect(fs.readFileSync(path.join(c.dir, 'notes.txt'), 'utf8')).toBe('from vim\nhello\n'); await shell(p, 'seq 1 500 | less', /^1\n2\n/m); await p.keyboard.press('q'); await shell(p, 'echo back', /^back$/m); await c.quit()
})
test('my shell config loads, integration reports commands, and dotfiles are untouched', async () => {
  const c = await open(), { page: p } = c, rc = fs.readFileSync(path.join(c.home, '.zshrc'), 'utf8')
  await shell(p, 'echo "$FROM_MY_ZSHRC:$ZDOTDIR:$HISTFILE:$TERM_PROGRAM:${CUE_DATA_DIR:-clean}"', `yes:${c.home}:${c.home}/.zsh_history:Cue:clean`); await shell(p, 'cd src; false', /false/)
  await expect.poll(() => p.evaluate(() => { const t = (window.__cue as any).term((window.__cue as any).get().pane); return [t.cwd.split('/').pop(), t.blocks.at(-1).command, t.blocks.at(-1).exitCode] })).toEqual(['src', 'cd src; false', 1])
  expect(fs.readFileSync(path.join(c.home, '.zshrc'), 'utf8')).toBe(rc); expect(fs.readdirSync(c.home).filter(f => !f.startsWith('.zsh') && f !== 'Library' && !f.startsWith('.CF'))).toEqual([]); await c.quit()
})
test('tabs, splits, search and restore after relaunch', async () => {
  let c = await open(), p = c.page; await shell(p, 'cd src', /src/); await p.keyboard.press('Meta+d'); await expect(p.locator('.term')).toHaveCount(2); await p.keyboard.press('Meta+Shift+d'); await expect(p.locator('.term')).toHaveCount(3)
  await p.keyboard.press('Meta+t'); await expect(p.locator('.tab')).toHaveCount(2); await sees(p, /% ?$/); await p.keyboard.type('echo needle-42'); await p.keyboard.press('Enter'); await p.keyboard.press('Meta+f'); await p.getByLabel('Search the terminal').fill('needle-42'); await expect.poll(() => p.evaluate(() => (window.__cue as any).term((window.__cue as any).get().pane).x.getSelection())).toBe('needle-42'); await p.keyboard.press('Escape')
  await p.keyboard.press('Meta+b'); await expect(p.locator('.side')).toHaveCount(0); await p.keyboard.press('Meta+/'); await shot(p, 'shortcuts'); await p.keyboard.press('Escape'); await p.waitForTimeout(500)
  c = await c.relaunch(); p = c.page; await expect(p.locator('.tab')).toHaveCount(2); await expect(p.locator('.side')).toHaveCount(0); await p.locator('.tab [role=tab]').first().click(); await expect(p.locator('.tabpage:not(.off) .term')).toHaveCount(3); await shot(p, 'splits')
  await p.keyboard.press('Meta+w'); await expect(p.locator('.tabpage:not(.off) .term')).toHaveCount(2); await c.quit()
})
test('each command is recorded with folder, exit code, commit and lockfile, without secrets', async () => {
  const c = await open(repo({ ...BUGGY, 'package-lock.json': '{}' })), { page: p } = c
  await shell(p, 'false'); await shell(p, 'deploy --token sup3rsecret; true', /not found/); await shell(p, ' echo private', /^private$/m); await shell(p, 'cd src; echo in-src', /^in-src$/m); await sees(p, /% ?$/); await p.waitForTimeout(400); await c.quit()
  const { DatabaseSync } = process.getBuiltinModule('node:sqlite'), db = new DatabaseSync(path.join(c.data, 'cue.sqlite')), rows = db.prepare('SELECT * FROM commands ORDER BY id').all() as any[], head = g(c.dir, 'rev-parse', 'HEAD').trim()
  expect(rows.map(r => [r.command, r.exit_code, r.cwd, r.git_commit])).toEqual([['false', 1, c.dir, head], ['deploy --token [hidden] true', 0, c.dir, head], ['cd src; echo in-src', 0, c.dir, head]].map((r, i) => i === 1 ? [rows[1].command, 0, c.dir, head] : r))
  expect(rows[1].command).toContain('[hidden]'); expect(JSON.stringify(rows)).not.toContain('sup3rsecret'); expect(rows[0].lock_hash).toMatch(/^[0-9a-f]{64}$/); expect(rows[0].ended_at).toBeGreaterThanOrEqual(rows[0].started_at)
})
test('floods do not lock up, and the interface has no Node access', async () => {
  const c = await open(undefined, { size: [1100, 700] }), { page: p } = c; await shell(p, 'seq 1 200000', /^200000$/m); expect((await text(p)).split('\n').length).toBeGreaterThan(9000); await shot(p, 'small')
  expect(await p.evaluate(() => [typeof (globalThis as any).require, typeof (globalThis as any).process, document.documentElement.scrollWidth <= innerWidth])).toEqual(['undefined', 'undefined', true])
  const bad = await p.evaluate(async () => { const r = await window.cue.invoke('readFile', { path: '../../../etc/hosts' }), q = await window.cue.invoke('termWrite', { id: 5 }), n = await window.cue.invoke('toString', undefined).catch(e => ({ error: String(e) })); return [r.error, q.error, n.error] }); for (const e of bad) expect(e).toBeTruthy(); await c.quit()
})
test('real key presses reach the native shortcut hook once', async () => {
  const c = await open(), { page: p } = c, press = (keyCode: string) => c.app.evaluate(({ BrowserWindow }, keyCode) => { const w = BrowserWindow.getAllWindows()[0]!.webContents; w.sendInputEvent({ type: 'keyDown', keyCode, modifiers: ['meta'] }); w.sendInputEvent({ type: 'keyUp', keyCode, modifiers: ['meta'] }) }, keyCode)
  await press('t'); await expect(p.locator('.tab')).toHaveCount(2); await p.waitForTimeout(300); await expect(p.locator('.tab')).toHaveCount(2); await press('k'); await expect(p.locator('.pointing')).toBeVisible(); await c.quit()
})

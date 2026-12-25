import { expect, test, type Page } from '@playwright/test'
import fs from 'node:fs'
import path from 'node:path'
import { BUGGY, card, fingerprint, open, repo, shell, shot } from './app'
const point = async (p: Page, cmd: string, sees: string, request: string) => { await shell(p, cmd, sees); await expect.poll(() => p.evaluate(() => (window.__cue as any).term((window.__cue as any).get().pane).blocks.at(-1)?.exitCode)).toBeDefined(); await p.keyboard.press('Meta+k'); await p.locator('.target.hot[data-target=error]').waitFor(); await p.keyboard.press('Enter'); await p.getByLabel('Request').fill(request); await p.keyboard.press('Enter'); await p.locator('.pointing').waitFor({ state: 'detached' }) }
const prompt = (c: any) => fs.readdirSync(c.fake).filter((f: string) => f.startsWith('prompt')).map((f: string) => fs.readFileSync(path.join(c.fake, f), 'utf8')).join('\n')

test('proof: Before fails, After passes, and only then it says Fixed', async () => {
  const c = await open(), { page: p } = c, was = fingerprint(c.dir); await point(p, 'node app.js', 'TypeError', 'Fix it [sub app.js user.name=>"hi"] [sleep 500]')
  await expect(card(p, 'done')).toContainText('Fixed'); await expect(p.locator('.proof')).toContainText(/Before.*Exit 1.*After.*Exit 0/s); await shot(p, 'proof-fixed'); expect(prompt(c)).toContain('saw the same error, exit code 1'); expect(fingerprint(c.dir)).toEqual(was)
  await p.locator('.proof').click(); await expect(p.getByRole('region')).toContainText("Cannot read properties of undefined (reading 'name')"); await expect(p.getByRole('region')).toContainText('After, exit code 0'); await c.quit()
})
test('proof: the same error is Still broken, a different one is Partly fixed, and Redirect proves it again', async () => {
  const c = await open(), { page: p } = c; await point(p, 'node app.js', 'TypeError', 'Fix it [write other.txt x]'); await expect(card(p, 'done')).toContainText('Still broken')
  const say = async (t: string) => { await p.getByRole('button', { name: 'Redirect' }).click(); await p.getByLabel('New message').fill(t); await p.keyboard.press('Enter') }
  await say('Again [sub app.js user.name=>nope]'); await expect(card(p, 'done')).toContainText('Partly fixed'); await shot(p, 'proof-partly'); await say('Again [sub app.js nope=>1]'); await expect(card(p, 'done')).toContainText('Fixed'); await expect(card(p, 'done')).not.toContainText('Partly'); await c.quit()
})
test('proof: an error that does not happen in the copy says so, and what the first run wrote is not kept', async () => {
  const c = await open(repo({ ...BUGGY, '.gitignore': 'local.flag\n', 'flaky.js': "const fs = require('fs')\nfs.writeFileSync('trace.log', 'x')\nif (fs.existsSync('local.flag')) throw new Error('only here')\n", })), { page: p } = c; fs.writeFileSync(path.join(c.dir, 'local.flag'), '1')
  await point(p, 'node flaky.js', 'only here', 'Fix it [write a.txt x]'); await expect(card(p, 'done')).toContainText("Couldn't reproduce"); await expect(card(p, 'done')).not.toContainText('Fixed'); await expect(card(p, 'done')).toContainText('a.txt'); await expect(card(p, 'done')).not.toContainText('2 files'); await shot(p, 'proof-none'); expect(prompt(c)).toContain('could not reproduce'); await c.quit()
})
test('proof: a command that deletes data is not rerun without a yes', async () => {
  const files = { ...BUGGY, 'cache.js': "const fs = require('fs')\nfs.appendFileSync(process.env.HOME + '/ran.txt', 'x')\nfs.rmSync('cache', { recursive: true, force: true })\nthrow new Error('cache broke')\n" }
  const c = await open(repo(files)), { page: p } = c, ran = () => fs.readFileSync(path.join(c.home, 'ran.txt'), 'utf8').length
  await point(p, 'node cache.js', 'cache broke', 'Fix it [write a.txt x]'); await expect(card(p, 'needs_me')).toContainText('rmSync'); await p.waitForTimeout(500); expect(ran()).toBe(1); expect(prompt(c)).toBe(''); await shot(p, 'proof-ask')
  await p.getByRole('button', { name: 'Skip proof' }).click(); await expect(card(p, 'done')).toContainText('You chose not to rerun'); expect(ran()).toBe(1)
  await p.getByRole('button', { name: 'Toss' }).click(); await p.getByRole('button', { name: 'Toss for good?' }).click(); await expect(p.locator('.card')).toHaveCount(0)
  await point(p, 'node cache.js', 'cache broke', 'Fix it [write a.txt x]'); await p.getByRole('button', { name: 'Rerun it' }).click(); await expect(card(p, 'done')).toContainText('Still broken'); expect(ran()).toBe(4); await c.quit()
})
test('proof: Stop works while Cue is asking or reproducing', async () => {
  const c = await open(repo({ ...BUGGY, 'slow.js': "console.log('Error: slow one')\nif (__dirname.includes('worktrees')) setTimeout(() => {}, 60000); else process.exit(1)\n" })), { page: p } = c
  await point(p, 'node slow.js', 'slow one', 'Fix it'); await expect(card(p, 'working')).toContainText('Reproducing the error'); await p.getByRole('button', { name: 'Stop' }).click(); await expect(card(p, 'failed')).toContainText('You stopped this'); expect(prompt(c)).toBe(''); await c.quit()
})

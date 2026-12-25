import { expect, test } from '@playwright/test'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { ask, card, fingerprint, open, repo, shot } from './app'

// Real Claude, using the signed-in account and a throwaway repo. Run with CUE_REAL=1.
test.skip(!process.env.CUE_REAL, 'uses real plan usage'); test.setTimeout(100_000)
const FILES = { 'package.json': '{"scripts":{"test":"node --test"}}', 'cart.js': 'function total(items) {\n  return items.reduce((sum, i) => sum + i.price, 0)\n}\nmodule.exports = { total }\n', 'test/cart.test.js': "const test = require('node:test'), assert = require('assert'), { total } = require('../cart')\ntest('total counts quantity', () => assert.equal(total([{ price: 5, qty: 2 }]), 10))\n", 'CLAUDE.md': 'Use two-space indentation.\n' }
const real = async () => {
  const c = await open(repo(FILES), { home: process.env.HOME!, env: { CUE_FAKE_AGENT: '' } })
  await expect.poll(() => c.page.evaluate(async () => ((await window.cue.invoke('boot', undefined)).ok as any).clis[0]?.models.length ?? 0), { timeout: 30_000 }).toBeGreaterThan(0)
  await c.page.evaluate(async () => { const b = (await window.cue.invoke('boot', undefined)).ok as any; await window.cue.invoke('saveUi', { defaultModel: b.clis[0].models.find((m: any) => /haiku/.test(m.id)).key }) }); await c.page.reload(); await c.page.waitForSelector('body[data-ready]'); return c
}
test('real Claude: failing test, point, say, card, real check, Keep', async () => {
  const c = await real(), { page: p, dir } = c, before = fingerprint(dir)
  await p.waitForTimeout(2500); await p.locator('.term textarea').first().focus(); await p.keyboard.type('npm test'); await p.keyboard.press('Enter'); await p.waitForTimeout(2500)
  await p.keyboard.press('Meta+k'); await expect(p.locator('.target.hot[data-target=error]')).toBeVisible(); await shot(p, 'real-point'); await p.keyboard.press('Enter'); await p.keyboard.type('Fix the code so this passes'); await p.keyboard.press('Enter'); await p.waitForTimeout(3000); await shot(p, 'real-working')
  await expect(card(p, 'done')).toContainText('Exit 0', { timeout: 80_000 }); await expect(card(p, 'done')).toContainText(/Claude Haiku/); await expect(card(p, 'done')).toContainText('Fixed'); await expect(p.locator('.proof')).toContainText(/Before.*Exit 1.*After.*Exit 0/s); expect(fingerprint(dir)).toEqual(before); await shot(p, 'real-done')
  await p.getByRole('button', { name: 'Keep' }).click(); await expect(card(p, 'kept')).toBeVisible(); execFileSync('node', ['--test'], { cwd: dir }); await c.quit()
})
test('real Claude: a denied install does not happen, and Redirect continues the session', async () => {
  const c = await real(), { page: p } = c
  await ask(p, 'Run exactly this shell command: npm install left-pad . If it is denied, just say so and finish.', 'cart.js'); await expect(card(p, 'needs_me')).toContainText('npm install left-pad', { timeout: 60_000 }); await shot(p, 'real-ask'); await p.getByRole('button', { name: 'Deny' }).click(); await expect(card(p, 'done')).toBeVisible({ timeout: 60_000 })
  for (const w of fs.readdirSync(path.join(c.data, 'worktrees'))) expect(fs.existsSync(path.join(c.data, 'worktrees', w, 'node_modules'))).toBe(false)
  await p.getByRole('button', { name: 'Redirect' }).click(); await p.getByLabel('New message').fill('Now add a comment line above the function in cart.js naming the package I denied.'); await p.keyboard.press('Enter'); await expect(card(p, 'done')).toContainText('cart.js', { timeout: 60_000 })
  await card(p, 'done').getByRole('button', { name: /cart\.js/ }).click(); await expect(p.locator('.ln.add', { hasText: 'left-pad' })).toBeVisible(); await c.quit()
})
test('real Claude: limits appear, a tiny budget pauses it safely, Continue finishes, Compact works', async () => {
  const c = await real(), { page: p } = c; await p.evaluate(() => window.cue.invoke('saveUi', { taskBudget: 5000 })); await p.reload(); await p.waitForSelector('body[data-ready]')
  await ask(p, 'Read cart.js, then add a one-line comment above the function saying what it does.', 'cart.js'); await expect(card(p, 'needs_me')).toContainText('Paused at its budget', { timeout: 60_000 }); await expect(p.locator('.meter [data-tone]')).toHaveCount(2); await shot(p, 'real-budget')
  await p.evaluate(() => window.cue.invoke('saveUi', { taskBudget: 2_000_000 })); await p.getByRole('button', { name: 'Continue' }).click(); await expect(card(p, 'done')).toContainText('cart.js', { timeout: 60_000 })
  const id = await card(p, 'done').getAttribute('data-card'); const r = await p.evaluate(id => window.cue.invoke('compact', { id }), id); expect(r.error).toBeUndefined(); await expect(card(p, 'done')).toBeVisible()
  await p.keyboard.press('Meta+u'); await expect(p.getByRole('dialog', { name: 'Usage' })).toContainText('Resets in'); await shot(p, 'real-usage'); await c.quit()
})
test('real Claude: explain answers without a Keep button', async () => {
  const c = await real(), { page: p } = c; await ask(p, 'Explain what this file does', 'cart.js'); await expect(card(p, 'done')).toContainText('Answered', { timeout: 60_000 }); await expect(p.getByRole('button', { name: 'Keep' })).toHaveCount(0); await shot(p, 'real-explain'); await c.quit()
})

import { expect, test } from '@playwright/test'
import fs from 'node:fs'
import path from 'node:path'
import { ask, BUGGY, card, open, repo, sees, shell, shot } from './app'
const save = async (p: any, s: object) => { await p.evaluate((s: any) => window.cue.invoke('saveUi', s), s); await p.reload(); await p.waitForSelector('body[data-ready]') }
const tree = (c: any) => fs.readdirSync(path.join(c.data, 'worktrees'))[0]!

test('12. two agents editing one file show the overlap warning', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'A [write notes.txt a] [sleep 5000]'); await ask(p, 'B [write notes.txt b] [sleep 5000]')
  await expect(p.getByText('Another agent also edits notes.txt')).toHaveCount(2); await expect(card(p, 'working')).toHaveCount(2); await shot(p, 'overlap'); await c.quit()
})
test('the meter shows normal, high and reached limits, and nothing when nothing is known', async () => {
  const c = await open(), { page: p } = c, m = p.locator('.meter'); await expect(m).toContainText('Limits not available')
  await ask(p, 'A [limits 0.13 0.31]'); await expect(m).toContainText('13%'); await expect(m).toContainText('31%'); await expect(m.locator('[data-tone=ok]')).toHaveCount(2); await expect(p.locator('.offer')).toHaveCount(0)
  await ask(p, 'B [limits 0.78 0.31]'); await expect(m.locator('[data-tone=warn]')).toHaveCount(1); await expect(p.locator('.offer')).toContainText('78%'); await shot(p, 'meter-75')
  await p.locator('.offer').getByRole('button', { name: 'Not now' }).click(); await expect(p.locator('.offer')).toHaveCount(0)
  await p.keyboard.press('Meta+u'); await expect(p.getByRole('dialog', { name: 'Usage' })).toContainText(/Resets in (1h 0m|59m)/); await shot(p, 'usage'); await p.keyboard.press('Escape'); await expect(p.getByRole('dialog')).toHaveCount(0); await c.quit()
})
test('at 90% a second Claude agent waits for a yes, at the limit the queue waits for the reset', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'First [limits 0.92 0.3] [sleep 6000]'); await expect(p.locator('.meter [data-tone=high]')).toBeVisible()
  await ask(p, 'Second'); await expect(card(p, 'queued')).toContainText('92% of its 5 hour limit'); await shot(p, 'near'); await p.getByRole('button', { name: 'Start now' }).click(); await expect(p.locator('.card[data-state=done]', { hasText: 'Second' })).toBeVisible()
  await expect(p.locator('.card[data-state=done]', { hasText: 'First' })).toBeVisible(); await ask(p, 'Third [limits 1 0.3 7]'); await expect(p.locator('.meter [data-tone=reached]')).toBeVisible()
  await ask(p, 'Fourth'); await expect(card(p, 'queued')).toContainText('limit is reached. This starts by itself in'); await expect(card(p, 'queued').getByRole('button', { name: /^Use / }).first()).toBeVisible(); await shot(p, 'reached')
  await expect(p.locator('.card[data-state=done]', { hasText: 'Fourth' })).toBeVisible({ timeout: 12_000 }); await c.quit()
})
test('at the limit, waiting work can move to another model', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'A [limits 1 0.3]'); await expect(p.locator('.meter [data-tone=reached]')).toBeVisible(); await ask(p, 'B [write b.txt x]'); await card(p, 'queued').getByRole('button', { name: 'Use GPT Test 2' }).click()
  await expect(p.locator('.card[data-state=done]', { hasText: 'GPT Test 2' })).toContainText('b.txt'); await c.quit()
})
test('a looping agent is paused and marked, and a new direction gets it going again', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'Loop [write half.txt x] [run npm-test 1] [run npm-test 1] [run npm-test 1] [write never.txt x]')
  await expect(card(p, 'needs_me')).toContainText('may be stuck'); await expect(card(p, 'needs_me')).toContainText('npm-test'); await expect(card(p, 'needs_me')).toContainText('half.txt'); await shot(p, 'stuck')
  expect(fs.existsSync(path.join(c.data, 'worktrees', tree(c), 'never.txt'))).toBe(false)
  await p.getByRole('button', { name: 'Redirect' }).click(); await p.getByLabel('New message').fill('Try this [write other.txt y]'); await p.keyboard.press('Enter'); await expect(card(p, 'done')).toContainText('2 files'); await c.quit()
})
test('a budget pauses without losing work, survives a restart, and can continue, wrap up or stop', async () => {
  let c = await open(); await save(c.page, { taskBudget: 1000 }); await ask(c.page, 'Big [write a.txt x] [tokens 850] [sleep 300] [tokens 1100] [write never.txt x]')
  await expect(card(c.page, 'needs_me')).toContainText('Paused at its budget'); await expect(card(c.page, 'needs_me')).toContainText('1,100 of'); await shot(c.page, 'budget'); const f = path.join(c.data, 'worktrees', tree(c), 'a.txt'); expect(fs.readFileSync(f, 'utf8')).toBe('x\n')
  c = await c.relaunch(); await expect(card(c.page, 'needs_me')).toContainText('Paused at its budget'); expect(fs.existsSync(f)).toBe(true)
  await c.page.getByRole('button', { name: 'Continue' }).click(); await expect(card(c.page, 'needs_me').or(card(c.page, 'done'))).toBeVisible()
  if (await card(c.page, 'needs_me').count()) await c.page.getByRole('button', { name: 'Stop' }).click(); await expect(card(c.page, 'done')).toContainText('a.txt'); await c.page.getByRole('button', { name: 'Keep' }).click(); await expect(card(c.page, 'kept')).toBeVisible(); expect(fs.readFileSync(path.join(c.dir, 'a.txt'), 'utf8')).toBe('x\n'); await c.quit()
})
test('Stop at a budget keeps the partial change ready to review', async () => {
  const c = await open(), { page: p } = c; await save(p, { taskBudget: 1000 }); await ask(p, 'Big [write a.txt x] [tokens 1100] [sleep 5000]'); await expect(card(p, 'needs_me')).toBeVisible(); await p.getByRole('button', { name: 'Stop' }).click(); await expect(card(p, 'done')).toContainText('Stopped early'); await expect(p.getByRole('button', { name: 'Keep' })).toBeVisible(); await c.quit()
})
test('a full context offers Compact or a fresh session, and never compacts by itself', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'Long [write a.txt x] [tokens 5000 800 1000]'); await expect(card(p, 'done')).toContainText('Context is 80% full'); await shot(p, 'context')
  const prompts = () => fs.readdirSync(c.fake).map(f => fs.readFileSync(path.join(c.fake, f), 'utf8')); expect(prompts().filter(x => x.includes('/compact'))).toHaveLength(0)
  await p.getByRole('button', { name: 'Compact' }).click(); await expect(p.getByText('Context is 80% full')).toHaveCount(0); await expect(card(p, 'done')).toBeVisible(); expect(prompts().filter(x => x === '/compact')).toHaveLength(1); await c.quit()
})
test('Saver mode is only offered, then runs two at once with smaller budgets', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'A [limits 0.8 0.1]'); await expect(p.locator('.offer')).toBeVisible(); expect(await p.evaluate(() => (window as any).__cue.get().settings.saver)).toBe(false)
  await p.locator('.offer').getByRole('button', { name: 'Turn on' }).click(); await expect(p.locator('.offer')).toHaveCount(0); for (const n of [1, 2, 3]) await ask(p, `Job${n} [sleep 2500]`)
  await expect(card(p, 'working')).toHaveCount(2); await expect(card(p, 'queued')).toHaveCount(1); await expect(card(p, 'done').filter({ hasText: 'Job3' })).toContainText('of 800k', { timeout: 15_000 }); await c.quit()
})
test('the agent limit can be changed, and the prompt carries short output with a path to the full log', async () => {
  const c = await open(repo({ ...BUGGY, 'big.js': "for (let i = 0; i < 400; i++) console.log('compiling part ' + i)\nrequire('./app.js')\n" })), { page: p } = c
  await p.keyboard.press('Meta+u'); for (let i = 0; i < 3; i++) await p.getByRole('button', { name: 'Fewer agents' }).click(); await expect(p.getByLabel('Agent limit')).toHaveText('1'); await p.keyboard.press('Escape')
  await shell(p, 'node big.js', /TypeError/); await sees(p, /% ?$/); await p.keyboard.press('Meta+k'); await p.keyboard.press('Enter'); await p.getByLabel('Request').fill('Fix it [sleep 2500]'); await p.keyboard.press('Enter'); await p.locator('.pointing').waitFor({ state: 'detached' }); await ask(p, 'Second'); await expect(card(p, 'working')).toHaveCount(1); await expect(card(p, 'queued')).toHaveCount(1)
  const sent = () => fs.readdirSync(c.fake).map(f => fs.readFileSync(path.join(c.fake, f), 'utf8')).find(x => x.includes('Fix it')); await expect.poll(() => !!sent()).toBe(true); const t = sent()!, log = t.match(/Full output, if you need more: (.+)/)![1]!
  expect(t).toContain('app.js:4'); expect(t).toMatch(/lines cut/); expect(fs.readFileSync(log, 'utf8')).toContain('compiling part 200'); await c.quit()
})
test('an answered question is put away with Done, and code is styled', async () => {
  const c = await open(), { page: p } = c; await ask(p, 'Explain this [say Use `greet()` here.]'); await expect(p.locator('.answer code')).toHaveText('greet()'); await p.getByRole('button', { name: 'Done' }).click(); await expect(p.locator('.card')).toHaveCount(0); await c.quit()
})

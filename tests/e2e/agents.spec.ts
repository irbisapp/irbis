import { expect, test } from '@playwright/test'
import fs from 'node:fs'
import path from 'node:path'
import { agentPid, alive, ask, card, open, pids, shot } from './app'

test('10. a denied permission is not carried out, an allowed one is, and push is blocked', async () => {
  const c = await open(), { page: p } = c, wt = () => fs.readdirSync(path.join(c.data, 'worktrees')).map(d => path.join(c.data, 'worktrees', d, 'ran.txt')).filter(f => fs.existsSync(f))
  await ask(p, 'One [ask npm install left-pad]'); await expect(card(p, 'needs_me')).toContainText('npm install left-pad'); await expect(card(p, 'needs_me')).toContainText('Network install'); await expect(p.getByRole('button', { name: 'Allow for this agent' })).toHaveCount(0); await shot(p, 'permission')
  await p.getByRole('button', { name: 'Deny' }).click(); await expect(card(p, 'done')).toContainText('denied'); expect(wt()).toEqual([])
  await ask(p, 'Two [ask git -C . push origin main]'); await expect(card(p, 'done')).toHaveCount(2); await expect(p.locator('.card', { hasText: 'Two' })).toContainText('Blocked'); expect(wt()).toEqual([])
  await ask(p, 'Three [ask make thing]'); await p.getByRole('button', { name: 'Allow once' }).click(); await expect(card(p, 'done')).toHaveCount(3); expect(wt()).toHaveLength(1)
  await ask(p, 'Four [question Which color?]'); await p.getByRole('button', { name: 'Blue' }).click(); await p.getByRole('button', { name: 'Answer' }).click(); await expect(card(p, 'done')).toHaveCount(4); await c.quit()
})
test('8. Stop leaves no child processes, even detached ones', async () => {
  const c = await open(), { page: p } = c
  await ask(p, 'Run [child 98701] [sleep 60000]'); await expect.poll(() => pids('sleep 98701').length).toBe(2); const pid = await agentPid(p); expect(alive(pid)).toBe(true)
  await p.getByRole('button', { name: 'Stop' }).click(); await expect(card(p, 'failed')).toContainText('You stopped this'); expect(pids('sleep 98701')).toEqual([]); expect(alive(pid)).toBe(false); await c.quit()
})
test('9. quitting mid-run restores the cards, offers Resume, and leaves no processes', async () => {
  let c = await open(); await ask(c.page, 'Slow [write a.txt x] [child 98702] [sleep 6000]'); await expect(card(c.page, 'working')).toContainText('a.txt'); await expect.poll(() => pids('sleep 98702').length).toBe(2); const pid = await agentPid(c.page)
  await c.quit(); expect(pids('sleep 98702')).toEqual([]); expect(alive(pid)).toBe(false); c = await c.relaunch()
  await expect(card(c.page, 'failed')).toContainText('Cue closed while this was running'); await shot(c.page, 'restored'); await c.page.getByRole('button', { name: 'Resume' }).click(); await expect(card(c.page, 'done')).toContainText('a.txt'); await c.quit()
})
test('7. four agents run at once and a fifth waits', async () => {
  const c = await open(), { page: p } = c; for (let i = 1; i <= 5; i++) await ask(p, `Job ${i} [sleep 2500]`)
  await expect(card(p, 'working')).toHaveCount(4); await expect(card(p, 'queued')).toContainText('Job 5'); await shot(p, 'five'); await expect(card(p, 'done')).toHaveCount(5, { timeout: 20_000 }); await c.quit()
})
test('failures are explained, and secrets are left out', async () => {
  const c = await open(), { page: p } = c; fs.writeFileSync(path.join(c.dir, '.env'), 'K=1')
  await ask(p, 'A [fail 429 usage limit reached]'); await expect(card(p, 'failed')).toContainText('usage limit'); await expect(card(p, 'failed')).toContainText('Left out .env')
  await ask(p, 'B [fail Not logged in]'); await expect(p.locator('.card', { hasText: 'not signed in' })).toBeVisible(); await expect(p.getByRole('button', { name: 'Retry' })).toHaveCount(2)
  await ask(p, 'Explain this [say It greets people.]'); await expect(p.locator('.card', { hasText: 'It greets people.' })).toContainText('Answered'); await expect(p.getByRole('button', { name: 'Keep' })).toHaveCount(0); await c.quit()
})

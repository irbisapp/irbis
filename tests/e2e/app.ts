import { _electron, expect, type ElectronApplication, type Page } from '@playwright/test'
import { execFileSync } from 'node:child_process'
import fs from 'node:fs'
import path from 'node:path'
import { repo, tmp, write } from '../unit/repo'
export { files, fingerprint, g, repo, tmp, write } from '../unit/repo'

export const APP = path.resolve(__dirname, '../..')
export interface Cue { app: ElectronApplication; page: Page; dir: string; data: string; home: string; fake: string; quit(): Promise<void>; relaunch(): Promise<Cue> }
export const BUGGY = { 'app.js': "const user = undefined\n\nfunction greet() {\n  return user.name\n}\ngreet()\n", 'notes.txt': 'hello\n', 'src/util.js': 'export const x = 1\n' }

export async function open(dir = repo(BUGGY), o: { data?: string; home?: string; env?: Record<string, string>; size?: [number, number] } = {}): Promise<Cue> {
  const data = o.data ?? tmp('cue-data-'), home = o.home ?? tmp('cue-userhome-'), fake = tmp('cue-fake-')
  if (!o.home) write(home, '.zshrc', "PROMPT='%% '\nexport FROM_MY_ZSHRC=yes\n")
  const env = { ...process.env, HOME: home, SHELL: '/bin/zsh', CUE_DATA_DIR: data, CUE_FAKE_AGENT: path.join(APP, 'tests/fake-agent.mjs'), CUE_FAKE_NODE: process.execPath, CUE_FAKE_DIR: fake, CUE_HIDDEN: '1', ...o.env } as Record<string, string>
  delete env.ELECTRON_RUN_AS_NODE
  const app = await _electron.launch(process.env.CUE_APP ? { executablePath: process.env.CUE_APP, env } : { args: [APP, '-ApplePersistenceIgnoreState', 'YES'], env, cwd: APP }), proc = app.process(), page = await app.firstWindow()
  page.setDefaultTimeout(8000)
  page.on('pageerror', e => console.log('PAGE ERROR', e.message))
  if (o.size) await app.evaluate(({ BrowserWindow }, s) => BrowserWindow.getAllWindows()[0]!.setContentSize(s[0]!, s[1]!), o.size)
  await page.waitForSelector('body[data-ready]')
  if (!o.data) { await page.evaluate(p => window.cue.invoke('openProject', { path: p }), dir); await page.reload(); await page.waitForSelector('body[data-ready]') }
  await expect(page.locator('.tabpage:not(.off) .xterm-screen').first()).toBeVisible()
  const quit = async () => { if (proc.exitCode !== null || proc.signalCode !== null) return; const gone = new Promise(r => proc.once('exit', r)); await app.evaluate(({ app }) => app.quit()).catch(() => {}); await gone }
  return { app, page, dir, data, home, fake, quit, relaunch: async () => { await quit(); return open(dir, { ...o, data, home }) } }
}
export const text = (p: Page) => p.evaluate(() => (window.__cue as any).text() as string)
export const sees = (p: Page, s: string | RegExp, timeout = 10_000) => expect.poll(() => text(p), { timeout }).toMatch(typeof s === 'string' ? new RegExp(s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')) : s)
export async function shell(p: Page, cmd: string, wait?: string | RegExp) { await sees(p, /% ?$/); await p.locator('.term.on, .term').first().locator('textarea').focus(); await p.keyboard.type(cmd); await p.keyboard.press('Enter'); if (wait) await sees(p, wait) }
export const card = (p: Page, state: string) => p.locator(`.card[data-state="${state}"]`)
export async function ask(p: Page, request: string, file = 'notes.txt') { await p.keyboard.press('Meta+k'); await p.locator('.pointing').waitFor(); const r = await p.locator('.item', { hasText: file }).first().boundingBox(); await p.mouse.click(r!.x + 60, r!.y + 10); await p.getByLabel('Request').fill(request); await p.keyboard.press('Enter'); await p.locator('.pointing').waitFor({ state: 'detached' }) }
/** Pids whose command is exactly `cmd`, without looking at environments. */
export const pids = (cmd: string) => execFileSync('/bin/ps', ['-axo', 'pid=,command=']).toString().split('\n').map(l => l.trim()).filter(l => l.replace(/^\d+\s+/, '') === cmd)
export const agentPid = (p: Page) => p.evaluate(() => Number((Object.values((window.__cue as any).get().cards)[0] as any).sessionId.split('-')[1]))
export const alive = (pid: number) => { try { process.kill(pid, 0); return true } catch { return false } }
export const shot = (p: Page, n: string) => { fs.mkdirSync(path.join(APP, 'shots'), { recursive: true }); return p.screenshot({ path: path.join(APP, 'shots', `${n}.png`) }) }

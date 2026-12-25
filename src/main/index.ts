import { app, BrowserWindow, ipcMain, Menu, nativeTheme, Notification, screen, session, systemPreferences, type MenuItemConstructorOptions } from 'electron'
import path from 'node:path'
import { pathToFileURL } from 'node:url'
import { createApi, type Api } from './api'
import { Notifier } from './notify'
import type { NotifyType } from '../shared/types'
import { History } from './history'
import { Manager } from './agents/manager'
import { dataDir, loginEnv, setDataDir } from './paths'
import { stopEverything } from './proc'
import { Projects } from './projects'
import { redact } from './secrets'
import { Store } from './store'
import { Terminals } from './terminals'
import { commandFor, SHORTCUTS } from '../shared/shortcuts'
import type { CueEvents } from '../shared/types'

app.setName('Cue')
if (process.env.CUE_DATA_DIR) app.setPath('userData', process.env.CUE_DATA_DIR)
setDataDir(app.getPath('userData'))
// Cue restores its own tabs and cards. After a crash, macOS would otherwise block the launch with a question about reopening windows.
if (app.isPackaged) systemPreferences.setUserDefault('ApplePersistenceIgnoreState', 'boolean', true)
if (!app.requestSingleInstanceLock()) app.exit()

const page = path.join(__dirname, '../renderer/index.html'), pageUrl = pathToFileURL(page).href
const shellDir = app.isPackaged ? path.join(process.resourcesPath, 'shell') : path.join(app.getAppPath(), 'resources/shell')
let win: BrowserWindow | null = null
const emit = <K extends keyof CueEvents>(name: K, payload: CueEvents[K]) => { if (win && !win.isDestroyed()) win.webContents.send('cue-event', name, payload) }

const store = new Store(dataDir()), manager = new Manager(store)
const projects = new Projects(store, p => emit('project', p))
const terms = new Terminals(shellDir, (id, data) => emit('pty-data', { id, data }), (id, code) => emit('pty-exit', { id, code }))
const api = createApi({ win: () => win, store, manager, projects, history: new History(store), terms, emitClis: c => emit('clis', c) })
manager.on('card', c => emit('card', c)); manager.on('card-removed', c => emit('card-removed', c)); manager.on('log', l => emit('log', l)); manager.on('files-changed', () => void projects.refresh())
const notes = new Notifier({
  settings: () => store.settings(), focused: () => !!win?.isFocused(),
  show: g => { if (!Notification.isSupported()) return; const n = new Notification({ title: g.title, body: g.body, silent: true }); n.on('click', () => { win?.show(); win?.focus(); if (g.cardId) emit('focus-card', { id: g.cardId }) }); n.show() }
})
const TITLES: Partial<Record<NotifyType, string>> = { done: 'An agent finished', failed: 'An agent failed', needs_me: 'An agent needs you', stuck: 'An agent may be stuck', budget: 'An agent used 80% of its budget' }
manager.on('attention', (card, type: NotifyType) => notes.add({ type, title: TITLES[type]!, body: `${card.model.name}: ${card.request}`.slice(0, 200), cardId: card.id }))
manager.on('limits', l => emit('limits', l)); manager.on('limit-note', n => notes.add(n))

// Every message must come from Cue's own page and match its schema.
ipcMain.handle('cue', async (e, method: unknown, args: unknown) => {
  if (e.senderFrame !== win?.webContents.mainFrame || !e.senderFrame?.url.startsWith(pageUrl)) throw new Error('Refused')
  if (typeof method !== 'string' || !Object.hasOwn(api, method)) throw new Error('Unknown request')
  const m = api[method as keyof Api], parsed = m.schema.safeParse(args)
  if (!parsed.success) return { error: 'Cue sent itself a bad request.' }
  try { return { ok: await (m.run as (a: unknown) => unknown)(parsed.data) } } catch (err) { return { error: redact((err as Error).message || 'Something went wrong') } }
})

function menu() {
  const act = (label: string, cmd: string, accelerator?: string): MenuItemConstructorOptions => ({ label, accelerator, click: () => emit('command', { name: cmd }) })
  const by = (c: string, acc: string) => act(SHORTCUTS.find(s => s.command === c)!.label, c, acc)
  Menu.setApplicationMenu(Menu.buildFromTemplate([
    { label: 'Cue', submenu: [{ role: 'about' }, { type: 'separator' }, { role: 'hide' }, { role: 'hideOthers' }, { role: 'unhide' }, { type: 'separator' }, { role: 'quit' }] },
    { label: 'File', submenu: [by('open-project', 'Cmd+O'), { type: 'separator' }, by('new-tab', 'Cmd+T'), by('split-right', 'Cmd+D'), by('split-down', 'Cmd+Shift+D'), by('close-pane', 'Cmd+W')] },
    { label: 'Edit', submenu: [{ role: 'undo' }, { role: 'redo' }, { type: 'separator' }, { role: 'cut' }, { role: 'copy' }, { role: 'paste' }, { role: 'selectAll' }, { type: 'separator' }, by('find', 'Cmd+F')] },
    { label: 'Go', submenu: [by('point', 'Cmd+K'), by('palette', 'Cmd+P'), by('usage', 'Cmd+U'), { type: 'separator' }, by('next-pane', 'Cmd+]'), by('next-tab', 'Cmd+Shift+]'), by('prev-tab', 'Cmd+Shift+[')] },
    { label: 'View', submenu: [by('toggle-sidebar', 'Cmd+B'), by('toggle-cards', 'Cmd+J'), { type: 'separator' }, { role: 'togglefullscreen' }, ...(app.isPackaged ? [] : [{ role: 'toggleDevTools' } as MenuItemConstructorOptions])] },
    { role: 'windowMenu' }, { role: 'help', submenu: [by('shortcuts', 'Cmd+/')] }
  ]))
}
async function createWindow() {
  type Saved = { x?: number; y?: number; width: number; height: number; max?: boolean }
  const s = store.get<Saved>('window', { width: 1440, height: 900 })
  const seen = s.x !== undefined && screen.getAllDisplays().some(d => s.x! < d.bounds.x + d.bounds.width - 100 && s.x! + s.width > d.bounds.x + 100 && s.y! >= d.bounds.y && s.y! < d.bounds.y + d.bounds.height - 60)
  win = new BrowserWindow({
    width: s.width, height: s.height, ...(seen ? { x: s.x, y: s.y } : {}), minWidth: 900, minHeight: 560, backgroundColor: '#00000000', vibrancy: 'under-window', visualEffectState: 'active', titleBarStyle: 'hiddenInset', trafficLightPosition: { x: 16, y: 14 }, show: false,
    webPreferences: { preload: path.join(__dirname, '../preload/index.js'), contextIsolation: true, sandbox: true, nodeIntegration: false, spellcheck: false, backgroundThrottling: false }
  })
  if (s.max) win.maximize()
  const save = () => { if (win && !win.isDestroyed()) store.set('window', { ...win.getNormalBounds(), max: win.isMaximized() }) }
  win.on('close', save); win.on('closed', () => { win = null; terms.killAll() })
  win.once('ready-to-show', () => { if (process.env.CUE_HIDDEN) win?.showInactive(); else win?.show() })
  const wc = win.webContents
  wc.on('will-navigate', e => e.preventDefault()); wc.setWindowOpenHandler(() => ({ action: 'deny' })); wc.on('will-attach-webview', e => e.preventDefault())
  wc.on('before-input-event', (e, i) => { if (i.type !== 'keyDown') return; const c = commandFor(i); if (c) { e.preventDefault(); if (!i.isAutoRepeat) emit('command', { name: c }) } })
  await win.loadFile(page)
}
let quitting = false
app.on('before-quit', e => {
  if (quitting) return
  e.preventDefault(); quitting = true
  const limit = new Promise(r => setTimeout(r, 5000))
  void Promise.race([(async () => { terms.killAll(); projects.close(); await manager.shutdown(); await stopEverything() })(), limit]).finally(() => { if (win && !win.isDestroyed()) win.destroy(); store.close(); app.exit() })
})
for (const s of ['SIGTERM', 'SIGINT', 'SIGHUP'] as const) process.on(s, () => app.quit())
app.on('window-all-closed', () => app.quit())
app.on('second-instance', () => { win?.show(); win?.focus() })
void app.whenReady().then(async () => {
  session.defaultSession.setPermissionRequestHandler((_w, p, cb) => cb(p === 'clipboard-sanitized-write'))
  nativeTheme.themeSource = 'dark'; void loginEnv(); menu(); await manager.restore()
  const last = store.project(store.get('lastProject', '')); if (last) await projects.open(last.path).catch(() => {})
  await createWindow(); void api.detectClis.run(undefined)
})

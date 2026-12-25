import { DatabaseSync } from 'node:sqlite'
import path from 'node:path'
import type { Card, LogLine, Settings, Stats, TabState } from '../shared/types'
import { DEFAULT_SETTINGS } from '../shared/types'
import { redact } from './secrets'

type ProjectRow = { id: string; path: string; name: string; check_command: string | null; dev_command: string | null; demo: number; opened_at: number }

export class Store {
  private db: DatabaseSync
  constructor(dir: string) {
    this.db = new DatabaseSync(path.join(dir, 'cue.sqlite'))
    this.db.exec(`
      PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA foreign_keys = ON;
      CREATE TABLE IF NOT EXISTS projects (id TEXT PRIMARY KEY, path TEXT UNIQUE NOT NULL, name TEXT NOT NULL, check_command TEXT, dev_command TEXT, demo INTEGER NOT NULL DEFAULT 0, opened_at INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS agents (id TEXT PRIMARY KEY, project_id TEXT NOT NULL REFERENCES projects(id) ON DELETE CASCADE, state TEXT NOT NULL, created_at INTEGER NOT NULL, tossed_at INTEGER, card TEXT NOT NULL, internal TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS events (id INTEGER PRIMARY KEY AUTOINCREMENT, agent_id TEXT NOT NULL REFERENCES agents(id) ON DELETE CASCADE, ts INTEGER NOT NULL, kind TEXT NOT NULL, text TEXT NOT NULL);
      CREATE INDEX IF NOT EXISTS events_agent ON events(agent_id, id);
      CREATE TABLE IF NOT EXISTS decisions (id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER NOT NULL, what TEXT NOT NULL, model TEXT NOT NULL, seconds REAL);
      CREATE TABLE IF NOT EXISTS commands (id INTEGER PRIMARY KEY AUTOINCREMENT, command TEXT NOT NULL, cwd TEXT NOT NULL, exit_code INTEGER, started_at INTEGER NOT NULL, ended_at INTEGER, git_commit TEXT, lock_hash TEXT);
      CREATE INDEX IF NOT EXISTS commands_run ON commands(cwd, command, id);
      CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);`)
  }
  close() { this.db.close() }

  get<T>(key: string, fallback: T): T { const r = this.db.prepare('SELECT value FROM settings WHERE key = ?').get(key) as { value: string } | undefined; return r ? JSON.parse(r.value) : fallback }
  set(key: string, v: unknown) { this.db.prepare('INSERT INTO settings VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value').run(key, JSON.stringify(v)) }
  settings(): Settings { const s = this.get<Partial<Settings>>('settings', {}); return { ...DEFAULT_SETTINGS, ...s, notify: { ...DEFAULT_SETTINGS.notify, ...s.notify } } }
  saveSettings(p: Partial<Settings>): Settings { const s = { ...this.settings(), ...p }; this.set('settings', s); return s }
  tabs(project: string) { return this.get<{ tabs: TabState[]; active: string } | null>(`tabs:${project}`, null) }

  projects() { return this.db.prepare('SELECT * FROM projects ORDER BY opened_at DESC').all() as unknown as ProjectRow[] }
  project(id: string) { return this.db.prepare('SELECT * FROM projects WHERE id = ?').get(id) as unknown as ProjectRow | undefined }
  openProject(id: string, p: string, name: string, demo: boolean): ProjectRow {
    this.db.prepare('INSERT INTO projects (id, path, name, demo, opened_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT(path) DO UPDATE SET opened_at = excluded.opened_at').run(id, p, name, demo ? 1 : 0, Date.now())
    return this.db.prepare('SELECT * FROM projects WHERE path = ?').get(p) as unknown as ProjectRow
  }
  setProjectCommands(id: string, check: string | null, dev: string | null) { this.db.prepare('UPDATE projects SET check_command = ?, dev_command = ? WHERE id = ?').run(check, dev, id) }

  saveAgent<T extends object>(card: Card, internal: T, tossedAt: number | null = null) {
    this.db.prepare(`INSERT INTO agents VALUES (?, ?, ?, ?, ?, ?, ?) ON CONFLICT(id) DO UPDATE SET state = excluded.state, tossed_at = excluded.tossed_at, card = excluded.card, internal = excluded.internal`)
      .run(card.id, card.projectId, card.state, card.createdAt, tossedAt, redact(JSON.stringify(card)), JSON.stringify(internal))
  }
  agents<T>(tossed = false): { card: Card; internal: T; tossedAt: number | null }[] {
    return (this.db.prepare(`SELECT card, internal, tossed_at FROM agents WHERE tossed_at IS ${tossed ? 'NOT' : ''} NULL ORDER BY created_at`).all() as { card: string; internal: string; tossed_at: number | null }[])
      .map(r => ({ card: JSON.parse(r.card), internal: JSON.parse(r.internal), tossedAt: r.tossed_at }))
  }
  deleteAgent(id: string) { this.db.prepare('DELETE FROM agents WHERE id = ?').run(id) }

  log(agent: string, kind: LogLine['kind'], text: string): LogLine {
    const ts = Date.now(), t = redact(text)
    const r = this.db.prepare('INSERT INTO events (agent_id, ts, kind, text) VALUES (?, ?, ?, ?)').run(agent, ts, kind, t)
    return { id: Number(r.lastInsertRowid), ts, kind, text: t }
  }
  logs(agent: string): LogLine[] { return this.db.prepare('SELECT id, ts, kind, text FROM events WHERE agent_id = ? ORDER BY id DESC LIMIT 20000').all(agent).reverse() as unknown as LogLine[] }

  decide(what: 'started' | 'kept' | 'tossed' | 'redirected', card: Card) {
    const secs = what !== 'started' && card.doneAt ? (Date.now() - card.doneAt) / 1000 : null
    this.db.prepare('INSERT INTO decisions (ts, what, model, seconds) VALUES (?, ?, ?, ?)').run(Date.now(), what, JSON.stringify(card.model), secs)
  }
  stats(): Stats {
    const rows = this.db.prepare('SELECT what, model, seconds FROM decisions').all() as { what: string; model: string; seconds: number | null }[]
    const n = (w: string) => rows.filter(r => r.what === w).length
    const secs = rows.filter(r => (r.what === 'kept' || r.what === 'tossed') && r.seconds !== null).map(r => r.seconds!).sort((a, b) => a - b)
    const by = new Map<string, Stats['byModel'][number]>()
    for (const r of rows) {
      const model = JSON.parse(r.model), e = by.get(model.name) ?? { model, started: 0, kept: 0, tossed: 0 }
      if (r.what === 'started' || r.what === 'kept' || r.what === 'tossed') e[r.what]++
      by.set(model.name, e)
    }
    return { started: n('started'), kept: n('kept'), tossed: n('tossed'), redirected: n('redirected'), medianSecondsToDecision: secs.length ? secs[Math.floor(secs.length / 2)]! : null, byModel: [...by.values()].sort((a, b) => b.started - a.started) }
  }
  commandStarted(c: { command: string; cwd: string; at: number; commit: string | null; lock: string | null }): number {
    const id = Number(this.db.prepare('INSERT INTO commands (command, cwd, started_at, git_commit, lock_hash) VALUES (?, ?, ?, ?, ?)').run(c.command, c.cwd, c.at, c.commit, c.lock).lastInsertRowid)
    if (id % 200 === 0) this.db.prepare('DELETE FROM commands WHERE id <= ?').run(id - 20_000)
    return id
  }
  commandEnded(id: number, exitCode: number, at: number) { this.db.prepare('UPDATE commands SET exit_code = ?, ended_at = ? WHERE id = ?').run(exitCode, at, id) }
  clear() { this.db.exec('DELETE FROM commands; DELETE FROM events; DELETE FROM agents; DELETE FROM decisions; DELETE FROM projects; DELETE FROM settings; VACUUM') }
}

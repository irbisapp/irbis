import type { Tracked } from '../../proc'
import { jsonLines } from './lines'

/** Minimal JSON-RPC over stdio, shared by Codex and the ACP agents. */
export class Rpc {
  private id = 0
  private waiting = new Map<number, { ok: (v: any) => void; no: (e: Error) => void }>()
  stderr = ''
  constructor(readonly run: Tracked, private o: { notify: (method: string, p: any) => void; request: (id: number | string, method: string, p: any) => void; closed: (text: string, code: number | null) => void }) {
    const end = (text: string, code: number | null) => { for (const w of this.waiting.values()) w.no(new Error(text || 'The agent closed')); this.waiting.clear(); o.closed(text, code) }
    run.child.on('error', e => end(e.message, null)); run.child.on('exit', c => end(this.stderr, c))
    run.child.stdin?.on('error', () => { /* reported through exit */ })
    run.child.stderr?.on('data', d => { this.stderr = (this.stderr + d).slice(-8000) })
    jsonLines(run.child.stdout!, m => {
      if (m.method && m.id !== undefined) return o.request(m.id, m.method, m.params)
      if (m.method) return o.notify(m.method, m.params)
      const w = this.waiting.get(m.id); if (!w) return
      this.waiting.delete(m.id)
      if (m.error) w.no(new Error(m.error.message ?? JSON.stringify(m.error))); else w.ok(m.result)
    }, l => { this.stderr = (this.stderr + l + '\n').slice(-8000) })
  }
  private write(m: object) { if (this.run.child.stdin?.writable) this.run.child.stdin.write(JSON.stringify({ jsonrpc: '2.0', ...m }) + '\n') }
  call<T = any>(method: string, params: unknown): Promise<T> { const id = ++this.id; return new Promise((ok, no) => { this.waiting.set(id, { ok, no }); this.write({ id, method, params }) }) }
  notify(method: string, params?: unknown) { this.write({ method, params }) }
  reply(id: number | string, result: unknown) { this.write({ id, result }) }
  refuse(id: number | string, message: string) { this.write({ id, error: { code: -32601, message } }) }
}

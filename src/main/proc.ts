import crypto from 'node:crypto'
import { spawn, type ChildProcess, type SpawnOptions } from 'node:child_process'
import { execFile } from 'node:child_process'

interface Row { pid: number; ppid: number; pgid: number; start: string }
const table = () => new Promise<Row[]>(res => execFile('/bin/ps', ['-axo', 'pid=,ppid=,pgid=,lstart='], { maxBuffer: 1 << 24, env: { LC_ALL: 'C' } }, (_e, out) =>
  res((out ?? '').split('\n').flatMap(l => { const m = l.match(/^\s*(\d+)\s+(\d+)\s+(\d+)\s+(.+?)\s*$/); return m ? [{ pid: +m[1]!, ppid: +m[2]!, pgid: +m[3]!, start: m[4]! }] : [] }))))
/** Finds processes that still carry Cue's marker, even after they detached from their parent. */
const marked = (mark: string) => new Promise<number[]>(res => execFile('/bin/ps', ['-axEwwo', 'pid=,command='], { maxBuffer: 1 << 26, env: { LC_ALL: 'C' } }, (_e, out) =>
  res((out ?? '').split('\n').filter(l => l.includes(mark)).map(l => parseInt(l, 10)).filter(p => p && p !== process.pid))))

const live = new Set<Tracked>()

/** A child process whose whole family can be stopped, including grandchildren that detached. */
export class Tracked {
  readonly child: ChildProcess
  readonly mark: string
  private family = new Map<number, string>()
  private timer: NodeJS.Timeout
  exited = false
  constructor(cmd: string, args: string[], o: SpawnOptions, readonly owner: string) {
    // Unique per run. A card's next run must survive the cleanup of its last one.
    const tag = `${owner}:${crypto.randomBytes(5).toString('hex')}`
    this.mark = `CUE_OWNER=${tag}`
    this.child = spawn(cmd, args, { ...o, env: { ...o.env, CUE_OWNER: tag }, detached: true })
    live.add(this)
    this.timer = setInterval(() => void this.scan(), 1000); this.timer.unref()
    this.child.on('error', () => this.over()); this.child.on('exit', () => this.over())
  }
  get pid() { return this.child.pid }
  private over() { this.exited = true; clearInterval(this.timer) }
  private async scan() {
    if (!this.pid) return
    const rows = await table(), known = new Set([this.pid, ...this.family.keys()])
    for (let grew = true; grew;) { grew = false; for (const r of rows) if (!known.has(r.pid) && (known.has(r.ppid) || r.pgid === this.pid)) { known.add(r.pid); grew = true } }
    for (const r of rows) if (known.has(r.pid)) this.family.set(r.pid, r.start)
  }
  /** Ends every process this one started. Resolves once they are gone. */
  async stop(): Promise<void> {
    if (!this.pid) { live.delete(this); return }
    await this.scan()
    await killAll(this.family, this.pid, this.mark)
    live.delete(this)
  }
  /** Call after a normal exit, so background leftovers do not outlive the work. */
  reap() { return this.stop() }
}

async function killAll(family: Map<number, string>, pgid: number | null, mark: string) {
  const targets = async () => {
    const rows = await table(), byPid = new Map(rows.map(r => [r.pid, r]))
    const out = new Set<number>(await marked(mark))
    for (const [pid, start] of family) if (byPid.get(pid)?.start === start) out.add(pid) // same start time, so not a recycled pid
    if (pgid) for (const r of rows) if (r.pgid === pgid) out.add(r.pid)
    for (let grew = true; grew;) { grew = false; for (const r of rows) if (!out.has(r.pid) && (out.has(r.ppid) || (out.has(r.pgid) && r.pgid !== r.pid))) { out.add(r.pid); family.set(r.pid, r.start); grew = true } }
    out.delete(process.pid)
    return [...out].filter(p => byPid.has(p))
  }
  const send = (pids: number[], s: NodeJS.Signals) => pids.forEach(p => { try { process.kill(p, s) } catch { /* already gone */ } })
  // Freeze first. Otherwise a process started between listing and killing would get away.
  let t = await targets(); const frozen = new Set<number>()
  for (let i = 0; i < 8; i++) { const fresh = t.filter(p => !frozen.has(p)); if (!fresh.length) break; send(fresh, 'SIGSTOP'); fresh.forEach(p => frozen.add(p)); t = await targets() }
  send(t, 'SIGTERM'); send(t, 'SIGCONT')
  for (let i = 0; i < 40 && t.length; i++) { await new Promise(r => setTimeout(r, 50)); t = await targets(); if (i === 12) send(t, 'SIGKILL') }
}
export const stopEverything = () => Promise.all([...live].map(t => t.stop()))
/** After a crash of Cue itself: end whatever an earlier run left behind. */
export const killOwner = (owner: string) => killAll(new Map(), null, `CUE_OWNER=${owner}:`)

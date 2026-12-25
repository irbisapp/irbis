import { spawn } from 'node:child_process'

export interface ExecResult { code: number; stdout: Buffer; stderr: string }
export interface ExecOptions { cwd: string; env?: NodeJS.ProcessEnv; input?: string | Buffer; timeout?: number }

export function exec(cmd: string, args: string[], o: ExecOptions): Promise<ExecResult> {
  return new Promise((resolve, reject) => {
    const p = spawn(cmd, args, { cwd: o.cwd, env: o.env ?? process.env, stdio: ['pipe', 'pipe', 'pipe'] })
    const out: Buffer[] = [], err: Buffer[] = []
    const timer = o.timeout ? setTimeout(() => p.kill('SIGKILL'), o.timeout) : undefined
    p.stdout.on('data', d => out.push(d)); p.stderr.on('data', d => err.push(d))
    p.on('error', e => { clearTimeout(timer); reject(e) })
    p.on('close', code => { clearTimeout(timer); resolve({ code: code ?? -1, stdout: Buffer.concat(out), stderr: Buffer.concat(err).toString() }) })
    p.stdin.on('error', () => { /* the command closed its input early */ })
    p.stdin.end(o.input ?? '')
  })
}

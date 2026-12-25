import type { ModelInfo, TaskKind } from './types'

// ---- plan limits --------------------------------------------------------------------------------
export interface LimitWindow { /** 0 to 1. Missing when the CLI did not say. */ used?: number; resetsAt?: number; reached: boolean }
export interface Limits { at: number; five?: LimitWindow; week?: LimitWindow }
export type Tone = 'ok' | 'warn' | 'high' | 'reached'
export interface MeterRow { key: 'five' | 'week'; label: string; used?: number; resetsAt?: number; tone: Tone; /** The reset time has passed, so the last number no longer holds. */ over: boolean }
export const STALE_AFTER = 30 * 60_000

const num = (x: unknown) => typeof x === 'number' && Number.isFinite(x) && x >= 0 ? x : undefined
/** Reads a rate_limit_event. It is undocumented, so every field is optional and nothing is filled in. */
export function parseLimits(info: any, at: number, prev?: Limits | null): Limits | null {
  const read = (w: any, name: string): LimitWindow | undefined => {
    const used = num(w?.utilization), secs = num(w?.resetsAt), hit = info?.status === 'rejected' && info?.rateLimitType === name
    if (used === undefined && w?.status !== 'rejected' && !hit) return undefined
    const resetsAt = secs ?? (hit ? num(info.resetsAt) : undefined)
    return { ...(used !== undefined ? { used } : {}), ...(resetsAt ? { resetsAt: resetsAt * 1000 } : {}), reached: hit || w?.status === 'rejected' || (used ?? 0) >= 1 }
  }
  const u = info?.unifiedWindows, five = read(u?.five_hour, 'five_hour'), week = read(u?.seven_day, 'seven_day')
  if (!five && !week) return prev ?? null
  return { at, ...(five ?? prev?.five ? { five: five ?? prev!.five } : {}), ...(week ?? prev?.week ? { week: week ?? prev!.week } : {}) }
}
const tone = (w: LimitWindow): Tone => w.reached ? 'reached' : (w.used ?? 0) >= .9 ? 'high' : (w.used ?? 0) >= .75 ? 'warn' : 'ok'
export function meter(l: Limits | null | undefined, now: number): { rows: MeterRow[]; stale: boolean; worst: MeterRow | null } {
  const rows: MeterRow[] = []
  for (const [key, label] of [['five', '5h'], ['week', 'Week']] as const) {
    const w = l?.[key]; if (!w) continue
    const over = !!w.resetsAt && w.resetsAt <= now
    rows.push({ key, label, resetsAt: w.resetsAt, over, ...(over ? { tone: 'ok' as const } : { used: w.used, tone: tone(w) }) })
  }
  const rank: Record<Tone, number> = { ok: 0, warn: 1, high: 2, reached: 3 }
  const worst = rows.filter(r => !r.over).sort((a, b) => rank[b.tone] - rank[a.tone] || (b.used ?? 0) - (a.used ?? 0) || (b.resetsAt ?? 0) - (a.resetsAt ?? 0))[0] ?? null
  return { rows, stale: !!l && now - l.at > STALE_AFTER, worst }
}
/** Lines crossed since the last reading, so each is announced once. */
export function crossed(prev: Limits | null, next: Limits): { key: 'five' | 'week'; at: 75 | 90 }[] {
  const out: { key: 'five' | 'week'; at: 75 | 90 }[] = []
  for (const key of ['five', 'week'] as const) {
    const a = prev?.[key], b = next[key], before = a && a.resetsAt === b?.resetsAt ? a.reached ? 1 : a.used ?? 0 : 0, after = b ? b.reached ? 1 : b.used ?? 0 : 0
    if (after >= .9 && before < .9) out.push({ key, at: 90 }); else if (after >= .75 && before < .75) out.push({ key, at: 75 })
  }
  return out
}
export interface Hold { why: 'near' | 'reached'; label: string; used?: number; resetsAt?: number }
/** Whether a new Claude agent should wait. Near a limit, one at a time is fine. */
export function holdFor(l: Limits | null, now: number, others: number): Hold | null {
  const w = meter(l, now).worst; if (!w) return null
  const h = { label: w.label, used: w.used, resetsAt: w.resetsAt }
  return w.tone === 'reached' ? { why: 'reached', ...h } : w.tone === 'high' && others > 0 ? { why: 'near', ...h } : null
}

// ---- task budgets -------------------------------------------------------------------------------
export const BUDGETS = [250_000, 500_000, 1_000_000, 2_000_000, 5_000_000, 0]
export const budgetName = (n: number) => n === 0 ? 'No limit' : n >= 1_000_000 ? `${+(n / 1_000_000).toFixed(1)}M` : `${Math.round(n / 1000)}k`
/** Saver mode uses 40% of the normal budget. */
export const budgetFor = (normal: number, saver: boolean) => saver ? Math.round((normal || 1_000_000) * .4) : normal
export const budgetStep = (used: number, budget: number): 'ok' | 'near' | 'over' => !budget ? 'ok' : used >= budget ? 'over' : used >= budget * .8 ? 'near' : 'ok'
export const contextFull = (used?: number, size?: number) => used && size ? used / size : null
export const agentCap = (limit: number, saver: boolean) => saver ? Math.min(2, limit) : limit

// ---- going in circles ---------------------------------------------------------------------------
export interface Step { kind: 'command' | 'edit' | 'other'; key: string; label: string; failed: boolean }
export class Loop {
  private fails = new Map<string, number>(); private edits = new Map<string, number>()
  /** Returns a plain reason once the agent repeats itself three times. */
  see(s: Step): string | null {
    if (s.kind === 'command') {
      if (!s.failed) { this.fails.delete(s.key); return null }
      const n = (this.fails.get(s.key) ?? 0) + 1; this.fails.set(s.key, n)
      return n >= 3 ? `It ran the same command ${n} times and it failed each time: ${s.label}` : null
    }
    if (s.kind === 'edit') { const n = (this.edits.get(s.key) ?? 0) + 1; this.edits.set(s.key, n); return n >= 3 ? `It made the same edit ${n} times: ${s.label}` : null }
    return null
  }
}

// ---- saver mode ---------------------------------------------------------------------------------
/** Questions and small wording changes do not need the largest model. */
export const isSimple = (text: string, kind: TaskKind) => text.length <= 200 && (kind === 'explain' || /\b(rename|typo|spelling|comment|wording|reformat|format|sort the imports)\b/i.test(text))
/** The CLIs do not report prices, so this goes by the names makers give their lighter models. */
export const lighter = (all: ModelInfo[], now?: ModelInfo) => now ? all.find(m => m.adapter === now.adapter && m.maker === now.maker && /\b(haiku|mini|flash|lite|nano)\b/i.test(m.name.replace(/-/g, ' '))) : undefined

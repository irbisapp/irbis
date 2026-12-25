/** Proof: did the pointed-at error happen, and is it gone? Pure, so the rules are easy to test and to port. */
export interface RunFacts { exitCode: number; output: string; ms: number; timedOut?: boolean }
export type ProofState = 'waiting' | 'before' | 'reproduced' | 'not-reproduced' | 'after' | 'fixed' | 'partly' | 'broken' | 'unproven'
export interface Proof {
  state: ProofState
  command: string
  /** Folder it ran in, relative to the repository */
  folder: string
  /** What the terminal showed: exit code there, and how the error is recognized later */
  seen: { exitCode: number; title: string; test?: string; file?: string }
  before?: RunFacts
  after?: RunFacts
  note?: string
  /** Set when Cue had to ask, and was told yes */
  approved?: boolean
  /** Why Cue asked */
  risk?: string
}

const flat = (s: string) => s.replace(/\x1b\[[0-?]*[ -/]*[@-~]/g, '').replace(/0x[0-9a-f]+/gi, '0x').replace(/(?:file:\/\/)?(?:\/[^\s/:()'"]+)+\//g, '').replace(/\d+(\.\d+)?/g, '#').replace(/\s+/g, ' ').trim()
const FAIL_MARK = /^\s*(?:✖|×|●|not ok \d+|FAIL(?:ED)?\b|❯ FAIL|ERROR\b|_{3,} )/

/** True when this output still shows the error that was pointed at. Line numbers, folders and timings may differ. */
export function stillThere(seen: Proof['seen'], output: string): boolean {
  const lines = output.split('\n')
  if (seen.test) { const name = flat(seen.test); return lines.some(l => FAIL_MARK.test(l) && flat(l).includes(name)) }
  const title = flat(seen.title); if (!title) return false
  const base = seen.file?.split('/').pop()
  if (/^TS#/.test(title) && base) return lines.some(l => l.includes(base) && flat(l).includes(title))
  return lines.some(l => flat(l).includes(title)) || flat(output).includes(title)
}
export function judgeBefore(seen: Proof['seen'], r: RunFacts): { state: 'reproduced' | 'not-reproduced'; note?: string } {
  if (stillThere(seen, r.output)) return { state: 'reproduced' }
  if (r.timedOut) return { state: 'not-reproduced', note: 'It ran too long without showing this error' }
  return { state: 'not-reproduced', note: r.exitCode ? 'It failed in a different way in the agent\'s copy' : 'The command passed in the agent\'s copy, before any edits' }
}
/** Fixed needs both: the command passes, and the original error is gone. */
export function judgeAfter(seen: Proof['seen'], before: RunFacts, r: RunFacts): { state: 'fixed' | 'partly' | 'broken' | 'unproven'; note?: string } {
  const there = stillThere(seen, r.output)
  if (!there && r.timedOut) return { state: 'unproven', note: 'The rerun took too long, so Cue cannot tell' }
  if (!there) return r.exitCode === 0 ? { state: 'fixed' } : { state: 'partly', note: 'This error is gone, but the command still fails' }
  return r.exitCode === 0 && before.exitCode !== 0 ? { state: 'partly', note: 'The command passes now, but still prints this error' } : { state: 'broken', note: 'The same error is still there' }
}

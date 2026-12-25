import type { AdapterId, CliStatus, Failure, Question, Usage } from '../../../shared/types'

export interface RunOptions {
  owner: string
  cwd: string
  prompt: string
  /** Model id as the CLI knows it */
  model: string
  readOnly: boolean
  resume?: string
  images?: string[]
  env: NodeJS.ProcessEnv
}
export type Decision = 'allow' | 'deny'

export type AgentEvent =
  | { type: 'session'; id: string }
  | { type: 'model'; id: string }
  | { type: 'action'; text: string }
  | { type: 'text'; text: string }
  | { type: 'log'; kind: 'tool' | 'output' | 'info' | 'error'; text: string }
  | { type: 'usage'; usage: Usage }
  | { type: 'permission'; id: string; command: string; reason?: string }
  | { type: 'question'; id: string; questions: Question[] }
  | { type: 'done'; summary: string }
  | { type: 'failed'; failure: Failure }

export interface AgentRun {
  decide(id: string, d: Decision, note?: string): void
  answer?(id: string, answers: Record<string, string>): void
  stop(): Promise<void>
}
/** Adding another CLI means adding one file that exports this, and listing it in index.ts. */
export interface AgentAdapter {
  id: AdapterId
  name: string
  canResume: boolean
  canAskPermission: boolean
  /** Known gaps, shown in Settings and the README */
  limits: string[]
  detect(): Promise<CliStatus>
  start(o: RunOptions, on: (e: AgentEvent) => void): AgentRun
}

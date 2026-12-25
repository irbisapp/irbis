import type { Hold, Limits } from './guard'
import type { Proof } from './proof'

export type Maker = 'claude' | 'openai' | 'gemini' | 'deepseek' | 'minimax' | 'other'
export type AdapterId = 'claude' | 'codex' | 'gemini' | 'opencode' | 'fake'
export type TaskKind = 'fix' | 'build' | 'test' | 'explain'
export type CardState = 'queued' | 'working' | 'needs_me' | 'done' | 'failed' | 'kept'

export interface ModelInfo {
  /** adapter:model, unique across CLIs */
  key: string
  adapter: AdapterId
  id: string
  name: string
  maker: Maker
  /** "OpenCode" when the tool is not the model's maker */
  via?: string
  billing: 'subscription' | 'per-use' | 'free' | 'unknown'
}

export interface CliStatus {
  id: AdapterId
  name: string
  installed: boolean
  version?: string
  signedIn: boolean
  /** How to fix what is missing, in plain words */
  hint?: string
  /** Command the user can run in the terminal to fix it */
  fixCommand?: string
  models: ModelInfo[]
  limits: string[]
}

export type ContextItem =
  | { type: 'error'; label: string; text: string; file?: string; line?: number; command?: string; /** Folder the command ran in */ cwd?: string; exitCode?: number; title?: string; test?: string; tail: string; /** Whole output on its way in. Saved to logFile, then dropped. */ log?: string; logFile?: string }
  | { type: 'text'; label: string; text: string; command?: string }
  | { type: 'path'; label: string; path: string; dir: boolean }
  | { type: 'test'; label: string; name: string; file: string; result?: TestResult; output?: string }
  | { type: 'diff'; label: string; file: string; start: number; end: number; lines: string; cardId?: string }
  | { type: 'element'; label: string; selector: string; text: string; html: string; url: string; screenshot?: string }
  | { type: 'console'; label: string; text: string; url: string }
  | { type: 'card'; label: string; cardId: string; request?: string; summary?: string; diff?: string }

export interface FileChange {
  path: string
  oldPath?: string
  status: 'added' | 'modified' | 'deleted' | 'renamed'
  additions: number
  deletions: number
  binary: boolean
}

export interface CheckResult {
  status: 'running' | 'passed' | 'failed' | 'none'
  command?: string
  exitCode?: number
  output?: string
  /** true when only the tests related to the change were run */
  related?: boolean
  /** set when the same command also fails without the agent's change */
  failedBefore?: boolean
  warnings: string[]
  note?: string
}

export interface Question { question: string; options: { label: string; description?: string }[]; multi: boolean }

export type PendingRequest =
  | { id: string; type: 'permission'; command: string; reason?: string; risk?: string; canAlwaysAllow: boolean }
  | { id: string; type: 'rerun'; command: string; risk: string }
  | { id: string; type: 'question'; questions: Question[] }
  | { id: string; type: 'pause'; why: 'budget' | 'stuck'; message: string }

export interface Usage { inputTokens?: number; outputTokens?: number; costUsd?: number; /** What the model is holding right now */ contextTokens?: number; contextWindow?: number }

export type FailureKind = 'crash' | 'auth' | 'limit' | 'network' | 'interrupted' | 'stopped' | 'git'
export interface Failure { kind: FailureKind; message: string; output?: string }

export interface Card {
  id: string
  projectId: string
  compareId?: string
  state: CardState
  kind: TaskKind
  request: string
  items: ContextItem[]
  model: ModelInfo
  /** Model the CLI reported. Until then the card says the requested one. */
  reported: boolean
  action?: string
  files: FileChange[]
  overlaps: { file: string; cardIds: string[] }[]
  leftOut: { path: string; why: 'secret' | 'large' | 'nested repo' }[]
  notices: string[]
  summary?: string
  answer?: string
  usage?: Usage
  checks: CheckResult
  /** The pointed-at command, rerun before and after the change */
  proof?: Proof
  pending?: PendingRequest
  failure?: Failure
  conflicts?: string[]
  queuePosition?: number
  /** Why it waits, when that is a plan limit */
  hold?: Hold
  /** Tokens this task may use. 0 means no limit. */
  budget?: number
  budgetNear?: boolean
  sessionId?: string
  canResume: boolean
  canAskPermission: boolean
  port?: number
  createdAt: number
  startedAt?: number
  doneAt?: number
  decidedAt?: number
  redirects: string[]
}

export interface LogLine { id: number; ts: number; kind: 'info' | 'text' | 'tool' | 'output' | 'error' | 'you'; text: string }

export type TestStatus = 'passed' | 'failed' | 'skipped'
export interface TestResult { status: TestStatus; output?: string; at: number }
export interface TestCase { id: string; name: string; file: string; line: number; result?: TestResult }

export interface GitInfo {
  isRepo: boolean
  root?: string
  branch?: string
  detached: boolean
  hasCommits: boolean
  operation?: 'merge' | 'rebase' | 'cherry-pick' | 'revert'
  submodules: boolean
  status: { path: string; code: string }[]
}

export interface Project {
  id: string
  path: string
  name: string
  checkCommand: string | null
  devCommand: string | null
  detectedCheck: string | null
  detectedDev: string | null
  git: GitInfo
  demo: boolean
}

export interface FileEntry { path: string; name: string; dir: boolean }

export type NotifyType = 'done' | 'failed' | 'needs_me' | 'stuck' | 'budget' | 'limit75' | 'limit90' | 'reset'
export interface Settings {
  agentLimit: number
  defaultModel: string | null
  fontSize: number
  notifications: boolean
  notify: Record<NotifyType, boolean>
  taskBudget: number
  saver: boolean
  /** Reset time of the limit the Saver offer was last answered for */
  saverAnswered: number
  cuePrompt: boolean
  promptOffered: boolean
  firstRunDone: boolean
  sidebar: boolean
  cards: boolean
  cardsWidth: number
  /** Percent of the desktop that shows through the window */
  seeThrough: number
}
export const DEFAULT_SETTINGS: Settings = {
  agentLimit: 4, defaultModel: null, fontSize: 13, notifications: true, notify: { done: true, failed: true, needs_me: true, stuck: true, budget: true, limit75: true, limit90: true, reset: true }, taskBudget: 2_000_000, saver: false, saverAnswered: 0, cuePrompt: false, promptOffered: false,
  firstRunDone: false, sidebar: true, cards: true, cardsWidth: 360, seeThrough: 65
}

export interface SplitTask { request: string; kind: TaskKind }
export interface Stats {
  started: number; kept: number; tossed: number; redirected: number; medianSecondsToDecision: number | null
  byModel: { model: ModelInfo; started: number; kept: number; tossed: number }[]
}
export interface TossedInfo { id: string; request: string; model: ModelInfo; tossedAt: number; files: number }

export type KeepResult = { ok: true } | { ok: false; conflicts: string[]; message: string }

/** Layout of terminal tabs, saved for relaunch. */
export type PaneNode = { type: 'term'; id: string; cwd?: string } | { type: 'split'; dir: 'row' | 'col'; a: PaneNode; b: PaneNode; ratio: number }
export interface TabState { id: string; root: PaneNode; title: string }

export interface CueEvents {
  card: Card
  'card-removed': { id: string }
  log: { cardId: string; lines: LogLine[] }
  'pty-data': { id: string; data: string }
  'pty-exit': { id: string; code: number }
  'server-url': { termId: string; url: string }
  project: Project | null
  tests: TestCase[]
  command: { name: string }
  'focus-card': { id: string }
  'preview-open': { url: string; cardId?: string }
  'console-error': { text: string; url: string }
  clis: CliStatus[]
  limits: Limits | null
  toast: { text: string; tone: 'info' | 'error' }
}

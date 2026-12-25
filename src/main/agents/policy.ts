/** Decides what an agent's command request means before the user ever sees it. */
export interface Verdict { action: 'block' | 'ask'; reason?: string; risk?: string; canAlwaysAllow: boolean }

/** Splits shell text into simple commands. Quoted text stays together; $(...), backticks and `sh -c` are opened up. */
export function simpleCommands(cmd: string): string[][] {
  const out: string[][] = []; let words: string[] = [], cur = '', has = false, q: '"' | "'" | null = null
  const nested: string[] = []
  const word = () => { if (has) words.push(cur); cur = ''; has = false }
  const end = () => { word(); if (words.length) out.push(words); words = [] }
  for (let i = 0; i < cmd.length; i++) {
    const c = cmd[i]!
    if (q !== "'" && (cmd.startsWith('$(', i) || c === '`')) {
      let j: number
      if (c === '`') { j = cmd.indexOf('`', i + 1); if (j < 0) j = cmd.length; nested.push(cmd.slice(i + 1, j)) }
      else { let d = 1; j = i + 2; while (j < cmd.length && d) { if (cmd[j] === '(') d++; else if (cmd[j] === ')') d--; j++ } j--; nested.push(cmd.slice(i + 2, j)) }
      cur += '$'; has = true; i = j; continue
    }
    if (q) { if (c === q) q = null; else if (c === '\\' && q === '"') cur += cmd[++i] ?? ''; else cur += c; continue }
    if (c === '"' || c === "'") { q = c; has = true; continue }
    if (c === '\\') { if (cmd[i + 1] !== '\n') { cur += cmd[i + 1] ?? ''; has = true } i++; continue }
    if (/[;&|\n(){}]/.test(c)) { end(); continue }
    if (/\s/.test(c)) { word(); continue }
    cur += c; has = true
  }
  end()
  for (const n of nested) out.push(...simpleCommands(n))
  const more: string[][] = []
  for (const w of out) {
    const s = strip(w)
    if (/^(ba|z|da|k)?sh$/.test(base(s[0])) || s[0] === 'eval') {
      const k = s[0] === 'eval' ? 0 : s.findIndex((x, n) => n > 0 && /^-\w*c\w*$/.test(x))
      if (k >= 0 && s[k + 1]) more.push(...simpleCommands(s[0] === 'eval' ? s.slice(1).join(' ') : s[k + 1]!))
    }
    if (base(s[0]) === 'xargs') { const n = s.findIndex((x, i) => i > 0 && !x.startsWith('-')); if (n > 0) more.push(s.slice(n)) }
    if (base(s[0]) === 'find') { const n = s.findIndex(x => /^-(exec|execdir|ok)$/.test(x)); if (n > 0) more.push(s.slice(n + 1)) }
  }
  return [...out, ...more]
}
const base = (s = '') => s.split('/').pop()!
/** Drops leading VAR=x, env, sudo, time and similar wrappers. */
export function strip(w: string[]): string[] {
  let i = 0
  for (;;) {
    const s = w[i]; if (s === undefined) return []
    if (/^[A-Za-z_]\w*=/.test(s)) { i++; continue }
    if (/^(env|sudo|command|builtin|exec|time|nohup|nice|caffeinate|then|do|else|!)$/.test(base(s))) { i++; while (w[i]?.startsWith('-')) i++; continue }
    return w.slice(i)
  }
}
/** git subcommand after global options such as -C dir or -c a=b */
function gitSub(w: string[]): string[] {
  let i = 1
  while (i < w.length && w[i]!.startsWith('-')) i += /^(-C|-c|--git-dir|--work-tree|--namespace|--exec-path|--config-env)$/.test(w[i]!) ? 2 : 1
  return w.slice(i)
}

const INSTALL: [RegExp, RegExp | null][] = [
  [/^(npm|pnpm|yarn|bun)$/, /^(i|install|add|ci|update|upgrade|up|dlx|create|init|link|exec|x)$/], [/^(npx|bunx|pnpx|uvx|pipx)$/, null],
  [/^pip3?(\.\d+)?$/, /^(install|download)$/], [/^uv$/, /^(add|sync|pip|tool|run|lock)$/], [/^(poetry|pdm|pipenv|conda|mamba)$/, /^(install|add|update|create|sync|lock)$/],
  [/^(brew|port|apt|apt-get|gem|bundle|composer|pod|mas)$/, /^(install|update|upgrade|add|require|tap|reinstall)$/], [/^cargo$/, /^(install|add|update|fetch|publish)$/],
  [/^go$/, /^(get|install|mod)$/], [/^deno$/, /^(install|add)$/]
]
const NETWORK = /^(curl|wget|ssh|scp|sftp|rsync|ftp|nc|ncat|telnet|gh|glab|aws|gcloud|az|vercel|netlify|fly|flyctl|heroku|kubectl|docker|terraform|supabase|firebase|wrangler)$/

export function judge(command: string, worktree: string): Verdict {
  const cmds = simpleCommands(command).map(strip).filter(w => w.length)
  const risks = new Set<string>()
  for (const w of cmds) {
    const prog = base(w[0]), a = w.slice(1)
    if (prog === 'git') {
      const sub = gitSub(w), s = sub[0] ?? ''
      if (/^(push|send-pack|http-push)$/.test(s) || (s === 'subtree' && sub.includes('push')) || (s === 'svn' && sub.includes('dcommit')) || (s === 'lfs' && sub.includes('push')))
        return { action: 'block', reason: 'Cue never lets an agent run git push.', canAlwaysAllow: false }
      // An alias or -c alias.x= could hide a push.
      if (w.some(x => /^alias\./.test(x))) return { action: 'block', reason: 'Git aliases can hide a push, so Cue blocks them.', canAlwaysAllow: false }
      if (/^(fetch|pull|clone|remote|ls-remote|submodule)$/.test(s)) risks.add('Touches a remote')
      if (/^(stash|branch|tag|update-ref|reflog|gc|prune|worktree|config|symbolic-ref|filter-branch|replace|notes)$/.test(s)) risks.add('Changes your real repository, not only the worktree')
      continue
    }
    if (INSTALL.some(([p, s]) => p.test(prog) && (!s || a.some(x => s.test(x)) || (/^(yarn|bun|pnpm)$/.test(prog) && !a.length)))) risks.add('Network install')
    if (/^python/.test(prog) && a[0] === '-m' && /^(pip|ensurepip)$/.test(a[1] ?? '')) risks.add('Network install')
    if (NETWORK.test(prog)) risks.add('Uses the network')
    if (/^(rm|rmdir|unlink|shred|trash|mv)$/.test(prog) && a.some(x => !x.startsWith('-') && outside(x, worktree))) risks.add('Deletes or moves files outside the worktree')
    if (/^(sudo|su|doas|osascript|launchctl|defaults|killall|pkill|kill|chown|diskutil)$/.test(prog)) risks.add('Affects your whole Mac')
  }
  if (/(^|\s)sudo\s/.test(command)) risks.add('Affects your whole Mac')
  if (/>{1,2}\s*["']?(\/(?!dev\/null)|~|\$HOME|\.\.\/)/.test(command) && !command.includes(`>${worktree}`) && !command.includes(`> ${worktree}`)) risks.add('Writes outside the worktree')
  const risk = [...risks].join('. ') || undefined
  return { action: 'ask', risk, canAlwaysAllow: !risk }
}
function outside(p: string, worktree: string): boolean {
  if (/^[~$]/.test(p)) return true
  if (p.startsWith('/')) return p !== worktree && !p.startsWith(worktree + '/') || p.includes('/../')
  return p.split('/').includes('..')
}
/** What "Allow for this agent" remembers: the same program and subcommand, never a risky one. */
export function allowKey(command: string): string {
  return simpleCommands(command).map(strip).filter(w => w.length && w[0] !== 'cd').map(w => w.slice(0, 2).join(' ')).sort().join(' && ')
}
/** Makes git itself refuse to push, whatever command line gets there. Tested with real git. */
export const NO_PUSH_ENV = { GIT_CONFIG_COUNT: '1', GIT_CONFIG_KEY_0: 'url.cue-push-blocked://.pushInsteadOf', GIT_CONFIG_VALUE_0: '' }

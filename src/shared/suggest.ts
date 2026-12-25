import type { ContextItem, TaskKind } from './types'

/** Three suggested actions by simple rules, so they appear instantly. */
export function suggest(items: ContextItem[]): string[] {
  const f = items[0]
  if (!f) return []
  if (items.length > 1) {
    if (items.every(i => i.type === 'error' || i.type === 'console')) return ['Fix all of these', 'Find the shared cause and fix it', 'Explain how these are related']
    return ['Fix the problem these show', 'Make these consistent', 'Explain how these are related']
  }
  switch (f.type) {
    case 'error': return ['Fix this error', 'Fix it and add a test', 'Explain why this happens']
    case 'console': return ['Fix this console error', 'Fix it and add a test', 'Explain why this happens']
    case 'test': return f.result?.status === 'failed'
      ? ['Fix the code so this test passes', 'Explain why this test fails', 'Check whether this test is right']
      : ['Add missing edge cases', 'Make this test clearer', 'Explain what this covers']
    case 'path': return f.dir ? ['Add tests for this folder', 'Find bugs in this folder', 'Explain how this folder works']
      : /\.(test|spec)\.|(^|\/)test_/.test(f.path) ? ['Add missing edge cases', 'Make these tests clearer', 'Explain what this covers']
        : /\.(md|txt)$/.test(f.path) ? ['Update this to match the code', 'Make this shorter', 'Explain this file']
          : ['Add tests for this file', 'Find and fix bugs here', 'Explain this file']
    case 'diff': return ['Fix the problem in these lines', 'Simplify these lines', 'Explain this change']
    case 'element': return ['Fix how this looks', 'Make this work on a phone', 'Explain where this comes from']
    case 'card': return ['Build on this result', 'Review this change for bugs', 'Explain this change']
    case 'text': return ['Fix what this shows', 'Turn this into a test', 'Explain this']
  }
}

export function kindOf(request: string): TaskKind {
  const r = request.trim().toLowerCase()
  if (/^(please )?(explain|why|what|how (does|do|is|are)|describe|tell me|summari[sz]e|check whether)\b/.test(r)) return 'explain'
  if (/^(please )?(add|write|create|improve)\b.*\btests?\b|\bedge cases\b|^test\b|turn this into a test/.test(r)) return 'test'
  if (/\b(fix|bug|broken|error|fail|crash|repair|resolve|debug|passes)\b/.test(r)) return 'fix'
  return 'build'
}

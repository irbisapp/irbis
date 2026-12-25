import type { Failure } from '../../shared/types'

/** Turns whatever a CLI printed into a plain reason. */
export function explainFailure(text: string, cli: string, code?: number | null): Failure {
  const t = text.slice(-6000), output = t.trim() || undefined
  if (/(usage|rate|session|weekly|spend|quota)[\s_-]*(limit|exceeded)|limit (reached|exceeded)|too many requests|\b429\b|quota|insufficient (credits|balance|funds)|out of credits|RESOURCE_EXHAUSTED/i.test(t))
    return { kind: 'limit', message: `${cli} hit a usage limit. Try again later or pick another model.`, output }
  if (/not logged in|log ?in (again|required)|please (run|use) .*login|unauthori[sz]ed|authenticat|invalid api key|api key is missing|\b401\b|token (has )?expired|sign in/i.test(t))
    return { kind: 'auth', message: `${cli} is not signed in. Open Settings to see how to sign in.`, output }
  if (/ENOTFOUND|ECONNREFUSED|ECONNRESET|ETIMEDOUT|EAI_AGAIN|network|fetch failed|connection (error|lost|closed|refused)|unable to connect|offline|stream disconnected/i.test(t))
    return { kind: 'network', message: `${cli} lost its network connection. Check your connection and retry.`, output }
  return { kind: 'crash', message: code != null ? `${cli} stopped unexpectedly (exit ${code}).` : `${cli} stopped unexpectedly.`, output }
}

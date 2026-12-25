import path from 'node:path'

const EXAMPLE = /\.(example|sample|template|dist|defaults?)$/i
const NAMES = [
  /^\.env(\..+)?$/i, /^.+\.env$/i, /^\.envrc$/i, /^id_(rsa|dsa|ecdsa|ed25519)(\..+)?$/i, /\.(pem|key|p12|pfx|jks|keystore|ppk|p8|kdbx|asc|gpg)$/i,
  /^\.(npmrc|pypirc|netrc|pgpass|htpasswd|git-credentials|dockercfg)$/i, /^(credentials|secrets?)(\.(json|ya?ml|toml|ini|txt|env|xml))?$/i,
  /^.*(service[-_]?account|client[-_]?secret|credentials?)[^/]*\.json$/i, /^(terraform\.tfvars|.*\.auto\.tfvars|.*\.tfstate(\.backup)?)$/i,
  /^(google-services\.json|GoogleService-Info\.plist|master\.key|auth\.json)$/i
]
const DIRS = /(^|\/)(\.aws|\.ssh|\.gnupg|\.kube|\.docker|\.azure|\.gcloud)\//i

export function isSecretPath(p: string): boolean {
  if (DIRS.test(p)) return true
  const base = path.basename(p)
  if (EXAMPLE.test(base) || /\.pub$/i.test(base)) return false
  return NAMES.some(r => r.test(base))
}

const MASK = '[hidden]'
const VALUES: [RegExp, string][] = [
  [/-----BEGIN [A-Z ]*PRIVATE KEY-----[\s\S]*?(-----END [A-Z ]*PRIVATE KEY-----|$)/g, MASK],
  [/\b(sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|github_pat_\w{20,}|xox[abprs]-[\w-]{10,}|AKIA[0-9A-Z]{16}|AIza[\w-]{30,}|glpat-[\w-]{16,}|npm_[A-Za-z0-9]{30,}|[rs]k_(?:live|test)_\w{16,}|hf_\w{20,})/g, MASK],
  [/\beyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]{8,}/g, MASK],
  [/\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{12,}/gi, `$1 ${MASK}`],
  [/(\b[a-z][a-z0-9+.-]*:\/\/[^\s:/@]+:)[^\s@/]+@/gi, `$1${MASK}@`],
  [/(\b[\w-]*(?:password|passwd|secret|api[_-]?key|access[_-]?key|auth[_-]?token|private[_-]?key|token)\b["']?\s*[=:]\s*["']?)(?!\[hidden\]|\d{1,6}\b|true|false|null|undefined)[^\s"',;}{()]{6,}/gi, `$1${MASK}`]
]
VALUES.push(
  [/(\s--?[\w-]*(?:password|passwd|secret|token|api-?key|access-?key|auth(?!or))[\w-]*(?:\s+|=))(?!\[hidden\]|-)("[^"]*"|'[^']*'|\S+)/gi, `$1${MASK}`],
  [/(\s(?:-u|--user)(?:\s+|=)["']?[^\s:"']+:)[^\s"']+/g, `$1${MASK}`]
)
/** Hides likely secrets before anything is written to a log. */
export function redact(s: string): string {
  let out = s
  for (const [re, to] of VALUES) out = out.replace(re, to)
  return out
}

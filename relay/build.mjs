// Makes relay/public: the phone's page as the relay hands it out. The same files as over Tailscale, plus the lock (tunnel.js) and the headers.
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url'
const here = path.dirname(fileURLToPath(import.meta.url)), R = path.join(here, '../native/Resources'), out = process.argv[2] || path.join(here, 'public'), origin = process.argv[3] || 'https://phone.noktoterm.xyz'
fs.rmSync(out, { recursive: true, force: true }); fs.mkdirSync(out + '/logos', { recursive: true })
for (const f of ['app.css', 'app.js', 'sw.js', 'tunnel.js', 'icon-180.png', 'icon-512.png']) fs.copyFileSync(`${R}/phone/${f}`, `${out}/${f}`)
for (const f of ['Geist-Regular.ttf', 'Geist-Medium.ttf', 'GeistMono-Regular.ttf']) fs.copyFileSync(`${R}/${f}`, `${out}/${f}`)
for (const f of ['claude.svg', 'gemini.svg', 'openai.svg', 'minimax.svg', 'deepseek.png']) fs.copyFileSync(`${R}/logos/${f}`, `${out}/logos/${f}`)
const swap = (s, a, b) => { if (s.split(a).length !== 2) throw new Error('index.html changed: ' + a); return s.replace(a, b) }
// No manifest: iOS then keeps the address the page is at, with the part after the #, which no server ever sees.
let p = fs.readFileSync(R + '/phone/index.html', 'utf8'); p = swap(p, '<link rel="manifest" href="/app.webmanifest">\n', ''); p = swap(p, '<script src="/app.js" defer></script>', '<script src="/tunnel.js" defer></script>\n<script src="/app.js" defer></script>'); fs.writeFileSync(out + '/index.html', p)
fs.writeFileSync(out + '/sw.js', swap(fs.readFileSync(R + '/phone/sw.js', 'utf8'), "'/app.js', ", "'/app.js', '/tunnel.js', "))
const ws = origin.replace(/^https/, 'wss')
fs.writeFileSync(out + '/_headers', `/*
  Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob:; font-src 'self'; connect-src 'self' ${ws}; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; require-trusted-types-for 'script'; trusted-types nokto
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: no-referrer
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Resource-Policy: same-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=()
  Strict-Transport-Security: max-age=31536000
  Cache-Control: no-cache, no-transform
`)

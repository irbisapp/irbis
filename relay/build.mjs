// Makes relay/public: the phone's page as the relay hands it out. The files in page/, the fonts and logos of the app, and the headers.
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url'
const here = path.dirname(fileURLToPath(import.meta.url)), R = path.join(here, '../native/Resources'), out = process.argv[2] || path.join(here, 'public'), origin = process.argv[3] || 'https://phone.onirbis.dev https://phone.onirbis.xyz https://phone.noktoterm.xyz'
fs.rmSync(out, { recursive: true, force: true }); fs.mkdirSync(out + '/logos', { recursive: true })
for (const f of ['index.html', 'app.css', 'app.js', 'sw.js', 'tunnel.js', 'icon-180.png', 'icon-512.png']) fs.copyFileSync(`${here}/page/${f}`, `${out}/${f}`)
for (const f of ['Geist-Regular.ttf', 'Geist-Medium.ttf', 'GeistMono-Regular.ttf']) fs.copyFileSync(`${R}/${f}`, `${out}/${f}`)
for (const f of ['claude.svg', 'gemini.svg', 'openai.svg', 'minimax.svg', 'deepseek.png']) fs.copyFileSync(`${R}/logos/${f}`, `${out}/logos/${f}`)
// The page shows logos in one gray. Gemini's file is a small photo cut to a star, which Safari cannot do that with, so the phone gets only the star's outline.
fs.writeFileSync(`${out}/logos/gemini.svg`, `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 192 192"><path d="${/<path d="([^"]+)"/.exec(fs.readFileSync(`${R}/logos/gemini.svg`, 'utf8'))[1]}"/></svg>`)
fs.mkdirSync(out + '/cubs'); for (const f of fs.readdirSync(R + '/cubs').filter(f => f.endsWith('-192.png'))) fs.copyFileSync(`${R}/cubs/${f}`, `${out}/cubs/${f.replace('-192', '')}`)
const ws = origin.replace(/https:/g, 'wss:')
fs.writeFileSync(out + '/_headers', `/*
  Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' blob:; font-src 'self'; connect-src 'self' ${ws}; worker-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'; require-trusted-types-for 'script'; trusted-types irbis
  X-Content-Type-Options: nosniff
  X-Frame-Options: DENY
  Referrer-Policy: no-referrer
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Resource-Policy: same-origin
  Permissions-Policy: camera=(), microphone=(), geolocation=()
  Strict-Transport-Security: max-age=31536000
  Cache-Control: no-cache, no-transform
`)

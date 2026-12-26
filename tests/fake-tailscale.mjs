#!/usr/bin/env node
// Stands in for the `tailscale` program in tests. `serve` is a real HTTPS server in front of Nokto, and adds the headers Tailscale adds.
// NOKTO_TS_DIR holds its state: status.json, cert.pem, key.pem, and `port`, the real port to use for the HTTPS address.
import fs from 'node:fs'; import path from 'node:path'; import https from 'node:https'; import http from 'node:http'
const D = process.env.NOKTO_TS_DIR ?? path.dirname(process.argv[1]), a = process.argv.slice(2), f = n => path.join(D, n), read = n => { try { return fs.readFileSync(f(n), 'utf8') } catch { return '' } }
fs.appendFileSync(f('calls'), a.join(' ') + '\n')
if (a[0] === 'status') { process.stdout.write(read('status.json')); process.exit() }
if (a[0] === 'serve' && a[1] === 'status') { process.stdout.write(read('on') || read('serve.json') || '{}'); process.exit() }
if (a[0] !== 'serve') process.exit(2)
const port = +/--https=(\d+)/.exec(a[1])[1], to = +new URL(a[2]).port, st = JSON.parse(read('status.json')), login = st.User[st.Self.UserID].LoginName
const s = https.createServer({ cert: read('cert.pem'), key: read('key.pem') }, (q, r) => {
  fs.appendFileSync(f('requests'), `${new Date().toISOString().slice(11, 23)} ${q.method} ${q.url.split('?')[0]}\n`)
  if (read('down')) return q.socket.destroy() // the Mac is out of reach
  const h = { ...q.headers, 'tailscale-user-login': read('login') || login, 'x-forwarded-proto': 'https' }, up = http.request({ host: '127.0.0.1', port: to, method: q.method, path: q.url, headers: h }, w => { r.writeHead(w.statusCode, w.rawHeaders.reduce((l, v, i) => (i % 2 ? l[l.length - 1].push(v) : l.push([v]), l), []).filter(([k]) => k.toLowerCase() !== 'connection').flat()); w.pipe(r); r.flushHeaders() }); up.on('error', () => r.destroy()); r.on('close', () => up.destroy()); q.pipe(up)
})
const end = () => { fs.rmSync(f('on'), { force: true }); process.exit(0) }; process.on('SIGINT', end); process.on('SIGTERM', end)
s.listen(+read('port') || port, '127.0.0.1', () => fs.writeFileSync(f('on'), JSON.stringify({ Foreground: { x: { TCP: { [port]: { HTTPS: true } } } } })))

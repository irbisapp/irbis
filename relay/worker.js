// The relay: a post office for closed envelopes. A Mac and its phones both connect out to it, and it hands locked messages from one to the other.
// It has no key, so it cannot read them. It writes nothing down: no storage, no log, no names. When both sides hang up, nothing of them is left.
import { DurableObject } from 'cloudflare:workers'

const ROOM = /^\/(mac|phone)\/([A-Za-z0-9_-]{43})$/, MOST = 65535, PHONES = 16
const OPEN = 1, DATA = 2, CLOSE = 3, enc = new TextEncoder()
const b64 = b => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, ''), from64 = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))
const no = (code, why) => new Response(why, { status: code, headers: { 'Cache-Control': 'no-store', 'Content-Type': 'text/plain', 'X-Content-Type-Options': 'nosniff' } })

export default {
  async fetch(q, env) {
    const u = new URL(q.url), m = ROOM.exec(u.pathname); if (!m) return no(404, 'Not found.')
    if (q.method !== 'GET' || (q.headers.get('Upgrade') || '').toLowerCase() !== 'websocket') return no(426, 'Not for browsers.')
    // Only the page from one of our own addresses may knock as a phone, and no page at all may knock as a Mac.
    const o = q.headers.get('Origin'); if (m[1] === 'phone' ? !env.ORIGIN.split(' ').includes(o) : o !== null) return no(403, 'Another website asked.')
    if (!(await env.KNOCKS.limit({ key: q.headers.get('CF-Connecting-IP') || 'local' })).success) return no(429, 'Too many tries.')
    return env.ROOMS.get(env.ROOMS.idFromName(m[2])).fetch(q)
  }
}

/// One Mac and its phones. The name of the room is the hash of a key only that Mac has, so nobody else can take its place.
export class Room extends DurableObject {
  constructor(ctx, env) { super(ctx, env); this.pace = new Map() }
  mac() { return this.ctx.getWebSockets('mac').find(w => w.deserializeAttachment().ok) }
  phone(n) { return this.ctx.getWebSockets('phone:' + n)[0] }
  async fetch(q) {
    const [, who, room] = ROOM.exec(new URL(q.url).pathname), [out, ws] = Object.values(new WebSocketPair()), done = () => new Response(null, { status: 101, webSocket: out }), turn = (code, why) => { ws.accept(); ws.close(code, why); return done() }
    if (who === 'mac') {
      const wait = this.ctx.getWebSockets('mac').filter(w => !w.deserializeAttachment().ok); if (wait.length > 3) wait[0].close(4408, 'Too slow.')
      const say = b64(crypto.getRandomValues(new Uint8Array(32))); this.ctx.acceptWebSocket(ws, ['mac']); ws.serializeAttachment({ mac: true, ok: false, room, say }); ws.send(say); return done()
    }
    const mac = this.mac(); if (!mac) return turn(4404, 'The Mac is not here.'); if (this.ctx.getWebSockets('phone').length >= PHONES) return turn(4429, 'Too many phones.')
    let n; do n = crypto.getRandomValues(new Uint32Array(1))[0]; while (this.phone(n)); this.ctx.acceptWebSocket(ws, ['phone', 'phone:' + n]); ws.serializeAttachment({ n }); this.pass(mac, OPEN, n); return done()
  }
  pass(mac, kind, n, body = new Uint8Array(0)) { const b = new Uint8Array(5 + body.length); b[0] = kind; new DataView(b.buffer).setUint32(1, n); b.set(body, 5); try { mac.send(b) } catch {} }
  /// At most 80 MB and 4000 messages a minute for each connection. Only in memory.
  fast(ws, size) { const now = Date.now(); let p = this.pace.get(ws); if (!p || now - p.at > 60000) this.pace.set(ws, p = { at: now, n: 0, size: 0 }); p.n++; p.size += size; return p.n > 4000 || p.size > 80e6 }

  async webSocketMessage(ws, m) {
    const a = ws.deserializeAttachment(), text = typeof m === 'string', size = text ? m.length : m.byteLength; if (this.fast(ws, size)) return this.end(ws, 4429, 'Too much.')
    if (!a.mac) { const mac = this.mac(); if (text || size > MOST || !size) return this.end(ws, 4400, 'Not understood.'); if (!mac) return this.end(ws, 4404, 'The Mac is not here.'); return this.pass(mac, DATA, a.n, new Uint8Array(m)) }
    if (!a.ok) { if (!text || size > 400 || !(await this.owns(a, m))) return this.end(ws, 4403, 'Not this Mac.'); const old = this.mac(); ws.serializeAttachment({ mac: true, ok: true }); if (old) this.end(old, 4409, 'Connected again.'); this.empty(); try { ws.send('ok') } catch {} return }
    if (text || size < 5 || size > MOST + 5) return this.end(ws, 4400, 'Not understood.')
    const v = new DataView(m), to = this.phone(v.getUint32(1)); if (!to) return; if (v.getUint8(0) === CLOSE) to.close(4410, 'The Mac hung up.'); else if (v.getUint8(0) === DATA && size > 5) try { to.send(m.slice(5)) } catch {}
  }
  /// The Mac signs the number it was given, with the key the room is named after.
  async owns(a, m) {
    try {
      const { key, sig } = JSON.parse(m), k = from64(key); if (k.length !== 32 || b64(await crypto.subtle.digest('SHA-256', k)) !== a.room) return false
      return await crypto.subtle.verify('Ed25519', await crypto.subtle.importKey('raw', k, 'Ed25519', false, ['verify']), from64(sig), enc.encode('nokto-relay-1\n' + a.room + '\n' + a.say))
    } catch { return false }
  }
  empty() { for (const w of this.ctx.getWebSockets('phone')) try { w.close(4404, 'The Mac is not here.') } catch {} }
  end(ws, code, why) { try { ws.close(code, why) } catch {} this.gone(ws) }
  gone(ws) { this.pace.delete(ws); const a = ws.deserializeAttachment(); if (!a || a.gone) return; ws.serializeAttachment({ ...a, gone: true, was: a.ok, ok: false }); if (a.mac) { if (a.ok && !this.mac()) this.empty() } else { const mac = this.mac(); if (mac) this.pass(mac, CLOSE, a.n) } }
  webSocketClose(ws) { this.end(ws, 1000, '') }
  webSocketError(ws) { this.end(ws, 1011, '') }
}

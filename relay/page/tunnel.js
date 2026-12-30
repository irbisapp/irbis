'use strict'
// The lock between this phone and your Mac, when they meet through the relay: Noise_IK_25519_AESGCM_SHA256, after revision 34 of the Noise specification (noiseprotocol.org), with the browser's own cryptography.
// The Mac's key came with the picture you scanned. The relay never sees it, and everything it passes on is locked.
const Tunnel = (() => {
  const C = globalThis.crypto.subtle, enc = new TextEncoder(), dec = new TextDecoder(), none = new Uint8Array(0), NAME = 'Noise_IK_25519_AESGCM_SHA256', MOST = 65535
  const cat = (...l) => { const o = new Uint8Array(l.reduce((n, x) => n + x.length, 0)); let at = 0; for (const x of l) { o.set(x, at); at += x.length } return o }, u8 = b => new Uint8Array(b)
  const hash = async d => u8(await C.digest('SHA-256', d)), hmac = async (k, d) => u8(await C.sign('HMAC', await C.importKey('raw', k, { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']), d))
  const two = async (ck, d) => { const t = await hmac(ck, d), a = await hmac(t, u8([1])); return [a, await hmac(t, cat(a, u8([2])))] }
  const pub = raw => C.importKey('raw', raw, { name: 'X25519' }, true, []), pair = () => C.generateKey({ name: 'X25519' }, false, ['deriveBits'])

  /// One direction. After the first thing that does not open, nothing does.
  class Cipher {
    constructor(k) { this.k = C.importKey('raw', k, 'AES-GCM', false, ['encrypt', 'decrypt']); this.n = 0; this.dead = false }
    set(ad) { if (this.n >= Number.MAX_SAFE_INTEGER) throw new Error('used up'); const iv = new Uint8Array(12); new DataView(iv.buffer).setBigUint64(4, BigInt(this.n++)); return { name: 'AES-GCM', iv, additionalData: ad, tagLength: 128 } }
    async seal(d, ad = none) { const s = this.set(ad); return u8(await C.encrypt(s, await this.k, d)) }
    async open(d, ad = none) { if (this.dead) throw new Error('closed'); try { const s = this.set(ad); return u8(await C.decrypt(s, await this.k, d)) } catch { this.dead = true; throw new Error('This did not come from your Mac.') } }
  }
  class State {
    async start(prologue) { this.h = cat(enc.encode(NAME), new Uint8Array(32 - NAME.length)); this.ck = this.h; await this.mix(prologue); return this }
    async mix(d) { this.h = await hash(cat(this.h, d)) }
    async key(mine, theirs) { const s = u8(await C.deriveBits({ name: 'X25519', public: theirs }, mine, 256)); if (!s.some(x => x)) throw new Error('bad key'); const [a, b] = await two(this.ck, s); this.ck = a; this.c = new Cipher(b) }
    async seal(d) { const o = await this.c.seal(d, this.h); await this.mix(o); return o }
    async open(d) { const o = await this.c.open(d, this.h); await this.mix(d); return o }
    async split() { const [a, b] = await two(this.ck, none); return [new Cipher(a), new Cipher(b)] }
  }
  /// The phone's side of the handshake. `finish` takes the Mac's answer and gives both directions.
  async function hello({ me, mine, mac, prologue, payload = none, fresh }) {
    const s = await new State().start(prologue), there = await pub(mac); fresh = fresh || await pair(); await s.mix(mac); const e = u8(await C.exportKey('raw', fresh.publicKey)); await s.mix(e); await s.key(fresh.privateKey, there); const a = await s.seal(mine); await s.key(me, there); const b = await s.seal(payload)
    return { first: cat(e, a, b), finish: async m => { if (m.length < 48) throw new Error('short'); const re = m.slice(0, 32), k = await pub(re); await s.mix(re); await s.key(fresh.privateKey, k); await s.key(me, k); const said = await s.open(m.slice(32)), [send, get] = await s.split(); return { send, get, said, hash: s.h } } }
  }
  return { hello, pair, cat, u8, enc, dec, C, MOST }
})()

/// Requests and live updates over one locked line. It looks like `fetch` and `EventSource`, so the page does not care which way it came.
const Relay = (() => {
  const { cat, u8, enc, dec } = Tunnel, from = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0)), PIECE = Tunnel.MOST - 21, four = n => { const b = new Uint8Array(4); new DataView(b.buffer).setUint32(0, n); return b }, int = b => new DataView(b.buffer, b.byteOffset).getUint32(0)
  let who = null, line = null, last = 0
  // The phone's own key lives in the Home Screen app's storage. Safari cannot store this kind of key: it reads back as null (seen on iOS 27.3).
  // So it is stored locked with an AES key, which Safari can store and never hands out.
  const shelf = (mode, f) => new Promise((ok, no) => { const r = indexedDB.open('nokto', 1); r.onupgradeneeded = () => r.result.createObjectStore('keys'); r.onerror = () => no(r.error); r.onsuccess = () => { const d = r.result, t = d.transaction('keys', mode), q = f(t.objectStore('keys')); t.oncomplete = () => { d.close(); ok(q.result) }; t.onerror = t.onabort = () => { d.close(); no(t.error) } } })
  const use = async (mac, room, keep) => {
    close(); const { C } = Tunnel, pair = await C.generateKey({ name: 'X25519' }, !!keep, ['deriveBits']), mine = u8(await C.exportKey('raw', pair.publicKey)); if (!keep) { who = { pair, mine, mac, room }; return }
    const lock = await C.generateKey({ name: 'AES-GCM', length: 256 }, false, ['wrapKey', 'unwrapKey']), iv = crypto.getRandomValues(new Uint8Array(12)), box = u8(await C.wrapKey('pkcs8', pair.privateKey, lock, { name: 'AES-GCM', iv })); await shelf('readwrite', s => s.put({ lock, iv, box, mine, mac, room }, 'me'))
    // Read back before the code is used up, so a phone that cannot keep its key says so now, not the next time it opens.
    if (!await load(mac, room)) throw new Error('This iPhone could not keep its key. Nothing was paired.'); if (navigator.storage && navigator.storage.persist) navigator.storage.persist().catch(() => {})
  }
  /// The key from last time, if it is for this Mac.
  const load = async (mac, room) => {
    try { const w = await shelf('readonly', s => s.get('me')); if (!w || !w.lock || (mac && (w.mac !== mac || w.room !== room))) return false
      who = { pair: { privateKey: await Tunnel.C.unwrapKey('pkcs8', w.box, w.lock, { name: 'AES-GCM', iv: w.iv }, { name: 'X25519' }, false, ['deriveBits']) }, mine: w.mine, mac: w.mac, room: w.room }; return true } catch { return false }
  }
  const forget = () => { close(); who = null; return shelf('readwrite', s => s.delete('me')).catch(() => {}) }

  class Line {
    constructor() {
      this.jobs = new Map(); this.parts = new Map(); this.size = 0; this.in = Promise.resolve(); this.out = Promise.resolve(); this.over = false
      this.ready = new Promise((ok, no) => { this.ok = ok; this.no = no }); this.ready.catch(() => {}); const w = this.ws = new WebSocket(`wss://${location.host}/phone/${who.room}`); w.binaryType = 'arraybuffer'; this.late = setTimeout(() => this.end(), 10000)
      const hi = Tunnel.hello({ me: who.pair.privateKey, mine: who.mine, mac: from(who.mac), prologue: enc.encode('nokto-phone-1\n' + who.room) }); hi.catch(() => this.end())
      w.onopen = () => hi.then(h => { if (!this.over) w.send(h.first) }); w.onclose = w.onerror = () => this.end()
      w.onmessage = e => { this.in = this.in.then(async () => { if (this.over) return; const d = u8(e.data); if (!this.s) { this.s = await (await hi).finish(d); if (this.s.said.length) throw new Error('strange'); clearTimeout(this.late); return this.ok() } this.hear(await this.s.get.open(d)) }).catch(() => this.end()) }
    }
    end() { if (this.over) return; this.over = true; clearTimeout(this.late); if (line === this) line = null; try { this.ws.close() } catch {} this.no(new Error('away')); for (const j of this.jobs.values()) j.no(new Error('away')); this.jobs.clear() }
    hear(p) {
      const id = int(p.subarray(1, 5)), l = this.parts.get(id) || []; l.push(p.subarray(5)); this.size += p.length; if (this.size > 60e6) return this.end(); this.parts.set(id, l); if (!(p[0] & 1)) return
      this.parts.delete(id); const all = cat(...l); this.size = 0; const n = int(all.subarray(0, 4)), head = JSON.parse(dec.decode(all.subarray(4, 4 + n))), body = all.subarray(4 + n), j = this.jobs.get(id); if (!j) return
      if (j.live && head.code === undefined) { if (head.end) { this.jobs.delete(id); j.no(new Error('ended')) } else j.live(dec.decode(body)); return }
      if (!(j.live && head.live)) this.jobs.delete(id); j.ok({ status: head.code, ok: head.code >= 200 && head.code < 300, json: async () => JSON.parse(dec.decode(body)), bytes: async () => body.slice() })
    }
    /// Pieces go out in order, each locked with the next number.
    push(b) { return this.out = this.out.then(async () => { if (this.over) throw new Error('away'); const s = await this.s.send.seal(b); if (this.over) throw new Error('away'); this.ws.send(s) }).catch(e => { this.end(); throw e }) }
    async say(id, head, body) { const h = enc.encode(JSON.stringify(head)), all = cat(four(h.length), h, body); let at = 0, p; do { const to = Math.min(all.length, at + PIECE); p = this.push(cat(u8([to === all.length ? 1 : 0]), four(id), all.subarray(at, to))); p.catch(() => {}); at = to } while (at < all.length); return p }
  }
  const open = () => { if (!who) throw new Error('away'); return line || (line = new Line()) }, close = () => { if (line) line.end() }
  async function send(path, o = {}, live) {
    const l = open(); await l.ready; const id = ++last; let b = o.body === undefined ? new Uint8Array(0) : typeof o.body === 'string' ? enc.encode(o.body) : u8(await o.body.arrayBuffer())
    const r = new Promise((ok, no) => { l.jobs.set(id, { ok, no, live }); if (o.signal) o.signal.addEventListener('abort', () => { if (l.jobs.delete(id)) { no(new Error('late')); l.end() } }) }); await l.say(id, { m: o.method || 'GET', path, type: o.headers && o.headers['Content-Type'] || '', agent: navigator.userAgent }, b); return { l, id, r: await r }
  }
  class Live {
    constructor(path) { this.on = {}; this.done = false; let rest = ''; const fail = () => { if (!this.done) { this.done = true; if (this.onerror) this.onerror() } }
      const take = t => { rest += t; let i; while ((i = rest.indexOf('\n\n')) >= 0) { const m = /^event: (\w+)\ndata: ([\s\S]*)$/.exec(rest.slice(0, i)); rest = rest.slice(i + 2); if (m && !this.done && this.on[m[1]]) this.on[m[1]]({ data: m[2] }) } }
      send(path, {}, take).then(({ l, id, r }) => { this.at = [l, id]; if (this.done) return this.hang(); if (!r.ok) return fail(); const j = l.jobs.get(id); if (j) j.no = fail; else fail() }, fail) }
    addEventListener(n, f) { this.on[n] = f }
    hang() { if (!this.at) return; const [l, id] = this.at; if (l.jobs.delete(id) && !l.over) l.push(cat(u8([2]), four(id))).catch(() => {}) }
    close() { this.done = true; this.hang() }
  }
  return { fetch: async (p, o) => (await send(p, o)).r, Live, use, load, forget, close, able: !!(globalThis.crypto && crypto.subtle && globalThis.indexedDB && globalThis.WebSocket) }
})()
if (typeof module !== 'undefined') module.exports = Object.assign(Tunnel, { Relay })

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
if (typeof module !== 'undefined') module.exports = Tunnel

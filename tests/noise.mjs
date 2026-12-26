// The phone's half of the lock, against the official test vector and against misuse. node tests/noise.mjs
import fs from 'node:fs'; import path from 'node:path'; import { fileURLToPath } from 'node:url'; import vm from 'node:vm'; import assert from 'node:assert'
const here = path.dirname(fileURLToPath(import.meta.url)), v = JSON.parse(fs.readFileSync(path.join(here, 'noise-ik.json'))), box = { crypto, TextEncoder, TextDecoder, Uint8Array, DataView, BigInt, Number, Error, module: {} }; box.globalThis = box; vm.runInNewContext(fs.readFileSync(path.join(here, '../native/Resources/phone/tunnel.js'), 'utf8'), box); const T = box.module.exports
const hex = s => Uint8Array.from(Buffer.from(s, 'hex')), str = b => Buffer.from(b).toString('hex')
/// A key pair from its raw private half.
const keys = async raw => { const p8 = T.cat(hex('302e020100300506032b656e04220420'), raw), k = await crypto.subtle.importKey('pkcs8', p8, 'X25519', true, ['deriveBits']), x = Buffer.from((await crypto.subtle.exportKey('jwk', k)).x, 'base64url'); return { privateKey: k, publicKey: await crypto.subtle.importKey('raw', x, 'X25519', true, []), raw: Uint8Array.from(x) } }
const me = await keys(hex(v.init_static)), start = async () => T.hello({ me: me.privateKey, mine: me.raw, mac: hex(v.init_remote_static), prologue: hex(v.init_prologue), payload: hex(v.messages[0].payload), fresh: await keys(hex(v.init_ephemeral)) }), m = v.messages
const a = await start(); assert.equal(str(a.first), m[0].ciphertext); const s = await a.finish(hex(m[1].ciphertext)); assert.equal(str(s.said), m[1].payload); assert.equal(str(s.hash), v.handshake_hash)
for (let i = 2; i < m.length; i++) if (i % 2 === 0) assert.equal(str(await s.send.seal(hex(m[i].payload))), m[i].ciphertext); else assert.equal(str(await s.get.open(hex(m[i].ciphertext))), m[i].payload)
await assert.rejects(s.get.open(hex(m[3].ciphertext)), 'a repeat')
{ const b = await start(), t = await b.finish(hex(m[1].ciphertext)); await assert.rejects(t.get.open(hex(m[5].ciphertext)), 'one is missing'); await assert.rejects(t.get.open(hex(m[3].ciphertext)), 'and then nothing opens') }
{ const b = await start(), t = await b.finish(hex(m[1].ciphertext)), x = hex(m[3].ciphertext); x[0] ^= 1; await assert.rejects(t.get.open(x), 'changed') }
{ const b = await start(), x = hex(m[1].ciphertext); x[40] ^= 1; await assert.rejects(b.finish(x), 'a changed answer') }
{ const b = await T.hello({ me: me.privateKey, mine: me.raw, mac: (await keys(hex(v.init_ephemeral))).raw, prologue: hex(v.init_prologue) }); await assert.rejects(b.finish(hex(m[1].ciphertext)), 'another Mac') }
console.log('all good: the official vector, a repeat, a missing one, a changed one, a changed answer, another Mac')

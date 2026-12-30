'use strict'
// Irbis on your phone. Everything an agent or a file says is put in as text, never as markup: there is no innerHTML in here, and the page forbids it.

// ---- small tools ----

const svgNS = ['http:', '', 'www.w3.org', '2000', 'svg'].join('/'), acts = ['onclick', 'oninput', 'onsubmit', 'onchange', 'onkeydown', 'onscroll']
function h(tag, p, ...kids) {
  const e = document.createElement(tag); for (const k in p || {}) { const v = k === 'disabled' ? !!p[k] : p[k]; if (v == null || v === false) continue; if (acts.includes(k)) e[k] = v; else if (k === 'key') e.dataset.key = v; else e.setAttribute(k, v === true ? '' : v) }
  for (const k of kids.flat(9)) if (k != null && k !== false && k !== '') e.append(k instanceof Node ? k : String(k)); return e
}
function ic(name, cls = '') { const s = document.createElementNS(svgNS, 'svg'), u = document.createElementNS(svgNS, 'use'); s.setAttribute('class', 'ic ' + cls); s.setAttribute('aria-hidden', 'true'); u.setAttribute('href', '#' + name); s.append(u); return s }
const logo = (m, cls = '') => m && m.logo ? h('img', { class: `logo ${cls} ${m.logo.startsWith('openai') ? 'zoom' : ''}`, src: '/logos/' + m.logo, alt: '' }) : ic('bot', cls === 'l20' ? '' : 's16')
/// Changes what is on screen into what it should be, and leaves the rest alone. So scrolling, typing and movement go on.
function patch(a, b) {
  if (a.nodeType !== b.nodeType || a.nodeName !== b.nodeName || (a.dataset && a.dataset.key !== b.dataset.key)) { a.replaceWith(b); return }
  if (a.nodeType === 3) { if (a.data !== b.data) a.data = b.data; return }
  for (const x of [...a.attributes]) if (!b.hasAttribute(x.name) && x.name !== 'style') a.removeAttribute(x.name); for (const x of b.attributes) if (a.getAttribute(x.name) !== x.value) a.setAttribute(x.name, x.value); for (const k of acts) if (a[k] !== b[k]) a[k] = b[k]
  fill(a, [...b.childNodes])
}
function fill(e, want) {
  const old = [...e.childNodes], keyed = new Map(old.filter(n => n.dataset && n.dataset.key).map(n => [n.dataset.key, n])); let at = e.firstChild
  for (const n of want) {
    const k = n.dataset && n.dataset.key, had = k ? keyed.get(k) : null
    if (had && had.nodeName === n.nodeName) { if (had !== at) e.insertBefore(had, at); else at = at.nextSibling; keyed.delete(k); patch(had, n); continue }
    if (!k && at && !(at.dataset && at.dataset.key)) { const next = at.nextSibling; patch(at, n); at = next } else e.insertBefore(n, at)
  }
  while (at) { const next = at.nextSibling; at.remove(); at = next }
}
const $ = s => document.querySelector(s), id = () => crypto.randomUUID(), secs = () => Date.now() / 1000
const to64 = b => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, ''), from64 = s => Uint8Array.from(atob(s.replace(/-/g, '+').replace(/_/g, '/')), c => c.charCodeAt(0))
const span = s => { s = Math.max(0, Math.floor(s)); return s < 60 ? s + 's' : s < 3600 ? `${Math.floor(s / 60)}m ${s % 60}s` : `${Math.floor(s / 3600)}h ${Math.floor(s / 60) % 60}m` }
const ago = t => { const s = secs() - t; return s < 60 ? 'just now' : s < 3600 ? Math.floor(s / 60) + ' min ago' : s < 86400 ? Math.floor(s / 3600) + ' h ago' : Math.floor(s / 86400) + ' d ago' }, clock = t => new Date(t * 1000).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
const count = (n, w) => `${n} ${w}${n === 1 ? '' : 's'}`
const installed = () => navigator.standalone === true || matchMedia('(display-mode: standalone)').matches

// ---- what is known ----

const S = { at: 'boot', tab: 'agents', me: null, list: null, card: null, open: null, side: 'result', net: 'wait', seen: 0, sheet: null, busy: '', diff: null, folds: {}, outs: {}, answers: {}, out: [], text: {}, pics: {}, move: '', task: { project: '', model: '' }, number: 0, error: '', later: false, mind: false, own: false, over: '' }
const keepList = () => { try { localStorage.setItem('nokto', JSON.stringify({ me: S.me, list: S.list, seen: S.seen, out: S.out.filter(m => m.state === 'fail').map(m => ({ ...m, photos: [] })), task: S.task, later: S.later, text: S.text })) } catch {} }
const recall = () => { try { const o = JSON.parse(localStorage.getItem('nokto') || '{}'); Object.assign(S, { me: o.me || null, list: o.list || null, seen: o.seen || 0, out: o.out || [], task: o.task || S.task, later: !!o.later, text: o.text || {} }) } catch {} }
const forget = () => { Relay.forget(); try { localStorage.clear() } catch {} Object.assign(S, { me: null, list: null, card: null, open: null, out: [], text: {}, sheet: null }) }

class Refused extends Error { constructor(code, o) { super(o.why || 'Irbis said no.'); this.code = code; this.o = o } }
class Away extends Error { constructor() { super('Your Mac can’t be reached.') } }
async function call(path, body, raw, bytes) {
  let r; const stop = new AbortController(), t = setTimeout(() => stop.abort(), raw ? 60000 : 25000)
  try { r = await Relay.fetch(path, body === undefined ? { signal: stop.signal, cache: 'no-store' } : { method: 'POST', signal: stop.signal, headers: { 'Content-Type': raw ? 'application/octet-stream' : 'application/json' }, body: raw ? body : JSON.stringify(body) }) } catch { throw new Away() } finally { clearTimeout(t) }
  if (bytes && r.ok) return r.bytes()
  const o = await r.json().catch(() => null); if (!o && r.status >= 500) throw new Away(); if (!r.ok) throw new Refused(r.status, o || {}); return o || {}
}

// ---- live, without asking again and again ----

let line, beat = 0, tries = 0, again
function connect() {
  clearTimeout(again); if (line) line.close(); if (document.hidden) return; const mine = line = new Relay.Live('/api/live' + (S.open ? '?card=' + encodeURIComponent(S.open) : '')); beat = Date.now()
  const on = (n, f) => mine.addEventListener(n, e => { if (mine !== line) return; beat = Date.now(); tries = 0; f(JSON.parse(e.data)) })
  const live = () => { S.net = 'on'; S.seen = secs() }
  on('beat', live); on('me', o => { live(); S.me = o; if (S.at !== 'app') enter(); keepList(); draw() }); on('list', o => { live(); S.list = o.cards; if (S.at !== 'app') enter(); keepList(); draw() })
  on('card', o => { live(); if (o.missing) { if (S.open) { toast('This agent is gone.'); leave() } return } if (o.trail && o.id === o.trail.root && o.trail.now !== o.id) return swap(o.trail.now); if (o.trail && o.trail.picked && o.id === o.trail.now) S.over = o.trail.root; S.card = o; S.out = S.out.filter(m => m.card !== o.id || !(m.done || arrived(m))); late(); changes(); draw() })
  on('wait', o => { live(); S.at = 'waiting'; S.number = o.number; draw() }); on('gone', () => { line.close(); forget(); S.error = S.at === 'waiting' ? 'Your Mac did not let this phone in. Show a new code there to try again.' : 'This phone was removed on your Mac.'; S.at = 'code'; draw() })
  mine.onerror = () => { if (mine !== line) return; mine.close(); failed() }
}
/// Why it stopped: this phone is not paired any more, or the Mac is out of reach.
async function failed() {
  try { await call('/api/hello') } catch (e) { if (e instanceof Refused && e.code === 401) { if (e.o.number) { S.at = 'waiting'; S.number = e.o.number } else { line.close(); forget(); S.at = 'code'; S.error = ''; draw(); return } } else { S.net = 'off'; if (S.at === 'boot') enter() } }
  draw(); clearTimeout(again); again = setTimeout(connect, Math.min(15000, 600 * 2 ** tries++))
}
setInterval(() => { if (line && !document.hidden && S.at === 'app' && Date.now() - beat > 50000) { line.close(); failed() } for (const e of document.querySelectorAll('[data-t]')) { const t = span(secs() - e.dataset.t); if (e.textContent !== t) e.textContent = t } tick() }, 1000)
document.addEventListener('visibilitychange', () => { if (document.hidden) { if (line) { line.close(); line = null } Relay.close(); clearTimeout(again) } else if (['app', 'waiting'].includes(S.at)) { tries = 0; connect() } })
window.addEventListener('online', () => ['app', 'waiting'].includes(S.at) && connect())

// ---- moving around ----

function enter() { if (['boot', 'waiting', 'joining', 'code'].includes(S.at)) S.at = 'app' }
function show(card, side = 'result') { if (S.open === card) return; S.open = card; S.side = side; S.card = null; S.diff = null; S.folds = {}; S.outs = {}; S.answers = {}; S.move = 'in'; S.sheet = null; S.mind = S.own = false; history.pushState({ card }, ''); connect(); draw() }
/// Another agent stands for the same work now, so going back leads to the list and not to the one before.
function swap(card) { S.mind = S.own = false; if (S.open !== card) { S.open = card; S.side = 'result'; S.card = null; S.diff = null; S.folds = {}; S.outs = {}; S.sheet = null; history.replaceState({ card }, ''); connect() } draw() }
function leave() { if (history.state && history.state.card) history.back(); else { S.open = S.card = null; connect(); draw() } }
window.addEventListener('popstate', e => { const c = e.state && e.state.card || null; if (c && c === S.over) return history.back(); S.mind = S.own = false; S.move = c ? 'in' : 'back'; S.open = c; S.card = null; S.diff = null; S.sheet = null; if (S.at === 'app') connect(); draw() })
const tab = t => { if (S.tab === t) { const m = $('main'); if (m) m.scrollTo({ top: 0, behavior: 'smooth' }) } S.tab = t; draw() }
let toastEnd; function toast(t, icon) { S.toast = [t, icon]; clearTimeout(toastEnd); toastEnd = setTimeout(() => { S.toast = null; draw() }, 4500); draw() }
const small = (icon, title, text) => { S.sheet = { kind: 'say', icon, title, text }; draw() }
/// One calm answer for everything that did not work.
function trouble(e) {
  const o = e.o || {}; if (e instanceof Away) { S.net = 'off'; small('wifi-off', 'Your Mac can’t be reached', 'Nothing was sent. It may be asleep, or Irbis is closed.') }
  else if (o.mac) small('laptop', 'Only on your Mac', o.mac + ' Your Mac has to allow this one.')
  else if (o.answered === 'mac') small('laptop', 'Already answered on your Mac', `${e.message.replace(/\.$/, '')}${o.when ? ` at ${clock(o.when)}` : ''}. Nothing was sent from this phone.`)
  else if (o.answered) small('check', 'Already answered', e.message); else if (o.again) small('check', 'Already sent', 'Irbis has this already, so it was not sent twice.')
  else if (o.conflicts) small('triangle-alert', 'Nothing was changed', e.message + '. You can sort this out on your Mac.'); else if (e.code === 401) connect()
  else if (e.name === 'NotAllowedError' || e.name === 'AbortError') toast('Face ID was cancelled. Nothing was done.', 'x'); else small('triangle-alert', 'That did not work', e.message)
}
async function busy(k, f) { if (S.busy) return; S.busy = k; draw(); try { return await f() } catch (e) { if (S.busy === k) trouble(e) } finally { if (S.busy === k) { S.busy = ''; draw() } } }

// ---- acting ----

const plain = (what, more) => call('/api/act', { n: id(), at: secs(), do: what, card: S.open, ...more })
/// Face ID over one exact thing. The Mac fixed what it is before it asked.
async function sign(s) {
  const c = await navigator.credentials.get({ publicKey: { challenge: from64(s.challenge), rpId: s.host, allowCredentials: [{ type: 'public-key', id: from64(s.key), transports: ['internal'] }], userVerification: 'required', timeout: 120000 } })
  return { challenge: s.challenge, signed: { id: to64(c.rawId), client: to64(c.response.clientDataJSON), auth: to64(c.response.authenticatorData), sig: to64(c.response.signature) } }
}
const seal = o => call('/api/ask', { n: id(), at: secs(), ...o })
async function passkey() {
  const s = await call('/api/passkey', { n: id(), at: secs() }), c = await navigator.credentials.create({ publicKey: { challenge: from64(s.challenge), rp: { id: s.host, name: 'Irbis' }, user: { id: from64(s.user), name: 'Irbis', displayName: 'Irbis' }, pubKeyCredParams: [{ type: 'public-key', alg: -7 }], authenticatorSelection: { authenticatorAttachment: 'platform', userVerification: 'required', residentKey: 'preferred' }, attestation: 'none', timeout: 120000 } })
  await call('/api/passkey/done', { challenge: s.challenge, id: to64(c.rawId), spki: to64(c.response.getPublicKey()), client: to64(c.response.clientDataJSON), auth: to64(c.response.getAuthenticatorData()) }); S.me = { ...S.me, passkey: true }
}
async function review(card, ask) {
  if (S.open !== card) { show(card) }
  if (!S.me.passkey) { S.sheet = { kind: 'face' }; return draw() }
  S.sheet = { kind: 'allow', ask }; draw(); try { const s = await seal({ do: 'allow', card, ask }); if (S.sheet && S.sheet.kind === 'allow' && S.sheet.ask === ask) { S.sheet.seal = s; S.sheet.ends = secs() + s.ends; draw() } } catch (e) { trouble(e) }
}
/// The question may have been answered on the Mac while you looked at it.
function late() { const s = S.sheet, a = S.card && S.card.ask; if (s && s.kind === 'allow' && !S.busy && (!a || a.id !== s.ask)) seal({ do: 'allow', card: S.card.id, ask: s.ask }).then(() => {}, trouble) }
function tick() { const s = S.sheet; if (!s || s.kind !== 'allow' || !s.ends) return; const left = Math.max(0, Math.round(s.ends - secs())), e = $('.tm'); if (left === 0 && !S.busy) return small('rotate-cw', 'This ran out', 'Nothing was allowed. Open the question again to answer it.'); if (e) e.textContent = `This approval ends in ${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}` }
const allow = () => busy('allow', async () => { const s = S.sheet; await call('/api/do', await sign(s.seal)); S.sheet = null; toast('Allowed once', 'check') })
const deny = (card, ask) => busy('deny', async () => { await plain('deny', { card, ask }); S.sheet = null; toast('Denied', 'x') })
const keep = () => busy('keep', async () => { if (!S.me.passkey) { S.sheet = { kind: 'face' }; return } await call('/api/do', await sign(await seal({ do: 'keep', card: S.card.id, stamp: S.card.stamp }))); toast('Kept. The changes are in your folder.', 'check') })
const start = () => busy('start', async () => {
  if (!S.me.passkey) { S.sheet = { kind: 'face' }; return } const t = S.task, photos = (S.pics.new || []).map(p => p.id), s = await sign(await seal({ do: 'start', project: t.project, model: t.model, text: S.text.new || '', photos })); let o
  try { o = await call('/api/do', s) } catch (e) { if (e instanceof Away) return small('wifi-off', 'Your Mac did not answer', 'Look at the list before you start this again. It may have arrived.'); throw e }
  S.text.new = ''; S.pics.new = []; const f = $('#new'); if (f) f.value = ''; keepList(); S.tab = 'agents'; show(o.card, 'chat')
})
/// Takes one of the answers. No Face ID: nothing is in your folder before Keep. `seen` is what you follow now, so a late tap changes nothing newer.
const take = w => busy('take ' + w.id, async () => { const t = S.card.trail, o = await plain('take', { card: t.root, way: w.id, seen: t.now }); S.sheet = null; toast(`“${w.name}” it is. You can change your mind until you keep or toss.`, 'check'); swap(o.card) })
const goOn = w => busy('go ' + w.id, async () => { const t = S.card.trail; await plain('go', { card: t.root, way: w.id, seen: t.now }); toast('It goes on', 'check') })
// A message keeps its number when you try again, so the Mac can never take it twice.
/// The Mac says which messages it has. One that got there although the answer was lost is not "Not sent".
const arrived = m => !!(S.card && S.card.id === m.card && S.card.got && S.card.got.includes(m.n))
async function post(m) {
  m.state = 'send'; draw(); try { const o = await call('/api/send', { n: m.n, at: secs(), card: m.card, text: m.text, photos: m.photos }); m.state = o.mail; m.done = true; if (o.again || S.open !== m.card || arrived(m)) S.out = S.out.filter(x => x !== m) } catch (e) { m.state = 'fail'; m.why = e instanceof Away ? '' : e.message; if (e instanceof Away) S.net = 'off' } keepList(); draw()
}
function send() { const c = S.open, t = (S.text[c] || '').trim(), e = $('#msg'); if (!t || !S.card) return; const m = { n: id(), card: c, text: t, photos: (S.pics[c] || []).map(p => p.id) }; S.out.push(m); S.text[c] = ''; S.pics[c] = []; if (e) e.value = ''; draw(); post(m); bottom(true) }
/// Made smaller here, so it goes quickly. The Mac writes it again without place and camera.
function choose(k) {
  const i = h('input', { type: 'file', accept: 'image/*', multiple: true }); i.onchange = () => busy('photo', async () => {
    for (const f of [...i.files].slice(0, 4 - (S.pics[k] || []).length)) { const u = URL.createObjectURL(f), g = new Image(); g.src = u; try { await g.decode() } catch { throw new Error('This photo could not be read.') } const z = Math.min(1, 1800 / Math.max(g.naturalWidth, g.naturalHeight)), c = document.createElement('canvas'); c.width = Math.round(g.naturalWidth * z); c.height = Math.round(g.naturalHeight * z); c.getContext('2d').drawImage(g, 0, 0, c.width, c.height); const b = await new Promise(r => c.toBlob(r, 'image/jpeg', .86)), o = await call('/api/photo', b, true); S.pics[k] = [...(S.pics[k] || []), { id: o.id, url: u }]; draw() }
  }); i.click()
}
async function changes(open) {
  const c = S.card; if (!c || !c.files || !['done', 'failed', 'kept', 'tossed'].includes(c.state)) { S.diff = null; return } if (!open && S.diff && S.diff.id === c.id && (S.diff.stamp === c.stamp || S.diff.state === 'load')) return
  const opened = open || []; S.diff = { ...(open ? S.diff : {}), id: c.id, stamp: c.stamp, state: open ? 'ok' : 'load', open: opened }
  try { const d = await call(`/api/diff?id=${encodeURIComponent(c.id)}&open=${opened.join(',')}`); if (S.open === c.id) { S.diff = { id: c.id, stamp: d.stamp, state: 'ok', files: d.files, open: opened }; draw(); if (S.card && S.card.stamp !== d.stamp) changes() } } catch { if (S.open === c.id && !open) { S.diff = { id: c.id, stamp: c.stamp, state: 'bad' }; draw() } }
}
async function out(what) { if (S.outs[what] !== undefined) { delete S.outs[what]; return draw() } S.outs[what] = null; draw(); try { S.outs[what] = (await call(`/api/more?id=${encodeURIComponent(S.open)}&what=${what}`)).text } catch (e) { delete S.outs[what]; trouble(e) } draw() }
const worker = async () => { const p = window.trustedTypes && trustedTypes.createPolicy('irbis', { createScriptURL: s => { if (s === '/sw.js') return s; throw new Error('no') } }); if (navigator.serviceWorker) await navigator.serviceWorker.register(p ? p.createScriptURL('/sw.js') : '/sw.js') }
/// Never waits forever for something iOS does not answer.
const soon = (p, why) => Promise.race([p, new Promise((_, no) => setTimeout(() => no(new Error(why)), 20000))])
const canPush = () => 'Notification' in window && 'PushManager' in window && !!navigator.serviceWorker
const push = () => busy('push', async () => {
  if (await Notification.requestPermission() !== 'granted') { S.later = true; return small('bell', 'Notifications are off', 'Allow them for Irbis in your iPhone’s Settings, under Notifications.') } const r = await soon(navigator.serviceWorker.ready, 'Notifications are not ready yet. Close Irbis and open it again.'), key = from64(S.me.vapid); let s = await r.pushManager.getSubscription()
  if (s && to64(s.options.applicationServerKey || new ArrayBuffer(0)) !== S.me.vapid) { await s.unsubscribe(); s = null } s = s || await soon(r.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: key }), 'Your iPhone got no answer from Apple about notifications. Try again later, in Settings.')
  await call('/api/push', { n: id(), at: secs(), place: { endpoint: s.endpoint, p256dh: to64(s.getKey('p256dh')), auth: to64(s.getKey('auth')) } }); S.later = true; keepList(); toast('Notifications are on', 'check')
})
const mute = k => busy('mute', async () => { const m = S.me.mute || [], l = m.includes(k) ? m.filter(x => x !== k) : [...m, k]; await call('/api/push', { n: id(), at: secs(), mute: l }); S.me = { ...S.me, mute: l } })

// ---- pieces ----

/// `code`, **bold** and blocks from an answer, as real elements around plain text.
function text(t, cls = '') {
  const e = h('div', { class: 'tx ' + cls }); for (const part of String(t).split(/(```[\s\S]*?(?:```|$))/)) { if (!part.trim()) continue; if (part.startsWith('```')) { e.append(h('pre', null, part.replace(/^```[^\n]*\n?|\n?```$/g, ''))); continue }
    for (const p of part.trim().split(/\n{2,}/)) e.append(h('p', null, p.split(/(`[^`\n]+`|\*\*[^*\n]+\*\*)/).map(s => /^`[^`]+`$/.test(s) ? h('code', null, s.slice(1, -1)) : /^\*\*[^*]+\*\*$/.test(s) ? h('b', null, s.slice(2, -2)) : s.split('\n').flatMap((l, i) => i ? [h('br'), l] : [l])))) } return e
}
const btn = (t, p, f, k) => h('button', { type: 'button', class: p, onclick: f, disabled: (k && S.busy !== '' ) || (k && S.net === 'off'), 'aria-busy': k && S.busy === k }, k && S.busy === k ? h('span', { class: 'ring' }) : null, t)
const plus = c => [c.add ? h('u', { class: 'add' }, '+' + c.add) : null, c.del ? h('u', { class: 'del' }, '−' + c.del) : null]
const dot = c => h('i', { class: c.state === 'working' ? 'dot spin' : 'dot ' + c.tone })
/// The agent's cub: it reads, hops, smiles or sleeps like the one on the Mac. A Mac from before there were cubs sends none, and one can turn them off.
const cats = ['snow-leopard', 'black-panther', 'tiger', 'lynx', 'clouded-leopard', 'cheetah', 'puma', 'white-tiger'], cubbed = c => cats.includes(c.cub) && !(S.me && S.me.cubs === false)
const cub = c => h('i', { class: `cub ${['works', 'asks', 'happy', 'sad', 'sleeps'].includes(c.pose) ? c.pose : 'sits'}`, 'aria-hidden': 'true' }, h('i', { class: 'den' }, h('i', { class: 'cat ' + c.cub })), h('i', { class: 'lamp ' + (c.state === 'working' ? 'blue' : c.tone) }))
function status() { return h('span', { class: 'live ' + (S.net === 'off' ? 'off' : S.net === 'on' ? '' : 'wait'), role: 'status' }, h('i'), S.net === 'off' ? 'Offline' : S.net === 'on' ? S.me && S.me.mac || 'Mac' : 'Connecting') }
const brand = () => h('header', { class: 'top' }, h('div', { class: 'brand', 'aria-label': 'Irbis' }, ic('mark', 'mk'), ic('word', 'wd')), status())
const tabs = () => h('nav', { class: 'tabs' }, [['agents', 'Agents', 'bot'], ['new', 'New task', 'square-pen'], ['settings', 'Settings', 'settings']].map(([k, n, i]) => h('button', { type: 'button', class: S.tab === k ? 'on' : '', 'aria-current': S.tab === k ? 'page' : null, onclick: () => tab(k) }, ic(i), h('span', null, n))))
const away = () => S.net === 'off' ? h('div', { class: 'ban', key: 'away', role: 'alert' }, ic('wifi-off'), h('div', null, h('b', null, 'Your Mac can’t be reached'), h('small', null, `It may be asleep, or Irbis is closed.${S.seen ? ' Last seen ' + clock(S.seen) : ''}`))) : null
const thumbs = (k, more) => h('div', { class: 'pics' }, (S.pics[k] || []).map(p => h('div', { key: p.id }, h('img', { src: p.url, alt: 'Photo you added' }), h('button', { type: 'button', class: 'rm', 'aria-label': 'Remove photo', onclick: () => { S.pics[k] = S.pics[k].filter(x => x !== p); draw() } }, ic('x', 's14')))), more)

// ---- pages ----

function agents() {
  const l = S.list, group = g => l.filter(c => c.group === g); if (!l) return [brand(), h('main', { key: 'load', 'aria-busy': 'true' }, away(), h('div', { class: 'sk h' }), [1, 2, 3, 4].map(n => h('div', { class: 'skr' }, h('i', { class: 'dot' }), h('div', null, h('div', { class: 'sk w' + n }), h('div', { class: 'sk t w' + (5 - n) }))))), tabs()]
  const lost = S.out.filter(m => m.state === 'fail'), head = (t, n) => h('h2', null, t, h('em', null, n))
  if (!l.length && S.net !== 'off') return [brand(), h('main', { class: 'mid', key: 'none' }, h('span', { class: 'fid br' }, ic('bot', 's44')), h('h1', null, 'No agents yet'), h('p', null, 'Start one here, or point at something on your Mac.'), btn('New task', 'p', () => tab('new'))), tabs()]
  const row = c => h('div', { class: cubbed(c) ? 'row far' : 'row', role: 'button', tabindex: 0, key: c.id, onclick: () => show(c.id), onkeydown: e => e.key === 'Enter' && show(c.id) }, cubbed(c) ? cub(c) : dot(c), h('div', { class: 'g' }, h('b', null, c.title), h('small', null, logo(c.model), h('span', null, c.group === 'working' ? c.action || 'Working' : c.word + (c.files ? ' · ' + count(c.files, 'file') : '') + (c.group === 'done' && c.end ? ' · ' + ago(c.end) : '')))), h('span', { class: 'rt' }, c.state === 'working' && c.start ? h('span', { 'data-t': c.start }, span(secs() - c.start)) : c.group === 'ready' ? plus(c) : null))
  const ask = c => { const cmd = ['permission', 'rerun', 'site'].includes(c.ask.kind); const top = [h('small', null, logo(c.model), h('span', null, `${c.model.name} · ${c.project}`)), h('b', null, c.title)]; return h('div', { class: 'ask br', key: c.id }, cubbed(c) ? h('div', { class: 'whose' }, cub(c), h('div', null, top)) : top, c.ask.text ? h('div', { class: 'cmd1' + (cmd ? '' : ' words') }, c.ask.text) : null, c.ways ? h('p', { class: 'or' }, c.ways.join(' or ')) : null, cmd ? h('div', { class: 'two' }, btn('Deny', '', () => deny(c.id, c.ask.id), 'deny'), btn('Review', 'p', () => review(c.id, c.ask.id))) : btn(c.ways && c.word !== 'Needs you' ? 'Choose' : c.ask.kind === 'question' ? 'Answer' : 'Decide', 'p big', () => show(c.id))) }
  const part = (g, t, f) => group(g).length ? h('div', { key: g }, head(t, group(g).length), group(g).map(f)) : null
  return [brand(), h('main', { key: 'list' }, away(), h('div', { class: S.net === 'off' ? 'faded' : '', key: 'all' }, part('needs', 'Needs you', ask), part('ready', 'Ready', row), part('working', 'Working', row), part('done', 'Done', row)), lost.length ? h('div', { key: 'lost' }, h('h2', null, 'Not sent'), h('div', { class: 'ch' }, lost.map(mail))) : null), tabs()]
}
const mail = m => [h('div', { class: 'me' + (m.state === 'sent' ? '' : ' wait'), key: m.n }, m.text), h('div', { class: 'ml', key: m.n + 's' }, m.state === 'fail' ? [ic('triangle-alert', 's14 red'), h('span', { class: 'red' }, m.why ? 'Not sent. ' + m.why : 'Not sent'), h('button', { type: 'button', onclick: () => post(m) }, 'Retry'), h('button', { type: 'button', 'aria-label': 'Remove this message', onclick: () => { S.out = S.out.filter(x => x !== m); keepList(); draw() } }, ic('x', 's14'))] : m.state === 'queued' ? 'Queued' : m.state === 'sent' ? 'Sent' : 'Sending')]

function agent() {
  const c = S.card, row = (S.list || []).find(x => x.id === S.open), o = c || row, chat = S.side === 'chat'
  const nav = h('header', { class: 'nav' }, h('button', { type: 'button', class: 'bk', 'aria-label': 'Back', onclick: () => { if (!S.mind) return leave(); S.mind = S.own = false; draw() } }, ic('chevron-left', 's24')), o && cubbed(o) ? cub(o) : null, h('div', null, h('b', null, o ? o.title : 'Agent'), o ? h('small', null, logo(o.model), h('span', null, o.model.name), h('span', { class: o.tone }, o.word), o.state === 'working' && o.start ? h('span', { 'data-t': o.start }, span(secs() - o.start)) : null) : null))
  const seg = h('div', { class: 'seg' + (chat ? ' r' : ''), role: 'tablist' }, [['result', 'Result'], ['chat', 'Chat']].map(([k, n]) => h('button', { type: 'button', role: 'tab', 'aria-selected': String(S.side === k), class: S.side === k ? 'on' : '', onclick: () => { S.side = k; draw(); if (k === 'chat') bottom(true) } }, n)))
  if (!c) return [nav, seg, h('main', { key: 'wait' }, away(), [1, 2, 3].map(n => h('div', { class: 'skr' }, h('div', null, h('div', { class: 'sk w' + n }), h('div', { class: 'sk t w' + (4 - n) })))))]
  if (forks(c)) return [nav, ...fork(c)]
  return [nav, seg, ...(chat ? talk(c) : result(c))]
}
function question(c, a = c.ask, send) {
  const all = a.questions.every(q => (S.answers[a.id + q.question] || '').trim())
  if (a.kind === 'question') return h('div', { class: 'q br', key: a.id }, a.questions.map((q, i) => { const k = a.id + q.question, v = S.answers[k] || ''; return [h('b', null, q.title || q.question), h('div', { class: 'ops' }, q.options.map(x => h('button', { type: 'button', class: v === x.label ? 'on' : '', 'aria-pressed': String(v === x.label), onclick: () => { S.answers[k] = x.label; const f = $('#q' + i); if (f) f.value = ''; draw() } }, x.label, x.note ? h('small', null, x.note) : null))), h('input', { id: 'q' + i, placeholder: q.options.length ? 'Or write your own' : 'Write your own', 'aria-label': 'Your own answer', enterkeyhint: 'done', oninput: e => { S.answers[k] = e.target.value; draw() } })] }), h('button', { type: 'button', class: 'p big', disabled: !all || S.busy || S.net === 'off', onclick: () => busy('answer', async () => { const l = Object.fromEntries(a.questions.map(q => [q.question, S.answers[a.id + q.question]])); if (send) await send(l); else await plain('answer', { ask: a.id, answers: l }); toast('Answered', 'check') }) }, 'Answer'))
  if (['stuck', 'budget'].includes(a.kind)) { const go = n => () => busy(n, () => plain('next', { ask: a.id, next: n })); return h('div', { class: 'q br', key: a.id }, h('b', null, a.reason || 'Paused'), h('div', { class: 'ops' }, btn(a.kind === 'stuck' ? 'Try another way' : 'Continue', 'on', go('go'), 'go'), btn('Wrap up', '', go('wrap'), 'wrap'), btn('Stop here', '', go('stop'), 'stop'))) }
  return h('div', { class: 'ask br', key: a.id }, h('small', null, logo(c.model), h('span', null, a.kind === 'rerun' ? 'Irbis wants to run' : a.kind === 'site' ? 'Wants to open' : 'Wants to run')), h('div', { class: 'cmd1', style: null }, a.command), a.mac ? h('p', { class: 'only' }, ic('laptop', 's16'), h('span', null, `${a.mac} Only your Mac can allow this.`)) : null, h('div', { class: a.mac ? '' : 'two' }, btn('Deny', '', () => deny(c.id, a.id), 'deny'), a.mac ? null : btn('Review', 'p', () => review(c.id, a.id))))
}

// ---- two answers ----

/// The question itself, for as long as you have not chosen, or when you change your mind.
const forks = c => !!c.trail && (S.mind || (c.id === c.trail.root && !c.trail.picked))
const looks = new Map()
/// The picture of an answer, or the first lines it changed. Asked for once, and kept only while Irbis is open.
function look(w) {
  if (!w.look) return null; const k = w.id + ' ' + w.v, had = looks.get(k); if (had && !(had.bad && Date.now() - had.bad > 4000 && S.net === 'on')) return had; const o = {}; looks.set(k, o)
  for (const [old, x] of looks) { if (looks.size <= 12) break; if (x.url) URL.revokeObjectURL(x.url); looks.delete(old) }
  const at = '/api/look?id=' + encodeURIComponent(w.id); (async () => {
    if (w.look === 'lines') { o.lines = (await call(at)).lines; return } const u = URL.createObjectURL(new Blob([await call(at, undefined, true, true)], { type: 'image/jpeg' })), g = new Image(); g.src = u; await g.decode(); o.tall = g.naturalHeight > g.naturalWidth; o.url = u
  })().catch(e => { if (e.o && e.o.mac) o.why = e.o.mac; else o.bad = Date.now() }).then(draw); return o
}
const code = l => l.map(([k, t]) => k === 'f' ? h('b', null, t) : h('span', { class: k }, t || ' '))
function seen(w, x) {
  const live = ['working', 'queued'].includes(w.state); if (x && x.url) return h('button', { type: 'button', class: 'look', 'aria-label': `${w.name}, full size`, onclick: () => { S.sheet = { kind: 'big', at: w.id }; draw() } }, h('img', { src: x.url, alt: '' }))
  if (x && x.lines) return h('button', { type: 'button', class: 'look code', 'aria-label': `${w.name}, all changes`, onclick: () => show(w.id) }, code(x.lines)); if (x && !x.why && !x.bad) return h('div', { class: 'look sk' })
  return h('div', { class: 'look none' }, x && x.why ? [ic('laptop'), h('span', null, x.why + ' Look at it on your Mac.')] : x ? 'This could not be loaded.' : live ? [h('i', { class: 'dot spin' }), w.state === 'queued' ? 'Waits in line' : 'Not ready yet'] : w.state === 'needsMe' ? 'Not finished yet' : 'No changes to show')
}
function fork(c) {
  const t = c.trail, l = t.ways, x = l.map(look), tall = x.some(o => o && o.tall) && x.every(o => !o || !o.url || o.tall), off = S.busy || S.net === 'off'; let over = ''
  const way = (w, i) => {
    const mine = t.picked && w.id === t.now, head = w.over && w.over !== over ? h('p', { class: 'ov', key: 'over ' + w.over }, h('b', null, w.over), w.asks) : null; over = w.over || ''
    const go = w.yes ? btn('Answer it', 'p line', () => show(w.id)) : mine ? null : btn('Take it', (['red', 'gray'].includes(w.tone) && w.icon ? '' : 'p ') + 'line', () => take(w), 'take ' + w.id); if (go) go.setAttribute('aria-label', `${w.yes ? 'Answer' : 'Take'} ${w.name}. ${w.word}`)
    return [head, h('div', { class: 'way' + (mine ? ' on' : ''), key: w.id },
      h('div', { class: 'wh' }, h('button', { type: 'button', class: 'wn', 'aria-label': `${w.name}. ${w.word}. Look closer`, onclick: () => show(w.id) }, cubbed(w) ? cub(w) : null, h('span', null, h('b', null, w.name), h('small', { class: w.icon ? w.tone : '' }, w.icon ? ic(w.icon, 's14') : h('i', { class: 'dot spin' }), h('span', null, mine ? 'You follow this one' : w.word)))), tall ? null : go),
      seen(w, x[i]), w.line ? h('p', { class: 'wl' + (w.state === 'needsMe' ? ' yellow' : '') }, w.line) : null, h('p', { class: 'wf' }, w.ran ? h('span', { class: 'm' }, w.ran) : null, w.files ? h('span', null, plus(w)) : null, w.used ? h('span', null, w.used + ' tokens') : null, w.go ? h('button', { type: 'button', disabled: off, onclick: () => goOn(w) }, 'Continue it') : null), tall ? go : null)]
  }
  const one = t.questions && t.questions.length === 1, more = t.questions && (one ? [{ ...t.questions[0], title: 'Your own answer', options: t.questions[0].options.filter(o => t.untried.includes(o.label)) }] : t.questions)
  return [h('main', { key: 'fork ' + t.root }, away(), h('div', { class: 'fk', key: 'ask' }, h('h1', null, t.ask), t.lead ? h('p', null, t.lead) : null, h('p', { class: 'quiet' }, t.says + (t.used ? ` ${t.used} tokens extra.` : ''))),
    h('div', { class: 'ways' + (tall ? ' tall' : ''), key: 'ways' }, l.map(way)),
    S.own && more ? h('div', { key: 'own', class: 'else', id: 'own' }, question(c, { id: t.mark, kind: 'question', questions: more }, async a => { const o = await plain('answer', { card: t.root, ask: t.mark, seen: t.now, answers: a }); swap(o.card) })) : null,
    h('div', { class: 'two else', key: 'else' }, more && !S.own ? btn('Another answer', '', () => { S.own = true; draw(); requestAnimationFrame(() => requestAnimationFrame(() => { const e = $('#own'); if (e) e.scrollIntoView({ behavior: 'smooth', block: 'center' }) })) }) : null, S.mind ? btn('Back', '', () => { S.mind = S.own = false; draw() }) : btn('Toss', '', () => { S.sheet = { kind: 'toss' }; draw() })))]
}
/// Which answer this is, as long as you can still take another.
function path(c) {
  const t = c.trail; if (!t) return null; const w = t.ways.find(x => x.id === c.id), mine = c.id === t.now
  return h('div', { class: 'pa', key: 'path' }, h('div', null, h('small', null, t.ask), h('b', null, w ? w.name : 'Your own answer'), mine && t.note ? h('small', { class: 'why' }, t.note) : null), btn(mine ? 'Change my mind' : 'All answers', 'line', () => { if (mine) { S.mind = true; draw() } else leave() }))
}
/// One picture over the whole screen. The names below switch in place, so what differs jumps out.
function big(s, c, close) {
  const t = c && c.trail, l = t ? t.ways.filter(w => (looks.get(w.id + ' ' + w.v) || {}).url) : [], w = l.find(x => x.id === s.at) || l[0]; if (!w) return []
  return [h('div', { class: 'big1', key: 'big', role: 'dialog', 'aria-modal': 'true', 'aria-label': w.name }, h('div', { class: 'bh' }, h('div', null, h('b', null, w.name), h('small', { class: w.tone }, w.icon ? ic(w.icon, 's14') : null, w.word)), h('button', { type: 'button', class: 'bk', 'aria-label': 'Close', onclick: close }, ic('x', 's24'))),
    h('div', { class: 'pan' + (s.near ? ' near' : ''), onclick: () => { s.near = !s.near; draw() } }, h('img', { src: looks.get(w.id + ' ' + w.v).url, alt: w.line || w.name })),
    h('div', { class: 'bf' }, l.length > 1 ? h('div', { class: 'sw', role: 'tablist' }, l.map(x => h('button', { type: 'button', role: 'tab', class: x === w ? 'on' : '', 'aria-selected': String(x === w), onclick: () => { s.at = x.id; draw() } }, x.name))) : null, w.id === t.now ? btn('You follow this one', 'big', close) : w.yes ? btn('Answer it', 'p big', () => { S.sheet = null; show(w.id) }) : btn('Take this one', 'p big', () => take(w), 'take ' + w.id)))]
}
function proof(c) {
  const p = c.proof, l = []; if (p) {
    const tile = (n, r, bad, on, key) => h('button', { type: 'button', onclick: () => r && out(key) }, h('small', null, n), h('b', { class: r ? bad ? 'red' : 'green' : 'gray' }, r ? ic(bad ? 'x' : 'check', 's18') : null, r ? r.late ? 'Too long' : bad ? 'Fails' : 'Passes' : on ? 'Running' : 'Not yet'), h('em', null, r && !r.late ? 'Exit ' + r.exit : ' '))
    l.push(h('div', { class: 'pf' }, tile('Before', p.before, !p.before || p.before.exit !== 0 || p.state !== 'notReproduced', p.state === 'before', 'before'), h('div', { class: p.state === 'fixed' ? 'br' : '', key: 'after' }, tile('After', p.after, p.state !== 'fixed', p.state === 'after', 'after'))), p.command ? h('p', { class: 'cmdl' }, ic('terminal', 's16'), p.command) : null, p.note ? h('p', { class: 'tip' + (p.state === 'notReproduced' ? ' orange' : '') }, p.state === 'notReproduced' ? 'Couldn’t reproduce. ' + p.note : p.note) : null, ['before', 'after'].map(shown))
  }
  const k = c.check; if (k && c.kind !== 'explain' && (!p || k.state !== 'none')) l.push(k.state === 'none' ? h('p', { class: 'tip' }, ic('circle-question-mark', 's16'), 'Not verified' + (k.note ? '. ' + k.note : '')) : h('button', { type: 'button', class: 'st', onclick: () => k.state !== 'running' && out('check') }, ic(k.state === 'passed' ? 'check' : k.state === 'failed' ? 'x' : 'terminal', 's16 ' + (k.state === 'passed' ? 'green' : k.state === 'failed' ? 'red' : '')), h('span', { class: 'm' }, k.command), k.state === 'passed' ? 'Check passed' : k.state === 'failed' ? 'Check failed' : 'Checking'), shown('check'), k.before ? h('p', { class: 'tip' }, 'This check also failed before the change.') : null)
  return l
}
const shown = k => S.outs[k] === undefined ? null : h('pre', { class: 'out', key: 'out ' + k }, S.outs[k] === null ? 'Loading' : S.outs[k])
function marked(t, m) { const l = []; let at = 0; const c = [...t]; for (const [a, b] of m || []) { l.push(c.slice(at, a).join(''), h('mark', null, c.slice(a, b).join(''))); at = b } l.push(c.slice(at).join('')); return l }
function diff(c) {
  const d = S.diff; if (['working', 'needsMe', 'queued'].includes(c.state)) return c.paths.length ? [h('h2', null, 'Changed so far', h('em', null, count(c.paths.length, 'file'))), c.paths.map(f => h('p', { class: 'cmdl', key: f.path }, ic('file-code', 's16'), f.path))] : null
  if (!c.files) return null; const head = h('h2', null, 'Changes', h('em', null, count(c.files, 'file'))); if (!d || d.state === 'load') return [head, h('div', { class: 'sk w1' }), h('div', { class: 'sk t w3' })]; if (d.state === 'bad') return [head, h('p', { class: 'tip' }, 'The changes could not be loaded.'), btn('Try again', 'line', () => { S.diff = null; changes(); draw() })]
  const total = d.files.reduce((n, f) => n + f.lines.length, 0)
  return [head, d.files.map(f => { const k = 'f ' + f.path, open = S.folds[k] === undefined ? total <= 160 : S.folds[k]; return h('div', { class: 'df', key: k }, h('button', { type: 'button', class: 'fh' + (open ? ' open' : ''), 'aria-expanded': String(open), onclick: () => { S.folds[k] = !open; draw() } }, ic('chevron-right', 's16'), h('b', null, f.path), plus(f)), open ? h('div', { class: 'dl' }, f.lines.map(l => l[0] === 'n' ? h('p', null, l[1]) : l[0] === 'f' ? h('button', { type: 'button', disabled: l[2] < 0, onclick: () => changes([...d.open, l[2]]) }, count(l[1], 'unchanged line')) : h('div', { class: l[0] }, h('i', null, l[1] || ''), h('s', null, l[0] === 'a' ? '+' : l[0] === 'd' ? '−' : ''), h('span', null, marked(l[2], l[3]))))) : null) })]
}
const stepIcon = { read: 'file-code', edit: 'square-pen', run: 'terminal', check: 'check', you: 'message-square', blocked: 'x' }
function result(c) {
  const live = ['working', 'queued', 'needsMe'].includes(c.state), tip = (t, k = '', i = 'triangle-alert') => h('p', { class: 'tip ' + k }, ic(i, 's16'), t), open = S.folds.steps === undefined ? live : S.folds.steps
  const go = live ? c.ask && ['stuck', 'budget'].includes(c.ask.kind) ? null : c.state === 'queued' ? null : [btn([ic('square', 's18'), 'Stop'], 'big', () => busy('stop', async () => { await plain('stop'); toast('Stopped') }), 'stop')] : c.state === 'kept' ? [btn([ic('undo-2'), 'Undo Keep'], 'big', () => busy('undo', async () => { await plain('undo'); toast('Undone. Your earlier files are back.', 'check') }), 'undo')]
    : c.state === 'tossed' ? null : c.trail && c.id !== c.trail.now ? [btn('Take this one', 'p big', () => take(c.trail.ways.find(w => w.id === c.id) || { id: c.id, name: 'This one' }), 'take ' + c.id)] : c.keepOnMac && c.state === 'done' ? h('p', { class: 'only' }, ic('laptop', 's16'), h('span', null, `${c.keepOnMac} Keep it on your Mac.`)) : [h('button', { type: 'button', class: 'sq', 'aria-label': 'Toss', disabled: S.busy || S.net === 'off', onclick: () => { S.sheet = { kind: 'toss' }; draw() } }, ic('trash-2')), c.state === 'done' && c.files && c.kind !== 'explain' ? btn([S.busy === 'keep' ? null : ic('scan-face'), 'Keep'], 'p big', keep, 'keep') : btn([ic('message-square'), 'Message'], 'big', () => { S.side = 'chat'; draw(); bottom(true); const e = $('#msg'); if (e) e.focus() })]
  return [h('main', { key: 'result ' + c.id }, away(), path(c), c.ask ? h('div', { key: 'ask', class: 'gap' }, question(c)) : null, proof(c), c.failure ? tip(c.failure, 'red') : null, c.answer ? text(c.answer, 'say') : c.summary && !live ? text(c.summary, 'say') : null, c.state === 'queued' ? tip('Waiting for a free place', '', 'moon') : null,
    c.conflicts.length ? tip('Nothing was changed. These files moved on since the agent started: ' + c.conflicts.join(', '), 'orange') : null, c.overlaps.length ? tip('Another agent also edits ' + c.overlaps.slice(0, 3).join(', '), 'orange') : null, diff(c), c.notices.map(n => tip(n, '', 'shield')),
    c.steps.length ? h('div', { key: 'steps' }, h('h2', { onclick: () => { S.folds.steps = !open; draw() }, role: 'button' }, 'Steps', h('em', null, c.steps.length), ic(open ? 'chevron-down' : 'chevron-right', 's16')), open ? c.steps.slice(-80).map(s => h('div', { key: 's' + s.n }, h('button', { type: 'button', class: `st ${s.k === 'said' ? 'said' : ''} ${s.bad ? 'red' : ''}`, onclick: () => s.more && out(String(s.n)) }, stepIcon[s.k] ? ic(s.k === 'check' && s.bad ? 'x' : stepIcon[s.k], 's16') : h('i', { class: 'dot gray' }), h('span', { class: ['run', 'check'].includes(s.k) ? 'm' : '' }, s.t), s.more ? ic(S.outs[s.n] === undefined ? 'chevron-right' : 'chevron-down', 's16') : null), shown(String(s.n)))) : null) : live ? h('p', { class: 'nt' }, h('i', { class: 'dot spin' }), c.action || 'Starting') : null), go ? h('div', { class: 'bar' }, go) : null]
}
function talk(c) {
  const live = ['working', 'queued'].includes(c.state), mine = S.out.filter(m => m.card === c.id), lastMe = c.chat.reduce((n, l, i) => l.k === 'you' && l.mail === 'sent' ? i : n, -1), k = S.open, over = ['kept', 'tossed'].includes(c.state), f = c.proof && ['fixed', 'partly', 'broken', 'unproven', 'notReproduced'].includes(c.proof.state)
  const lines = c.chat.map((l, i) => l.k === 'you' ? [h('div', { class: 'me new' + (l.mail === 'sent' ? '' : ' wait'), key: 'c' + i }, l.t), l.mail === 'queued' ? h('div', { class: 'ml', key: 'm' + i }, ic('moon', 's14'), c.state === 'queued' ? 'Queued, starts when there is a free place' : 'Queued, goes out when this run ends') : l.mail === 'held' ? h('div', { class: 'ml', key: 'm' + i }, 'Held, the agent stopped', btn('Send now', '', () => busy('held', () => plain('held')), 'held')) : i === lastMe ? h('div', { class: 'ml', key: 'm' + i }, 'Sent') : null] : l.k === 'agent' ? h('div', { class: 'ag new', key: 'c' + i }, text(l.t)) : h('p', { class: 'nt new' + (l.k === 'bad' ? ' red' : ''), key: 'c' + i }, l.t))
  const go = () => { S.side = 'result'; draw() }
  return [h('main', { key: 'chat ' + c.id, id: 'chat' }, away(), h('div', { class: 'ch' }, lines,
    !live && c.state !== 'needsMe' && f ? h('button', { type: 'button', class: 'card new', key: 'proof', onclick: go }, ic(c.proof.state === 'fixed' ? 'check' : 'triangle-alert', c.proof.state === 'fixed' ? 'green' : 'orange'), h('div', null, h('b', null, { fixed: 'Fixed', partly: 'Partly fixed', broken: 'Still broken' }[c.proof.state] || 'Not proven'), h('small', null, c.proof.state === 'fixed' ? `${c.proof.command} failed before, passes now` : c.proof.note || c.proof.command)), ic('chevron-right', 's18 gray')) : null,
    !live && c.state !== 'needsMe' && c.files && c.kind !== 'explain' ? h('button', { type: 'button', class: 'card new', key: 'files', onclick: go }, ic('file-code'), h('div', null, h('b', null, count(c.files, 'file')), h('small', null, plus(c), over ? c.word : '')), ic('chevron-right', 's18 gray')) : null,
    c.failure ? h('p', { class: 'nt red', key: 'fail' }, c.failure) : null, c.ask ? h('div', { key: 'ask' }, question(c)) : null, c.state === 'working' ? h('p', { class: 'nt', key: 'now' }, h('i', { class: 'dot spin' }), c.action || 'Working') : null, mine.map(mail))),
    h('button', { type: 'button', class: 'jump', id: 'jump', hidden: true, 'aria-label': 'To the newest', key: 'jump', onclick: () => bottom(true) }, ic('arrow-down')),
    over ? h('p', { class: 'hint', key: 'over', style: null }, '') : [(S.pics[k] || []).length ? h('div', { class: 'inpics', key: 'pics' }, thumbs(k)) : null, h('div', { class: 'inp', key: 'inp ' + k }, c.model.photos ? h('button', { type: 'button', class: 'ph', 'aria-label': 'Add a photo', disabled: S.busy || S.net === 'off' || (S.pics[k] || []).length > 3, onclick: () => choose(k) }, S.busy === 'photo' ? h('span', { class: 'ring' }) : ic('image', 's24')) : null, h('textarea', { id: 'msg', rows: 1, placeholder: 'Message', 'aria-label': 'Message', enterkeyhint: 'enter', oninput: e => { S.text[k] = e.target.value; keepList(); draw() } }), h('button', { type: 'button', class: 'go', 'aria-label': 'Send', disabled: !(S.text[k] || '').trim() || S.busy === 'photo', onclick: send }, ic('arrow-up')))]]
}
function task() {
  const m = S.me; if (!m) return [h('header', { class: 'top' }, h('h1', null, 'New task'), status()), h('main', null, away()), tabs()]; const t = S.task; if (!m.projects.some(p => p.id === t.project)) t.project = m.projects[0] ? m.projects[0].id : ''; if (!m.models.some(x => x.key === t.model)) t.model = (m.models.find(x => x.key === m.model) || m.models[0] || { key: '' }).key
  const p = m.projects.find(x => x.id === t.project), a = m.models.find(x => x.key === t.model); if (!p || !a) return [h('header', { class: 'top' }, h('h1', null, 'New task'), status()), h('main', { class: 'mid' }, h('span', { class: 'fid br' }, ic(p ? 'bot' : 'folder-git-2', 's44')), h('h1', null, p ? 'No agent is ready' : 'No projects yet'), h('p', null, p ? 'Sign in to one on your Mac, then come back.' : 'Open a project in Irbis on your Mac first. Then it shows up here.')), tabs()]
  if (!a.photos) S.pics.new = []
  return [h('header', { class: 'top' }, h('h1', null, 'New task'), status()), h('main', { key: 'new' }, away(), h('button', { type: 'button', class: 'fld', onclick: () => { S.sheet = { kind: 'project' }; draw() } }, ic('folder-git-2'), h('div', null, h('small', null, 'Project'), h('b', null, p.name)), ic('chevron-down', 's18 gray')), h('button', { type: 'button', class: 'fld', onclick: () => { S.sheet = { kind: 'model' }; draw() } }, logo(a, 'l20'), h('div', null, h('small', null, a.via ? 'Agent, via ' + a.via : 'Agent'), h('b', null, a.name)), ic('chevron-down', 's18 gray')),
    h('div', { class: 'area br' }, h('textarea', { id: 'new', placeholder: 'What should it do?', 'aria-label': 'What should it do?', oninput: e => { S.text.new = e.target.value; keepList(); draw() } }), a.photos ? thumbs('new', (S.pics.new || []).length < 4 ? h('button', { type: 'button', class: 'addp', 'aria-label': 'Add a photo', disabled: S.busy || S.net === 'off', onclick: () => choose('new') }, S.busy === 'photo' ? h('span', { class: 'ring' }) : ic('image')) : null) : null), h('p', { class: 'hint' }, ic('shield', 's18'), 'Runs in its own copy. Your files stay as they are until you press Keep.')),
    h('div', { class: 'bar up' }, h('button', { type: 'button', class: 'p big', disabled: !(S.text.new || '').trim() || S.busy || S.net === 'off', onclick: start }, S.busy === 'start' ? h('span', { class: 'ring' }) : ic('scan-face'), 'Start')), tabs()]
}
function settings() {
  const m = S.me || { mute: [] }, sw = (k, n) => { const on = m.push && !(m.mute || []).includes(k); return h('button', { type: 'button', role: 'switch', 'aria-checked': String(!!on), class: on ? 'on' : '', disabled: S.net === 'off' || !m.push, onclick: () => mute(k) }, n, h('span', { class: 'tg' })) }
  return [h('header', { class: 'top' }, h('h1', null, 'Settings')), h('main', { key: 'settings' }, h('div', { class: 'fld' }, ic('laptop'), h('div', null, h('b', null, m.mac || 'Mac'), h('small', null, S.net === 'on' ? `Connected · Irbis ${m.version}` : S.net === 'off' ? 'Can’t be reached' : 'Connecting')), h('i', { class: 'dot ' + (S.net === 'on' ? 'green' : 'gray') })),
    h('h2', null, 'Notify me when'), m.push ? h('div', { class: 'grp' }, sw('needs', 'An agent needs you'), sw('ready', 'A result is ready'), sw('failed', 'An agent fails')) : canPush() ? btn([S.busy === 'push' ? null : ic('bell'), 'Turn on notifications'], 'big', push, 'push') : h('p', { class: 'hint' }, 'Notifications need Irbis on your Home Screen.'), h('p', { class: 'hint' }, 'Notifications never contain code, commands or file names.'),
    h('h2', null, 'This phone'), h('div', { class: 'grp' }, m.passkey ? h('div', null, 'Face ID', h('em', null, 'Set up')) : h('button', { type: 'button', onclick: () => busy('face', passkey) }, 'Set up Face ID', ic('chevron-right', 's18 gray')), h('div', null, 'Reduce motion', h('em', null, 'Follows iPhone')), h('button', { type: 'button', class: 'red', disabled: S.net === 'off', onclick: () => { S.sheet = { kind: 'leave' }; draw() } }, 'Disconnect this phone'))), tabs()]
}

// ---- before the first agent ----

const mid = (icon, title, body, bar) => [h('main', { class: 'mid', key: title }, icon, h('h1', null, title), body), bar ? h('div', { class: 'bar col' }, bar) : null]
const app = () => h('span', { class: 'app' }, ic('mark')), face = () => h('span', { class: 'fid br' }, ic('scan-face', 's44'))
function first() {
  switch (S.at) {
    case 'boot': case 'joining': return [h('main', { class: 'mid', key: 'boot' }, app())]
    case 'home': return mid(app(), 'Put Irbis on your Home Screen', [h('ol', null, h('li', null, h('i', null, 1), 'Tap', ic('share', 's18'), 'Share', h('small', null, 'It can be in the menu by the address')), h('li', null, h('i', null, 2), 'Tap', ic('square-plus', 's18'), 'Add to Home Screen', h('small', null, 'It can be under View More')), h('li', null, h('i', null, 3), 'Open Irbis from there')), h('p', { class: 'hint' }, 'Ready for 10 minutes. After that, show a new code on your Mac.')])
    case 'waiting': return mid(h('span', { class: 'num br' }, S.number), 'Confirm on your Mac', h('p', null, 'Choose this number in Irbis on your Mac.'))
    case 'code': return mid(app(), 'Connect to your Mac', [S.error ? h('p', { class: 'red', role: 'alert' }, S.error) : null, h('p', null, 'In Irbis on your Mac, open Settings, Phone, and show a new code. Scan it with your iPhone’s camera, then add Irbis to your Home Screen again.')])
  }
  if (!S.me.passkey) return mid(face(), 'Use Face ID to approve', h('p', null, 'Allow, Keep and new tasks ask for it every time. The passkey stays with Apple and is only good for this Mac.'), [btn('Set up Face ID', 'p big', () => busy('face', passkey), 'face'), btn('Later', 'big', () => { S.skip = true; draw() })])
  return mid(h('span', { class: 'fid br' }, ic('bell', 's44')), 'Know when an agent needs you', h('p', null, 'You hear when one has a question, is ready or failed. Never with code, commands or file names in it.'), [btn('Turn on notifications', 'p big', push, 'push'), btn('Not now', 'big', () => { S.later = true; S.busy = ''; keepList(); draw() })])
}

// ---- sheets ----

function sheet() {
  const s = S.sheet, c = S.card; if (!s) return []; const close = () => { if (S.busy) return; S.sheet = null; draw() }, box = (cls, ...k) => [h('div', { class: 'veil', key: 'veil', onclick: close }), h('div', { class: 'sheet ' + cls, key: s.kind + (s.title || ''), role: 'dialog', 'aria-modal': 'true' }, h('div', { class: 'grab' }), ...k)]
  if (s.kind === 'say') return box('sm', ic(s.icon, 's30'), h('h1', null, s.title), h('p', null, s.text), btn('OK', 'big', close))
  if (s.kind === 'big') return big(s, c, close)
  if (s.kind === 'face') return box('sm', ic('scan-face', 's30'), h('h1', null, 'Set up Face ID first'), h('p', null, 'Allow, Keep and new tasks need it, so that only you can say yes.'), btn('Set up Face ID', 'p big', () => busy('face', async () => { await passkey(); S.sheet = null; toast('Face ID is set up', 'check') }), 'face'))
  if (s.kind === 'toss') return box('sm', ic('trash-2', 's30'), h('h1', null, 'Toss this?'), h('p', null, 'Your own files stay as they are. You can bring it back on your Mac for 7 days.'), btn('Toss', 'big warn', () => busy('toss', async () => { await plain('toss'); S.sheet = null; toast('Tossed') }), 'toss'), btn('Cancel', 'big', close))
  if (s.kind === 'leave') return box('sm', ic('smartphone', 's30'), h('h1', null, 'Disconnect this phone?'), h('p', null, 'To use it again, scan a new code on your Mac.'), btn('Disconnect', 'big warn', () => busy('leave', async () => { await call('/api/leave', {}); if (line) line.close(); forget(); S.at = 'code'; S.error = '' }), 'leave'), btn('Cancel', 'big', close))
  if (s.kind === 'project') return box('', h('div', { class: 'in2' }, S.me.projects.map(p => h('button', { type: 'button', class: 'opt', key: p.id, onclick: () => { S.task.project = p.id; keepList(); close() } }, ic('folder-git-2'), h('span', null, p.name), p.id === S.task.project ? ic('check') : null))))
  if (s.kind === 'model') return box('', h('div', { class: 'in2' }, S.me.models.map(m => h('button', { type: 'button', class: 'opt', key: m.key, onclick: () => { S.task.model = m.key; keepList(); close() } }, logo(m, 'l20'), h('span', null, m.name), m.via ? h('small', null, m.via) : null, m.key === S.task.model ? ic('check') : null))))
  const a = c && c.ask && c.ask.id === s.ask ? c.ask : s.saw; if (!a) return box('', h('div', { class: 'sk w1' }), h('div', { class: 'sk t w2' })); s.saw = a; const o = c || {}
  return box('br', h('div', { class: 'in2' }, h('small', { class: 'who' }, logo(o.model), a.kind === 'rerun' ? 'Irbis wants to run' : `${o.model ? o.model.name : 'An agent'} wants to ${a.kind === 'site' ? 'open' : 'run'}`), h('pre', { class: 'full' }, a.command), h('dl', null, h('dt', null, 'In'), h('dd', null, `${o.project}, this agent’s own copy`, h('small', null, o.folder)), a.reason ? [h('dt', null, 'Why'), h('dd', null, a.reason)] : null, a.risk ? [h('dt', null, 'Note'), h('dd', { class: 'yellow' }, a.risk)] : null, a.command.includes('[hidden]') ? [h('dt', null, 'Secret'), h('dd', null, 'A secret in this command is hidden here')] : null, a.kind === 'rerun' ? [h('dt', null, 'Again'), h('dd', null, 'Irbis runs exactly this once more after the fix, to compare')] : null)), h('p', { class: 'tm' }, s.ends ? '' : 'Checking'), h('button', { type: 'button', class: 'p big', disabled: !s.seal || S.busy, onclick: allow }, S.busy === 'allow' ? h('span', { class: 'ring' }) : ic('scan-face'), 'Allow once'), h('button', { type: 'button', class: 'big', disabled: S.busy, onclick: () => deny(o.id, s.ask) }, 'Deny'))
}
// A sheet follows the finger down and closes.
let from = null; document.addEventListener('touchstart', e => { const s = e.target.closest('.sheet'), i = e.target.closest('.in2'); from = s && !(i && i.scrollTop > 0) && !S.busy ? { y: e.touches[0].clientY, s } : null }, { passive: true })
document.addEventListener('touchmove', e => { if (!from) return; const d = Math.max(0, e.touches[0].clientY - from.y); from.d = d; from.s.style.transition = 'none'; from.s.style.animation = 'none'; from.s.style.transform = `translateY(${d}px)` }, { passive: true })
document.addEventListener('touchend', () => { if (!from) return; const { s, d } = from; from = null; if (!d) return; s.style.transition = 'transform .26s cubic-bezier(.2,.8,.2,1)'; if (d > 90) { s.style.transform = 'translateY(110%)'; setTimeout(() => { S.sheet = null; draw() }, 180) } else s.style.transform = '' })

// ---- drawing ----

let due = false, low = true
function draw() { if (due) return; due = true; requestAnimationFrame(() => { due = false; now() }) }
function now() {
  const chat = $('#chat'); low = !chat || chat.scrollHeight - chat.scrollTop - chat.clientHeight < 80; const at = S.at === 'app' && S.me && !S.open && ((!S.me.passkey && !S.skip) || (S.me.passkey && !S.me.push && !S.later && canPush() && Notification.permission !== 'denied')) ? 'first' : S.at, k = at !== 'app' ? 'first ' + S.at + (S.me && S.me.passkey ? 1 : 0) : S.open ? 'agent ' + S.open : 'tab ' + S.tab
  const body = at !== 'app' ? first() : S.open ? agent() : { agents, new: task, settings }[S.tab](), page = h('div', { class: 'page ' + S.move, key: k }, body); fill($('#app'), [page]); fill($('#over'), [...sheet(), S.toast ? h('div', { class: 'toast', key: 'toast' + S.toast[0], role: 'status' }, S.toast[1] ? ic(S.toast[1], 's18') : null, h('span', null, S.toast[0])) : ''].filter(Boolean)); if (!S.open) S.move = ''
  const n = $('#new'), m = $('#msg'); if (n && document.activeElement !== n && n.value !== (S.text.new || '')) n.value = S.text.new || ''; if (m && document.activeElement !== m && m.value !== (S.text[S.open] || '')) m.value = S.text[S.open] || ''
  const c = $('#chat'); if (c && low) bottom(); if (c) c.onscroll = () => { const j = $('#jump'); if (j) j.hidden = c.scrollHeight - c.scrollTop - c.clientHeight < 300 }; tick()
}
function bottom(force) { requestAnimationFrame(() => { const c = $('#chat'); if (c && (force || low)) c.scrollTop = c.scrollHeight }) }
// The keyboard covers the page instead of making it smaller, so the page is told how tall it is.
// With the keyboard up, only a part of the page is visible, and iOS may move that part. Irbis fills exactly what is visible.
// Compared with the page, not with innerHeight: in a Home Screen app that one shrinks too (seen on iOS 27.3).
const view = () => { const v = window.visualViewport; if (!v) return; const a = $('#app'), keys = v.height < document.documentElement.clientHeight - 24; a.classList.toggle('keys', keys); a.style.setProperty('--h', keys ? v.height + 'px' : '100%'); if (keys) scrollTo(0, 0); a.style.top = keys ? Math.max(0, v.pageTop) + 'px' : ''; if (keys && low) bottom() }; if (window.visualViewport) { visualViewport.addEventListener('resize', view); visualViewport.addEventListener('scroll', view) }

/// The way in through the relay. The key travels behind the #, which browsers never send to a server.
async function arrive() {
  const k = /^#([kh])=([\w-]{43})\.([\w-]{43})\.([\w-]{16,64})$/.exec(location.hash), a = (/^#a=([\w-]{1,80})$/.exec(location.hash) || [])[1]; if (a) history.replaceState(null, '', '/')
  if (navigator.serviceWorker) navigator.serviceWorker.addEventListener('message', e => { if (e.data && e.data.open && S.at === 'app') show(e.data.open) }); recall(); draw(); worker().catch(() => {}); const away = why => { S.at = 'code'; S.error = why; draw() }
  if (!Relay.able) return away('Irbis needs iOS 17 or newer.')
  if (k && k[1] === 'k') {
    // First in Safari, which shares nothing with the Home Screen. It trades the code for one that the Home Screen may use, and keeps nothing.
    const here = installed(); try { await Relay.use(k[2], k[3], here); const o = await call('/api/pair', { code: k[4], app: here }); if (here) { history.replaceState(null, '', '/'); S.at = 'waiting'; S.number = o.number; connect(); return draw() } history.replaceState(null, '', `/#h=${k[2]}.${k[3]}.${o.hand}`); Relay.close(); S.at = 'home'; return draw() } catch (e) { history.replaceState(null, '', '/'); return away(e.message) }
  }
  if (k && !installed()) { S.at = 'home'; return draw() }
  const old = await Relay.load(k && k[2], k && k[3]); if (old) try { await call('/api/hello'); S.at = 'app'; if (a) show(a); else connect(); return draw() } catch (e) {
    if (e instanceof Away) { if (S.list) { S.at = 'app'; S.net = 'off'; draw(); again = setTimeout(connect, 3000); return } S.at = 'app'; S.net = 'off'; S.list = []; S.me = S.me || { passkey: true, push: true, projects: [], models: [] }; draw(); again = setTimeout(connect, 3000); return }
    if (e.o && e.o.number) { S.at = 'waiting'; S.number = e.o.number; connect(); return draw() }
  }
  if (S.me) forget(); if (!k) return away('')
  S.at = 'joining'; draw(); try { await Relay.use(k[2], k[3], true); const o = await call('/api/join', { hand: k[4] }); S.at = 'waiting'; S.number = o.number; connect() } catch (e) { await Relay.forget(); return away(e.message) } draw()
}
document.addEventListener('DOMContentLoaded', arrive)
// A new code scanned while the page is open changes only this part, and Safari does not load the page again for it.
addEventListener('hashchange', () => { if (/^#k=/.test(location.hash)) location.reload(); const a = /^#a=([\w-]{1,80})$/.exec(location.hash); if (a) { history.replaceState(null, '', '/'); if (S.at === 'app') show(a[1]) } })

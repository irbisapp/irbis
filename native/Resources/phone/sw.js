'use strict'
// Keeps the page itself on the phone, so Nokto opens and can say that the Mac is offline. Nothing about your agents is stored here.
const shelf = 'nokto-1', files = ['/', '/app.js', '/app.css', '/Geist-Regular.ttf', '/Geist-Medium.ttf', '/GeistMono-Regular.ttf', '/icon-180.png', '/logos/claude.svg', '/logos/gemini.svg', '/logos/openai.svg', '/logos/minimax.svg', '/logos/deepseek.png']
self.addEventListener('install', e => e.waitUntil(caches.open(shelf).then(c => c.addAll(files)).then(() => self.skipWaiting())))
self.addEventListener('activate', e => e.waitUntil(caches.keys().then(l => Promise.all(l.filter(k => k !== shelf).map(k => caches.delete(k)))).then(() => self.clients.claim())))
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url); if (e.request.method !== 'GET' || u.origin !== location.origin || !files.includes(u.pathname)) return
  e.respondWith((async () => {
    const c = await caches.open(shelf), old = await c.match(u.pathname), stop = new AbortController(), t = setTimeout(() => old && stop.abort(), 2500)
    try { const r = await fetch(u.pathname + u.search, { signal: stop.signal, credentials: 'same-origin', cache: 'no-cache' }); if (r.ok && !u.search) c.put(u.pathname, r.clone()); return r.status >= 500 && old ? old : r } catch (x) { if (old) return old; throw x } finally { clearTimeout(t) }
  })())
})
// The words come from Nokto and are always the same few. iPhones with iOS 18.4 can show them without this.
self.addEventListener('push', e => {
  let n = {}; try { n = e.data.json().notification } catch {}
  e.waitUntil(self.registration.showNotification(n.title || 'Nokto', { body: n.body || 'Something is new', tag: n.tag, icon: '/icon-180.png', data: { to: n.navigate } }))
})
self.addEventListener('notificationclick', e => {
  e.notification.close(); let id = '', far = false; try { const u = new URL(e.notification.data.to); far = u.hash.startsWith('#a='); id = u.searchParams.get('a') || (far ? u.hash.slice(3) : '') } catch {}
  e.waitUntil((async () => { const l = await self.clients.matchAll({ type: 'window' }); if (l[0]) { l[0].postMessage({ open: id }); return l[0].focus() } return self.clients.openWindow((far ? '/#a=' : '/?a=') + encodeURIComponent(id)) })())
})

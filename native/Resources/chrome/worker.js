// Runs only when you press the button or its shortcut. Chrome gives it the page you are on, and only then.
const local = u => /^https?:$/.test(u.protocol) && (['localhost', '127.0.0.1', '[::1]', '0.0.0.0'].includes(u.hostname) || u.hostname.endsWith('.localhost'));
// Chrome starts Irbis's own program for this extension and no other. Nothing goes over the network.
const ask = m => new Promise(done => chrome.runtime.sendNativeMessage('dev.rithik.nokto', m, a => { const e = chrome.runtime.lastError; done(e ? { ok: false, why: 'missing', text: e.message } : a) }));
const popup = async (tab, why) => { await chrome.storage.session.set({ why, tab: tab.id, url: tab.url || '' }); await chrome.action.setPopup({ popup: 'popup.html' }); try { await Promise.race([chrome.action.openPopup(), new Promise(r => setTimeout(r, 1000))]) } catch {} finally { await chrome.action.setPopup({ popup: '' }) } };

async function start(tab) {
  const { token, sites = [] } = await chrome.storage.local.get(['token', 'sites']); let u; try { u = new URL(tab.url) } catch {}
  if (!token) return popup(tab, 'pair');
  if (!u || !/^https?:$/.test(u.protocol)) return popup(tab, 'page');
  if (!local(u) && !sites.includes(u.origin)) return popup(tab, 'site');
  const a = await ask({ do: 'hello', token }); if (!a.ok) { if (a.why === 'pair') await chrome.storage.local.remove('token'); return popup(tab, a.why || 'closed') }
  try { await chrome.scripting.executeScript({ target: { tabId: tab.id }, files: ['tools.js', 'point.js'] }) } catch { return popup(tab, 'page') }
}
chrome.action.onClicked.addListener(start);

// The part of the window you pointed at, with a little room around it.
async function picture(windowId, [x, y, w, h], width) {
  const all = await createImageBitmap(await (await fetch(await chrome.tabs.captureVisibleTab(windowId, { format: 'png' }))).blob()), k = all.width / width, left = Math.max(0, (x - 16) * k), top = Math.max(0, (y - 16) * k), right = Math.min(all.width, (x + w + 16) * k), bottom = Math.min(all.height, (y + h + 16) * k);
  if (right - left < 1 || bottom - top < 1) return null; const c = new OffscreenCanvas(right - left, bottom - top); c.getContext('2d').drawImage(all, -left, -top);
  const b = new Uint8Array(await (await c.convertToBlob({ type: 'image/png' })).arrayBuffer()); let s = ''; for (let i = 0; i < b.length; i += 32768) s += String.fromCharCode(...b.subarray(i, i + 32768)); return btoa(s)
}
chrome.runtime.onMessage.addListener((m, from, answer) => {
  const own = (from.url || '').startsWith(chrome.runtime.getURL('')); // its own small window, not a page
  (async () => {
    if (own && m.pair) { const a = await ask({ do: 'pair', code: m.pair }); if (a.ok) await chrome.storage.local.set({ token: a.token }); return a }
    if (own && m.start) { await start(await chrome.tabs.get(m.start)); return { ok: true } }
    if (!own && m.element && from.tab) {
      const { token } = await chrome.storage.local.get('token'); let image = null; const shoot = () => picture(from.tab.windowId, m.element.rect, m.element.size[0]);
      try { image = await shoot() } catch { await new Promise(r => setTimeout(r, 1000)); try { image = await shoot() } catch {} } // Chrome allows two pictures a second
      const { selector, tag, label, text, html, styles, size, scroll } = m.element; return ask({ do: 'send', token, element: { url: from.tab.url, selector, tag, label, text, html, styles, size, scroll }, image })
    }
    return { ok: false }
  })().then(answer, e => answer({ ok: false, text: String(e.message || e) })); return true
});

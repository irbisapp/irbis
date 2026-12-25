// Runs with the page. Tells Nokto what the console says and which requests fail.
(() => {
  const h = window.webkit && window.webkit.messageHandlers.noktoLog; if (!h) return; const post = h.postMessage.bind(h);
  const show = v => { try { if (v instanceof Error) return v.stack && v.stack.includes(v.message) ? v.stack : `${v.name}: ${v.message}`; if (typeof v === 'string') return v; if (v instanceof Element) return `<${v.tagName.toLowerCase()}>`; const s = JSON.stringify(v); return s === undefined ? String(v) : s } catch { return String(v) } };
  const words = a => { let f = a[0], r = a.slice(1); if (typeof f === 'string' && /%[sdifoOc]/.test(f)) { f = f.replace(/%([sdifoOc])/g, (m, k) => { if (!r.length) return m; const v = r.shift(); return k === 'c' ? '' : show(v) }); return [f, ...r.map(show)].join(' ') } return a.map(show).join(' ') };
  const send = (kind, text, source) => { try { post({ kind, text: String(text).slice(0, 8000), source: source || '' }) } catch {} };
  for (const [k, n] of [['error', 'error'], ['warn', 'warn'], ['log', 'log'], ['info', 'log']]) { const old = console[k]; console[k] = function (...a) { send(n, words(a)); return old.apply(this, a) } }
  addEventListener('error', e => { const t = e.target; if (t && t !== window && (t.src || t.href)) send('network', `Could not load ${t.src || t.href}`); else send('error', e.error ? `${e.error.name || 'Error'}: ${e.error.message}` : e.message, e.filename ? `${e.filename}:${e.lineno}` : '') }, true);
  addEventListener('unhandledrejection', e => { const r = e.reason; send('error', r instanceof Error ? `${r.name}: ${r.message}` : `Unhandled rejection: ${show(r)}`) });
  const far = window.fetch; if (far) window.fetch = function (...a) { const u = a[0] && a[0].url || String(a[0]), m = (a[1] && a[1].method || a[0] && a[0].method || 'GET').toUpperCase(); return far.apply(this, a).then(r => { if (r.status >= 400) send('network', `${m} ${u} ${r.status}`); return r }, e => { if (e.name !== 'AbortError') send('network', `${m} ${u} failed: ${e.message}`); throw e }) };
  const X = XMLHttpRequest.prototype, open = X.open, go = X.send; X.open = function (m, u, ...r) { this.__nokto = `${String(m).toUpperCase()} ${u}`; return open.call(this, m, u, ...r) };
  X.send = function (...a) { this.addEventListener('loadend', () => { if (this.status >= 400) send('network', `${this.__nokto} ${this.status}`) }); this.addEventListener('error', () => send('network', `${this.__nokto} failed`)); return go.apply(this, a) };
})();

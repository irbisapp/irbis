// The overlay you point with. It sits in a closed box of its own, so the page can neither style nor press it.
(() => {
  if (window.nkPoint) return window.nkPoint(); const nk = window.nk, still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  const box = document.createElement('div'), root = box.attachShadow({ mode: 'closed' }); box.popover = 'manual'; box.style.cssText = 'all:initial;position:fixed;inset:0;width:100vw;height:100vh;margin:0;padding:0;border:0;background:none;z-index:2147483647;outline:none;cursor:crosshair'; box.tabIndex = -1;
  root.innerHTML = `<style>#b{position:fixed;pointer-events:none;background:rgba(76,141,255,.16);${still ? '' : 'transition:all .08s ease-out;'}display:none}
    #b i{position:absolute;width:10px;height:10px;border:0 solid #4c8dff}#b i:nth-child(1){left:-1px;top:-1px;border-width:2px 0 0 2px}#b i:nth-child(2){right:-1px;top:-1px;border-width:2px 2px 0 0}#b i:nth-child(3){left:-1px;bottom:-1px;border-width:0 0 2px 2px}#b i:nth-child(4){right:-1px;bottom:-1px;border-width:0 2px 2px 0}
    #h{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);max-width:80vw;box-sizing:border-box;padding:9px 17px;border-radius:10px;background:#2c2c2c;color:#a3a3a3;font:12px/18px -apple-system,sans-serif;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;box-shadow:0 6px 24px rgba(0,0,0,.35);pointer-events:none}#h b{color:#f5f5f5;font-weight:500}#h.bad{color:#ff6b6b}#h.good{color:#f5f5f5}</style><div id="b"><i></i><i></i><i></i><i></i></div><div id="h" role="status"><b>Click</b> or <b>Enter</b> to send it to Irbis. <b>↑</b> takes the part around it. <b>Esc</b> leaves.</div>`;
  const mark = root.getElementById('b'), hint = root.getElementById('h'), had = document.activeElement; let hot = null, inner = [], busy = false;
  const put = e => { hot = e; if (!e) { mark.style.display = 'none'; return } const [x, y, w, h] = nk.box(e); mark.style.cssText = `display:block;left:${x}px;top:${y}px;width:${w}px;height:${h}px` };
  const under = (x, y) => { box.style.pointerEvents = 'none'; const e = document.elementFromPoint(x, y); box.style.pointerEvents = 'auto'; return e };
  const off = () => { window.nkPoint = undefined; for (const [t, f] of on) removeEventListener(t, f, true); box.remove(); if (had && had.focus) had.focus({ preventScroll: true }) };
  const pick = async () => {
    if (busy || !hot || !hot.isConnected) return; busy = true; const { rect, ...d } = nk.tell(hot), width = innerWidth; box.style.visibility = 'hidden'; await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
    let a; try { a = await chrome.runtime.sendMessage({ element: { ...d, rect, size: [width, innerHeight], scroll: Math.round(scrollY) } }) } catch { a = { ok: false, text: 'The extension was updated. Reload this page.' } }
    box.style.visibility = 'visible'; mark.style.display = 'none'; box.style.pointerEvents = 'none'; hint.className = a.ok ? 'good' : 'bad'; hint.textContent = a.ok ? 'Sent to Irbis' : a.text || 'Irbis did not take it.'; setTimeout(off, a.ok ? 1500 : 4000)
  };
  const stop = e => { e.preventDefault(); e.stopImmediatePropagation() }, mine = e => e.target === box;
  const on = [
    ['mousemove', e => { if (busy) return; stop(e); if (e.isTrusted) { inner = []; put(under(e.clientX, e.clientY)) } }],
    ['click', e => { if (busy) return; stop(e); if (e.isTrusted && mine(e)) { if (!inner.length) put(under(e.clientX, e.clientY)); pick() } }],
    ...['pointerdown', 'pointerup', 'mousedown', 'mouseup', 'dblclick', 'contextmenu'].map(t => [t, e => { if (!busy && mine(e)) stop(e) }]),
    ['scroll', () => { if (hot && !busy) put(hot) }],
    ['keydown', e => { if (busy || !e.isTrusted) return; if (e.key === 'Escape') { stop(e); off() } else if (e.key === 'Enter') { stop(e); pick() } else if (e.key === 'ArrowUp') { stop(e); const p = hot && hot.parentElement; if (p) { inner.push(hot); put(p) } } else if (e.key === 'ArrowDown') { stop(e); if (inner.length) put(inner.pop()) } }]];
  for (const [t, f] of on) addEventListener(t, f, { capture: true, passive: false }); let modal = null; try { modal = [...document.querySelectorAll('dialog:modal')].pop() } catch {} (modal || document.documentElement).append(box); box.showPopover(); box.focus({ preventScroll: true }); window.nkPoint = off
})();

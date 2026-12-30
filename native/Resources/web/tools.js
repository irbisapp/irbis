// Runs apart from the page, in a world of its own. The page can neither see nor change any of this.
(() => {
  if (window.nk) return;
  const quote = s => '"' + s.replace(/["\\]/g, '\\$&').replace(/\n/g, '\\a ') + '"', only = s => { try { return document.querySelectorAll(s).length === 1 } catch { return false } };
  const seen = e => { const r = e.getBoundingClientRect(), s = getComputedStyle(e); return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none' && s.opacity !== '0' };
  const flat = s => (s || '').replace(/\s+/g, ' ').trim(), own = e => flat(e.innerText ?? e.textContent), secret = e => e.type === 'password' || /cc-|one-time|password/.test(e.autocomplete || '');
  const label = e => flat(e.getAttribute('aria-label')) || own(e).slice(0, 80) || flat(e.labels && e.labels[0] && e.labels[0].innerText) || flat(e.placeholder || e.title || e.alt) || flat(e.type === 'submit' || e.type === 'button' ? e.value : '') || flat(e.name);
  const sel = e => {
    if (e === document.body) return 'body'; if (e === document.documentElement) return 'html'; const tag = e.tagName.toLowerCase();
    for (const a of ['data-testid', 'data-test', 'data-cy', 'id', 'name', 'aria-label']) { const v = e.getAttribute(a); if (!v || v.length > 60 || (a === 'id' && /\d{4,}|^:|^radix/.test(v))) continue; const s = a === 'id' ? '#' + CSS.escape(v) : `${tag}[${a}=${quote(v)}]`; if (only(s)) return s }
    const p = e.parentElement; if (!p) return tag; const same = [...p.children].filter(x => x.tagName === e.tagName), me = same.length > 1 ? `${tag}:nth-of-type(${same.indexOf(e) + 1})` : tag, up = sel(p), s = up === 'body' || up === 'html' ? `${up} > ${me}` : `${up} > ${me}`; return s
  };
  const box = e => { const r = e.getBoundingClientRect(); return [r.x, r.y, r.width, r.height] };
  const looks = ['color', 'background-color', 'font', 'padding', 'margin', 'border', 'border-radius', 'display', 'gap', 'box-shadow', 'opacity'], dull = /^(none|normal|0px|auto|1|0px none .*|rgba\(0, 0, 0, 0\))$/;
  const tell = e => { const s = getComputedStyle(e); return { selector: sel(e), tag: e.tagName.toLowerCase(), label: label(e), text: own(e).slice(0, 2000), html: e.outerHTML.slice(0, 1500), rect: box(e), styles: looks.map(k => [k, s.getPropertyValue(k)]).filter(([, v]) => v && !dull.test(v)).map(([k, v]) => `${k}: ${v}`).join('; ') } };
  const buttons = 'a[href],button,input:not([type=hidden]),select,textarea,summary,[role=button],[role=link],[role=tab],[role=menuitem],[role=checkbox],[role=switch],[onclick],[contenteditable=true]';
  const find = w => {
    if (!/^text=/.test(w)) { let l; try { l = [...document.querySelectorAll(w)] } catch { throw new Error(`Not a CSS selector: ${w}. For words on the page use text=${w}`) } const e = l.find(seen) || l[0]; if (!e) throw new Error(`Nothing matches ${w}`); return e }
    const t = flat(w.slice(5).replace(/^["']|["']$/g, '')).toLowerCase(), hit = (l, f) => l.filter(seen).filter(e => f(label(e).toLowerCase()) || f(own(e).toLowerCase())), b = [...document.querySelectorAll(buttons + ',label')], all = [...document.body.querySelectorAll('*')];
    const e = hit(b, s => s === t)[0] || hit(all, s => s === t).pop() || hit(b, s => s.includes(t))[0] || hit(all, s => s.includes(t)).pop(); if (!e) throw new Error(`No visible text says "${w.slice(5)}"`); return e
  };
  const near = e => { const r = e.getBoundingClientRect(); if (r.top < 8 || r.bottom > innerHeight - 8 || r.left < 0 || r.right > innerWidth) e.scrollIntoView({ block: r.height > innerHeight ? 'start' : 'center', inline: 'nearest', behavior: 'instant' }) };
  const wait = ms => new Promise(r => setTimeout(r, ms));
  const calm = async () => { let last = performance.now(); const o = new MutationObserver(() => { last = performance.now() }); o.observe(document, { subtree: true, childList: true, attributes: true, characterData: true }); const end = last + 2500; while (performance.now() - last < 180 && performance.now() < end) await wait(30); o.disconnect(); if (document.fonts) await Promise.race([document.fonts.ready, wait(800)]) };
  const click = e => { if (e.disabled) throw new Error('It is disabled'); near(e); const r = e.getBoundingClientRect(), o = { bubbles: true, cancelable: true, composed: true, view: window, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2, button: 0, detail: 1 }; for (const [k, t] of [[PointerEvent, 'pointerover'], [MouseEvent, 'mouseover'], [PointerEvent, 'pointerdown'], [MouseEvent, 'mousedown']]) e.dispatchEvent(new k(t, o)); if (e.focus) e.focus({ preventScroll: true }); for (const [k, t] of [[PointerEvent, 'pointerup'], [MouseEvent, 'mouseup']]) e.dispatchEvent(new k(t, o)); if (e.click) e.click(); else e.dispatchEvent(new MouseEvent('click', o)) };
  const type = (e, t, enter) => {
    near(e); if (e.focus) e.focus({ preventScroll: true });
    if (e.tagName === 'SELECT') { const o = [...e.options].find(o => o.value === t || flat(o.text).toLowerCase() === flat(t).toLowerCase()); if (!o) throw new Error(`No choice says "${t}". Choices: ${[...e.options].map(o => flat(o.text)).join(', ')}`); e.value = o.value }
    else if (e.isContentEditable) e.textContent = t; else if ('value' in e && !e.readOnly && !e.disabled) e.value = t; else throw new Error('It cannot be typed in');
    e.dispatchEvent(new InputEvent('input', { bubbles: true, composed: true, data: t, inputType: 'insertText' })); e.dispatchEvent(new Event('change', { bubbles: true }));
    if (enter) { const o = { key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true, cancelable: true, composed: true }, go = e.dispatchEvent(new KeyboardEvent('keydown', o)) & e.dispatchEvent(new KeyboardEvent('keypress', o)); e.dispatchEvent(new KeyboardEvent('keyup', o)); if (go && e.form && e.tagName !== 'TEXTAREA') e.form.requestSubmit() }
  };
  const kind = e => e.getAttribute('role') || (e.tagName === 'A' ? 'link' : e.tagName === 'INPUT' ? (e.type || 'text') + ' field' : e.tagName.toLowerCase());
  const state = e => (secret(e) ? '' : e.type === 'checkbox' || e.type === 'radio' ? (e.checked ? ', on' : ', off') : ['INPUT', 'TEXTAREA', 'SELECT'].includes(e.tagName) && e.value ? `, holds "${flat(e.value).slice(0, 60)}"` : '') + (e.disabled ? ', disabled' : '');
  const read = w => {
    const root = w ? find(w) : document.body, t = (root.innerText || '').replace(/\n{3,}/g, '\n\n').trim(), l = [...root.querySelectorAll(buttons)].filter(seen), more = l.length - 60;
    return (t ? t.slice(0, 8000) + (t.length > 8000 ? '\n[cut]' : '') : '[no text]') + (l.length ? '\n\nWhat you can click or fill:\n' + l.slice(0, 60).map(e => `${kind(e)} "${label(e)}"${state(e)}  ${sel(e)}`).join('\n') + (more > 0 ? `\nand ${more} more` : '') : '')
  };
  // What you do on the page, so Irbis can do it again in an agent's copy. Never what you type in a password field.
  const h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.irbisStep; if (h) {
    addEventListener('click', e => { if (e.isTrusted) { const b = e.target.closest && (e.target.closest(buttons) || e.target); if (b && !['INPUT', 'TEXTAREA', 'SELECT'].includes(b.tagName) || b && ['checkbox', 'radio', 'submit', 'button'].includes(b.type)) h.postMessage({ click: sel(b) }) } }, true);
    addEventListener('input', e => { const t = e.target; if (e.isTrusted && t.tagName && 'value' in t && !['checkbox', 'radio', 'file'].includes(t.type) && !secret(t)) h.postMessage({ field: sel(t), text: String(t.value).slice(0, 500) }) }, true)
  }
  // Every word on the page, with what stands in its fields and frames. Null when there is a frame that cannot be read.
  const words = (d = document) => {
    const l = [d.body ? d.body.innerText : '']; let blind = false; const into = r => { for (const e of r.querySelectorAll('*')) { if (typeof e.value === 'string') l.push(e.value); if (e.placeholder) l.push(e.placeholder); if (e.shadowRoot) { l.push(...[...e.shadowRoot.children].map(x => x.innerText || '')); into(e.shadowRoot) }
      if (e.tagName === 'IFRAME') { let x = null; try { x = e.contentDocument } catch {} const t = x ? words(x) : e.offsetWidth * e.offsetHeight > 0 ? null : ''; if (t === null) blind = true; else l.push(t) } } }; into(d); return blind ? null : l.join('\n')
  };
  window.nk = { words, find, tell, near, calm, click, type, read, sel, box, at: (x, y) => { const e = document.elementFromPoint(x, y); return e && tell(e) }, all: () => { const l = [...document.querySelectorAll('h1,h2,h3,img,' + buttons)].filter(e => { const r = e.getBoundingClientRect(); return seen(e) && r.top >= 0 && r.left >= 0 && r.bottom <= innerHeight && r.right <= innerWidth }); return l.slice(0, 60).map(tell) }, real: e => !!e.closest('a[href]') && !e.closest('button') };
})();

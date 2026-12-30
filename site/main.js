const still = matchMedia('(prefers-reduced-motion: reduce)').matches, $ = (s, e = document) => [...e.querySelectorAll(s)]
document.documentElement.classList.add('js')
const bar = document.querySelector('.bar'), over = () => bar.classList.toggle('on', scrollY > 8); addEventListener('scroll', over, { passive: true }); over()

// The app windows. Each part has the time it comes and, sometimes, the time it goes. One clock for each group of tabs, running only while you can see it.
const frame = (p, t) => {
  for (const e of p.parts ??= $('[data-at]', p)) e.classList.toggle('in', t >= +e.dataset.at && t < +(e.dataset.to || 1e9))
  for (const e of p.typed ??= $('[data-type]', p)) { const s = e.dataset.type.slice(0, Math.max(0, Math.floor((t - e.dataset.from) / 45))); if (e.textContent !== s) e.textContent = s }
  for (const e of p.moves ??= $('[data-moves]', p)) { const m = e.dataset.moves.split(';').map(x => x.split(/[:,]/)).findLast(x => t >= +x[0]); if (m) { e.style.left = m[1] + '%'; e.style.top = m[2] + '%' } }
}
const group = (list, box) => {
  const tabs = $('[role=tab]', list), panes = $('.play', box), hush = list.querySelector('.hush'); let at = 0, t = 0, last = 0, run = false, seen = false, held = still
  const draw = () => { frame(panes[at], t); tabs[at].querySelector('i').style.transform = `scaleX(${held ? 0 : Math.min(1, t / panes[at].dataset.len)})` }
  const show = (n, focus) => { tabs[at].querySelector('i').style.transform = ''; at = (n + tabs.length) % tabs.length; tabs.forEach((b, k) => { b.setAttribute('aria-selected', k === at); b.tabIndex = k === at ? 0 : -1; panes[k].hidden = k !== at }); t = still ? panes[at].dataset.len - 1 : 0; draw(); const b = tabs[at]; if (list.scrollWidth > list.clientWidth) list.scrollTo({ left: b.offsetLeft - 40, behavior: still ? 'auto' : 'smooth' }); if (focus) b.focus() }
  const step = now => { if (!run) return; t += Math.min(100, now - last); last = now; if (t >= panes[at].dataset.len) show(at + 1); else draw(); requestAnimationFrame(step) }
  const go = () => { const want = seen && !held; if (want && !run) { run = true; last = performance.now(); requestAnimationFrame(step) } else if (!want) run = false }
  tabs.forEach((b, n) => { b.onclick = () => show(n); b.onkeydown = e => { const d = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key]; if (d) { e.preventDefault(); show(at + d, true) } } })
  if (hush) hush.onclick = () => { held = !held; list.classList.toggle('held', held); hush.setAttribute('aria-label', held ? 'Play' : 'Pause'); draw(); go() }
  list.classList.toggle('held', held); if (hush && held) hush.setAttribute('aria-label', 'Play')
  new IntersectionObserver(l => { seen = l.at(-1).isIntersecting; go() }, { threshold: .25 }).observe(box); show(0)
}
group(document.querySelector('.show .pick'), document.querySelector('.show')); group(document.querySelector('.acc'), document.querySelector('.stage'))

// The agents. The brackets go to the one you point at, and walk along by themselves until you do.
{
  const all = $('.field button'), name = document.querySelector('.now b'), word = name.nextElementSibling, pin = document.createElement('i'); pin.className = 'cn'; let at = 0, mine = false, seen = false
  const pick = b => { all[at].classList.remove('on'); at = all.indexOf(b); b.classList.add('on'); pin.remove(); b.append(pin); name.textContent = b.querySelector('.hide').textContent; word.textContent = b.classList.contains('known') ? 'Proven in Irbis' : 'Experimental' }
  for (const b of all) { b.onpointerenter = b.onfocus = b.onclick = () => { mine = true; pick(b) } }
  document.querySelector('.field ul').onpointerleave = e => { if (e.pointerType === 'mouse') mine = false }
  new IntersectionObserver(l => { seen = l.at(-1).isIntersecting }).observe(all[0].closest('ul')); pick(all[0])
  if (!still) setInterval(() => { if (seen && !mine && !document.hidden) pick(all[(at + 1) % all.length]) }, 1300)
}

// The app's own brackets, here too.
const box = document.querySelector('.brackets'); let on = null, at = null
const want = () => { const r = on.getBoundingClientRect(), p = on.classList.contains('film') ? 9 : 2; return [r.left - p, r.top - p, r.width + p * 2, r.height + p * 2] }
const glide = () => {
  if (!on) return; const w = want(); at = at && !still ? at.map((v, i) => v + (w[i] - v) * .24) : w
  box.style.transform = `translate(${at[0]}px, ${at[1]}px)`; box.style.width = at[2] + 'px'; box.style.height = at[3] + 'px'; requestAnimationFrame(glide)
}
document.addEventListener('pointerover', e => {
  if (e.pointerType === 'touch') return; const t = e.target.closest('[data-point]'), idle = !on; if (t === on) return
  on = t; box.classList.toggle('on', !!t); if (t && idle) { if (!at || !box.classList.contains('on')) at = null; glide() }
})

// Download starts the download, and says how to install it. Only on a Mac: elsewhere the file is of no use.
const how = document.querySelector('.how'), mac = /Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints < 2; how.classList.toggle('away', !mac)
for (const a of $('[data-get]')) a.addEventListener('click', e => { if (e.metaKey || e.ctrlKey || e.shiftKey) return; if (!mac) e.preventDefault(); how.showModal() })
how.addEventListener('click', e => { if (e.target === how) { const r = how.getBoundingClientRect(); if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) how.close() } })

for (const b of $('[data-copy]')) b.onclick = async () => {
  try { await navigator.clipboard.writeText(b.dataset.copy) } catch { getSelection().selectAllChildren(b.querySelector('code')); return }
  b.classList.add('done'); b.lastElementChild.textContent = 'Copied'; clearTimeout(b.wait); b.wait = setTimeout(() => { b.classList.remove('done'); b.lastElementChild.textContent = '' }, 1800)
}

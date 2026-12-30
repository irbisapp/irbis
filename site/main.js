const still = matchMedia('(prefers-reduced-motion: reduce)').matches, narrow = matchMedia('(max-width: 640px)'), $ = (s, e = document) => [...e.querySelectorAll(s)]
document.documentElement.classList.add('js')
const bar = document.querySelector('.bar'), over = () => bar.classList.toggle('on', scrollY > 8); addEventListener('scroll', over, { passive: true }); over()

// A narrow screen shows only a part of each window. The recording says which part, from what second on.
const aim = v => { if (!v.dataset.look || !narrow.matches) return; const l = (v.looks ??= v.dataset.look.split(',').map(x => x.split(':').map(Number))).findLast(x => v.currentTime >= x[0]); if (l && v.lookAt !== l) { v.lookAt = l; v.style.setProperty('--look', l[1] + '%') } }
const watch = (box, on, t = .3) => new IntersectionObserver(l => on(l.at(-1).isIntersecting), { threshold: t }).observe(box)
const say = (b, held) => b?.setAttribute('aria-label', held ? 'Play' : 'Pause')

// The recordings at the top: one after the other, only while you can see them.
const show = document.querySelector('.show')
if (show) {
  const list = show.querySelector('.pick'), tabs = $('[role=tab]', list), panes = $('.play', show), films = panes.map(p => p.querySelector('video')), hush = list.querySelector('.hush'); let at = 0, seen = false, held = still
  const go = () => { const v = films[at]; if (seen && !held) v.play().catch(() => {}); else v.pause() }
  const draw = () => { const v = films[at]; aim(v); tabs[at].querySelector('i').style.transform = `scaleX(${v.duration ? v.currentTime / v.duration : 0})`; if (!v.paused) requestAnimationFrame(draw) }
  const pick = (n, focus) => {
    films[at].pause(); tabs[at].querySelector('i').style.transform = ''; at = (n + tabs.length) % tabs.length
    tabs.forEach((b, k) => { b.setAttribute('aria-selected', k === at); b.tabIndex = k === at ? 0 : -1; panes[k].hidden = k !== at }); films[at].currentTime = 0; const b = tabs[at]
    if (list.scrollWidth > list.clientWidth) list.scrollTo({ left: b.offsetLeft - 40, behavior: still ? 'auto' : 'smooth' }); if (focus) b.focus(); films[(at + 1) % films.length].preload = 'metadata'; go()
  }
  const hold = h => { held = h; list.classList.toggle('held', h); say(hush, h); go() }
  tabs.forEach((b, n) => { b.onclick = () => { if (held && !still) hold(false); pick(n) }; b.onkeydown = e => { const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (d) { e.preventDefault(); pick(at + d, true) } } })
  films.forEach((v, n) => { v.onplay = draw; v.onended = () => { if (n === at) pick(at + 1) } }); hush.onclick = () => hold(!held); hold(still); aim(films[0]); watch(show.querySelector('.win'), s => { seen = s; go() })
}

// Every other recording plays by itself while you can see it, again and again.
for (const f of $('figure:has(> .hush)')) {
  const v = f.querySelector('video'), b = f.querySelector('.hush'); let held = still, seen = false; v.loop = true
  const go = () => { f.classList.toggle('held', held); say(b, held); if (seen && !held) v.play().catch(() => {}); else v.pause() }
  v.ontimeupdate = () => aim(v); aim(v); b.onclick = e => { e.preventDefault(); e.stopPropagation(); held = !held; go() }; go(); watch(f, s => { seen = s; go() })
}

// Point at something: the brackets go to what you point at, and a click shows the box the app opens there.
const desk = document.querySelector('.desk')
if (desk) {
  const spots = $('.spots button', desk), pin = desk.querySelector('.cn'), then = desk.querySelector('.then'), tip = desk.querySelector('.tip span'), again = desk.querySelector('.again'), first = tip.textContent; let seen = false, mine = false, at = -1, back
  const aimAt = b => { const f = !pin.classList.contains('on'); if (f) pin.style.transition = 'none'; Object.assign(pin.style, { transform: `translate(${b.offsetLeft}px, ${b.offsetTop}px)`, width: b.offsetWidth + 'px', height: b.offsetHeight + 'px' }); if (f) { pin.offsetWidth; pin.style.transition = '' } pin.classList.add('on'); at = spots.indexOf(b) }
  const reset = () => { desk.classList.remove('said'); again.hidden = true; tip.textContent = first; clearTimeout(back); if (at >= 0) spots[at].focus({ preventScroll: true }) }
  for (const b of spots) {
    b.onpointerenter = b.onfocus = () => { mine = true; aimAt(b); const i = new Image(); i.src = `media/try-${b.dataset.to}.webp` }
    b.onclick = async () => { mine = true; aimAt(b); then.src = `media/try-${b.dataset.to}.webp`; try { await then.decode() } catch { return } then.hidden = false; then.offsetWidth; desk.classList.add('said'); tip.textContent = 'Now say it, and it becomes an agent'; again.hidden = false }
  }
  again.onclick = reset; desk.onkeydown = e => { if (e.key === 'Escape') reset() }; desk.onpointerleave = () => { if (!desk.classList.contains('said')) mine = false }
  watch(desk, s => { seen = s; if (s && at < 0) aimAt(spots[0]) }); addEventListener('resize', () => { if (at >= 0) aimAt(spots[at]) })
  if (!still) setInterval(() => { if (seen && !mine && !document.hidden) aimAt(spots[(at + 1) % spots.length]) }, 1700)
}

// The cubs look at your pointer, blink now and then, and jump when you click them.
const cubs = $('.cub').filter(c => !/works|asks|happy|sleeps/.test(c.className)), near = new Set()
if (cubs.length && !still) {
  const io = new IntersectionObserver(l => { for (const e of l) e.isIntersecting ? near.add(e.target) : near.delete(e.target) }); cubs.forEach(c => io.observe(c)); let p, due = false
  addEventListener('pointermove', e => { p = e; if (due) return; due = true; requestAnimationFrame(() => { due = false; for (const c of near) { const r = c.getBoundingClientRect(), x = p.clientX - r.left - r.width / 2, y = p.clientY - r.top - r.height * .55, d = Math.hypot(x, y) || 1, k = Math.min(1, d / 260) * 3.2; c.style.setProperty('--x', x / d * k + '%'); c.style.setProperty('--y', y / d * k + '%') } }) }, { passive: true })
  const wink = () => { const l = [...near]; if (l.length && !document.hidden) { const c = l[Math.floor(Math.random() * l.length)]; c.classList.add('blink'); setTimeout(() => c.classList.remove('blink'), 140) } setTimeout(wink, 700 + Math.random() * 1800) }; wink()
}
for (const b of $('.ledge button')) b.onclick = () => { const c = b.querySelector('.cub'); c.classList.remove('glad'); c.offsetWidth; c.classList.add('glad'); clearTimeout(c.wait); c.wait = setTimeout(() => c.classList.remove('glad'), 1100) }

// The agents. The brackets go to the one you point at, and walk along by themselves until you do.
const field = document.querySelector('.field ul')
if (field) {
  const all = $('button', field), name = document.querySelector('.now b'), word = name.nextElementSibling, pin = document.createElement('i'); pin.className = 'cn'; let at = 0, mine = false, seen = false
  const pick = b => { all[at].classList.remove('on'); at = all.indexOf(b); b.classList.add('on'); pin.remove(); b.append(pin); name.textContent = b.querySelector('.hide').textContent; word.textContent = b.classList.contains('known') ? 'Proven in Irbis' : 'Experimental' }
  for (const b of all) { b.onpointerenter = b.onfocus = b.onclick = () => { mine = true; pick(b) } }
  field.onpointerleave = e => { if (e.pointerType === 'mouse') mine = false }; watch(field, s => { seen = s }, 0); pick(all[0])
  if (!still) setInterval(() => { if (seen && !mine && !document.hidden) pick(all[(at + 1) % all.length]) }, 1300)
}

// Download starts the download, and says how to install it. Only on a Mac: elsewhere the file is of no use.
const how = document.querySelector('.how'), mac = /Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints < 2; how.classList.toggle('away', !mac)
for (const a of $('[data-get]')) a.addEventListener('click', e => { if (e.metaKey || e.ctrlKey || e.shiftKey) return; if (!mac) e.preventDefault(); how.showModal() })
how.addEventListener('click', e => { if (e.target === how) { const r = how.getBoundingClientRect(); if (e.clientX < r.left || e.clientX > r.right || e.clientY < r.top || e.clientY > r.bottom) how.close() } })

for (const b of $('[data-copy]')) b.onclick = async () => {
  try { await navigator.clipboard.writeText(b.dataset.copy) } catch { getSelection().selectAllChildren(b.querySelector('code')); return }
  b.classList.add('done'); b.lastElementChild.textContent = 'Copied'; clearTimeout(b.wait); b.wait = setTimeout(() => { b.classList.remove('done'); b.lastElementChild.textContent = '' }, 1800)
}

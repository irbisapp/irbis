const still = matchMedia('(prefers-reduced-motion: reduce)').matches, $ = (s, e = document) => [...e.querySelectorAll(s)]
document.documentElement.classList.add('js')

// Films load when they come near and play only while you can see them.
const icon = p => `<svg viewBox="0 0 16 16" fill="currentColor"><path d="${p ? 'M4 2h3v12H4zM9 2h3v12H9z' : 'M4 2l10 6-10 6z'}"/></svg>`
const start = v => { if (!v.src) v.src = v.dataset.src; v.play().catch(() => {}) }
for (const f of $('.film')) {
  const v = f.querySelector('video'), b = document.createElement('button'); b.type = 'button'; f.append(b)
  const say = () => { b.innerHTML = icon(!v.paused); b.setAttribute('aria-label', v.paused ? 'Play the film' : 'Pause the film') }
  const flip = () => { if (v.paused) { f.classList.remove('held'); start(v) } else { f.classList.add('held'); v.pause() } }
  // Two screens of one run: the phone follows the clock of the Mac.
  const w = $('video', f)[1]; if (w) { const keep = () => { if (Math.abs(w.currentTime - v.currentTime) > .12 && v.currentTime < (w.duration || 1e9)) w.currentTime = v.currentTime }; v.addEventListener('play', () => { keep(); start(w) }); v.addEventListener('pause', () => w.pause()); v.addEventListener('timeupdate', keep); v.addEventListener('seeked', keep); w.loop = false; w.onclick = () => flip() }
  v.onplay = v.onpause = say; b.onclick = flip; v.onclick = flip; say(); if (still) f.classList.add('held')
}
const near = new IntersectionObserver(l => { for (const e of l) if (e.isIntersecting && !e.target.src) { e.target.src = e.target.dataset.src; e.target.preload = 'auto'; near.unobserve(e.target) } }, { rootMargin: '600px' })
const seen = new IntersectionObserver(l => { for (const e of l) { const v = e.target, f = v.closest('.film'); if (e.isIntersecting) { if (!f.classList.contains('held')) start(v) } else v.pause() } }, { threshold: .35 })
for (const v of $('.film video')) { if (!still) near.observe(v); if (v === v.closest('.film').querySelector('video')) seen.observe(v) }

// The three things to point at. The next one comes when a film is over.
const tabs = $('.pick button'), panes = $('.panes .film')
const show = (i, focus) => { tabs.forEach((t, k) => { const on = k === i; t.setAttribute('aria-selected', on); t.tabIndex = on ? 0 : -1; panes[k].hidden = !on; t.lastElementChild.style.transform = ''; const v = panes[k].querySelector('video'); v.pause(); if (on && v.src) v.currentTime = 0 }); if (focus) tabs[i].focus() }
tabs.forEach((t, i) => {
  t.onclick = () => show(i); t.onkeydown = e => { const d = { ArrowRight: 1, ArrowLeft: -1 }[e.key]; if (d) show((i + d + tabs.length) % tabs.length, true) }
  const v = panes[i].querySelector('video'); v.loop = still; v.onended = () => show((i + 1) % tabs.length)
})
const tick = () => { const i = panes.findIndex(p => !p.hidden), v = panes[i].querySelector('video'); if (v.duration) tabs[i].lastElementChild.style.transform = `scaleX(${v.currentTime / v.duration})`; requestAnimationFrame(tick) }
tick()

// Things rise once as they come into view.
if (!still) {
  const rise = new IntersectionObserver(l => { for (const e of l) if (e.isIntersecting) { e.target.classList.add('seen'); rise.unobserve(e.target) } }, { rootMargin: '0px 0px -8%' })
  for (const e of $('.lead, .hero .film, .pair, .six h2, .head, .pick, .panes, .words, .side > .film, article, .more h2, .get > *')) { e.classList.add('rise'); rise.observe(e) }
  for (const g of $('.logos, .more dl')) [...g.children].forEach((e, i) => { e.classList.add('rise'); e.style.setProperty('--wait', Math.min(i * .025, .6) + 's'); rise.observe(e) })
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

// The film opens large, with sound, and only then does it load. What plays on the page waits meanwhile.
const cinema = document.querySelector('.cinema'), movie = cinema.querySelector('video'), link = document.querySelector('.watch'); let waiting = []
link.addEventListener('click', e => {
  if (e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); waiting = $('.film video').filter(v => !v.paused); waiting.forEach(v => v.pause())
  if (!movie.src) { movie.poster = 'films/nokto.jpg'; movie.src = link.href }; cinema.showModal(); movie.focus(); movie.currentTime = 0; movie.play().catch(() => {})
})
movie.onended = () => movie.load()
cinema.addEventListener('close', () => { movie.pause(); if (document.fullscreenElement) document.exitFullscreen(); waiting.forEach(v => v.play().catch(() => {})); link.focus({ preventScroll: true }) })
cinema.addEventListener('click', e => { if (e.target === cinema) cinema.close() })

// The bar gets its ground once you leave the top, and the name sinks at the end.
const bar = document.querySelector('.bar'), name = document.querySelector('.drown')
const scroll = () => { bar.classList.toggle('on', scrollY > 24); if (!still) { const r = name.getBoundingClientRect(), k = Math.min(1, Math.max(0, (innerHeight - r.top) / (r.height || 1))); name.style.setProperty('--sink', (1 - k) * -38 + '%') } }
addEventListener('scroll', scroll, { passive: true }); addEventListener('resize', scroll); scroll()

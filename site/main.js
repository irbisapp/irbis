const still = matchMedia('(prefers-reduced-motion: reduce)').matches, $ = (s, e = document) => [...e.querySelectorAll(s)]
document.documentElement.classList.add('js')

// Films load when they come near and play only while you can see them.
const icon = p => `<svg viewBox="0 0 16 16" fill="currentColor"><path d="${p ? 'M4 2h3v12H4zM9 2h3v12H9z' : 'M4 2l10 6-10 6z'}"/></svg>`
const start = v => { if (!v.src) v.src = v.dataset.src; v.play().catch(() => {}) }
for (const f of $('.film:has(video)')) {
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
const cinema = document.querySelector('.cinema'), movie = cinema.querySelector('video'), link = document.querySelector('.watch'), long = 67.5; let waiting = []
const [screen_, parts, caret, range, peek, now] = ['.screen', '.parts', '.caret', 'input', '.peek', '.now'].map(s => cinema.querySelector(s)), key = n => cinema.querySelector(`[data-do=${n}]`)
const scenes = [[0, 'Type'], [8.3, 'Point'], [12, 'Nokto'], [16.5, 'Say it'], [26, 'Proof'], [30, 'Point at anything'], [35, 'Four agents'], [41, 'Works with'], [47, 'From your phone'], [51.5, 'Keep or undo'], [56, 'Speed'], [62.3, 'Every click is an agent']]
const clock = t => `${Math.floor(t / 60)}:${String(Math.floor(t % 60)).padStart(2, '0')}`, ends = i => scenes[i + 1]?.[0] ?? long, scene = t => scenes.findLastIndex(s => s[0] <= t)
scenes.forEach((s, i) => { const p = document.createElement('i'); p.style.flexGrow = ends(i) - s[0]; p.append(document.createElement('i')); parts.append(p) })
// Where a moment sits on the line, in pixels. The small gaps between the scenes count.
const spot = t => { const i = Math.max(0, scene(t)), p = parts.children[i]; return p.offsetLeft + p.offsetWidth * Math.min(1, (t - scenes[i][0]) / (ends(i) - scenes[i][0])) }
const moment = x => { let i = [...parts.children].findLastIndex(p => p.offsetLeft <= x); i = Math.max(0, i); const p = parts.children[i]; return Math.min(long - .05, scenes[i][0] + (ends(i) - scenes[i][0]) * Math.min(1, Math.max(0, (x - p.offsetLeft) / p.offsetWidth))) }
const draw = () => {
  if (!cinema.open) return; const t = movie.currentTime; caret.style.transform = `translateX(${spot(t)}px)`; now.textContent = clock(t); if (document.activeElement !== range || !held) range.value = t
  for (const [i, p] of [...parts.children].entries()) p.firstChild.style.transform = `scaleX(${Math.min(1, Math.max(0, (t - scenes[i][0]) / (ends(i) - scenes[i][0])))})`
  requestAnimationFrame(draw)
}
const face = () => { const p = movie.paused; cinema.classList.toggle('paused', p); key('play').setAttribute('aria-label', p ? 'Play' : 'Pause'); cinema.classList.toggle('mute', movie.muted); key('sound').setAttribute('aria-label', movie.muted ? 'Sound on' : 'Sound off'); range.setAttribute('aria-valuetext', `${clock(movie.currentTime)}, ${scenes[Math.max(0, scene(movie.currentTime))][1]}`) }
const play = () => { if (movie.paused) movie.play().catch(() => {}); else movie.pause(); wake() }, sound = () => { movie.muted = !movie.muted; wake() }
const jump = t => { movie.currentTime = Math.min(long - .05, Math.max(0, t)); wake() }
const full = () => { if (document.fullscreenElement) document.exitFullscreen(); else if (screen_.requestFullscreen) screen_.requestFullscreen().catch(() => {}); else movie.webkitEnterFullscreen?.() }
// In full screen the controls leave after a moment, and come back when you move.
let sleep = 0; const wake = () => { cinema.classList.remove('idle'); clearTimeout(sleep); sleep = setTimeout(() => { if (document.fullscreenElement && !movie.paused && !held) cinema.classList.add('idle') }, 2200) }
// A click copies the command. Where the browser does not allow it, the command is selected instead.
for (const b of $('[data-copy]')) b.onclick = async () => {
  try { await navigator.clipboard.writeText(b.dataset.copy) } catch { getSelection().selectAllChildren(b.querySelector('code')); return }
  b.classList.add('done'); b.lastElementChild.textContent = 'Copied'; clearTimeout(b.wait); b.wait = setTimeout(() => { b.classList.remove('done'); b.lastElementChild.textContent = '' }, 1800)
}

// The line: hold and move to look for a place, and a picture shows what is there.
let held = false, went = false
const look = x => { const w = parts.offsetWidth, t = moment(Math.min(w, Math.max(0, x))), n = Math.floor(t), half = peek.offsetWidth / 2, l = range.getBoundingClientRect(), s = screen_.getBoundingClientRect(); peek.style.setProperty('--x', Math.min(s.right - l.left - half - 10, Math.max(s.left - l.left + half + 10, x)) + 'px'); peek.children[0].style.backgroundPosition = `${n % 10 / 9 * 100}% ${Math.floor(n / 10) / 6 * 100}%`; peek.children[1].textContent = scenes[scene(t)][1]; peek.children[2].textContent = clock(t); [...parts.children].forEach((p, i) => p.classList.toggle('on', i === scene(t))); return t }
const leave = () => { peek.classList.remove('on'); [...parts.children].forEach(p => p.classList.remove('on')) }, at_ = e => e.clientX - range.getBoundingClientRect().left
range.addEventListener('pointerdown', e => { if (e.button) return; e.preventDefault(); range.focus({ preventScroll: true }); range.setPointerCapture(e.pointerId); held = true; went = !movie.paused; movie.pause(); peek.classList.add('on'); jump(look(at_(e))) })
range.addEventListener('pointermove', e => { if (e.pointerType === 'touch' && !held) return; peek.classList.add('on'); const t = look(at_(e)); if (held && !movie.seeking) movie.currentTime = t })
const drop = e => { if (!held) return; held = false; jump(look(at_(e))); if (went) movie.play().catch(() => {}); if (e.pointerType === 'touch') leave() }
range.addEventListener('pointerup', drop); range.addEventListener('pointercancel', drop); range.addEventListener('pointerleave', () => { if (!held) leave() }); range.addEventListener('input', () => jump(+range.value))
key('play').onclick = play; key('sound').onclick = sound; key('full').onclick = full; key('close').onclick = () => cinema.close(); if (!screen_.requestFullscreen && !movie.webkitEnterFullscreen) key('full').hidden = true
const sheet = cinema.querySelector('.sheet'); let slept = false; sheet.onpointerdown = e => { slept = e.pointerType === 'touch' && cinema.classList.contains('idle') }; sheet.onclick = () => slept ? wake() : play(); sheet.ondblclick = full
for (const e of ['play', 'pause', 'volumechange', 'seeked', 'loadstart']) movie.addEventListener(e, face)
for (const e of ['waiting', 'playing', 'pause']) movie.addEventListener(e, () => cinema.classList.toggle('load', e === 'waiting'))
movie.onended = () => { movie.load(); wake() }
cinema.addEventListener('pointermove', wake); document.addEventListener('fullscreenchange', () => { const f = !!document.fullscreenElement; cinema.classList.toggle('whole', f); key('full').setAttribute('aria-label', f ? 'Leave full screen' : 'Full screen'); wake() })
cinema.addEventListener('keydown', e => {
  if (e.metaKey || e.ctrlKey || e.altKey) return; const k = e.key.toLowerCase(), b = e.target.closest('button, a')
  const go = { ' ': b ? 0 : play, k: play, m: sound, f: full, arrowleft: () => jump(movie.currentTime - 5), arrowright: () => jump(movie.currentTime + 5), arrowup: () => { movie.muted = false; movie.volume = Math.min(1, movie.volume + .1) }, arrowdown: () => { movie.volume = Math.max(0, movie.volume - .1) } }[k]
  if (go) { e.preventDefault(); go() }
})
link.addEventListener('click', e => {
  if (e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); waiting = $('.film video').filter(v => !v.paused); waiting.forEach(v => v.pause())
  if (!movie.src) { movie.poster = 'films/nokto.jpg'; movie.src = link.href; peek.children[0].style.backgroundImage = 'url(films/nokto-peek.jpg)' }
  cinema.showModal(); key('play').focus(); movie.currentTime = 0; movie.play().catch(() => {}); face(); draw()
})
cinema.addEventListener('cancel', e => { if (document.fullscreenElement) { e.preventDefault(); document.exitFullscreen() } })
cinema.addEventListener('close', () => { movie.pause(); leave(); held = false; if (document.fullscreenElement) document.exitFullscreen(); waiting.forEach(v => v.play().catch(() => {})); link.focus({ preventScroll: true }) })
cinema.addEventListener('click', e => { if (e.target === cinema) cinema.close() })

// The bar gets its ground once you leave the top, and the name sinks at the end.
const bar = document.querySelector('.bar'), name = document.querySelector('.drown')
const scroll = () => { bar.classList.toggle('on', scrollY > 24); if (!still) { const r = name.getBoundingClientRect(), k = Math.min(1, Math.max(0, (innerHeight - r.top) / (r.height || 1))); name.style.setProperty('--sink', (1 - k) * -38 + '%') } }
addEventListener('scroll', scroll, { passive: true }); addEventListener('resize', scroll); scroll()

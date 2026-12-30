#!/usr/bin/env python3
"""Makes index.html and cubs/index.html from page.html, cubs.html and parts/. The names and logos of the agents are those of the Agent Client Protocol registry."""
import json,re,sys,os
H=os.path.dirname(os.path.abspath(__file__)); R=H+'/../native/Resources'; L=R+'/logos'
NAMES={'amp-acp':'Amp','auggie':'Auggie','autohand':'Autohand','bob':'Bob','cline':'Cline','codebuddy-code':'CodeBuddy','cortex-code':'Cortex Code','corust-agent':'Corust','crow-cli':'Crow','deepagents':'DeepAgents','devin':'Devin','dimcode':'DimCode','dirac':'Dirac','factory-droid':'Factory Droid','fast-agent':'fast-agent','gemini':'Gemini CLI','gitlab-duo':'GitLab Duo','glm-acp-agent':'GLM','goose':'goose','grok-build':'Grok Build','harn':'Harn','junie':'Junie','kilo':'Kilo','kimchi':'Kimchi','kimi-code':'Kimi Code','kiro':'Kiro','minimax-code':'MiniMax','minion-code':'Minion Code','mistral-vibe':'Mistral Vibe','muse-code':'Muse Code','nova':'Nova','pi-acp':'pi','poolside':'Poolside','qoder':'Qoder','qwen-code':'Qwen Code','sigit':'siGit','stakpak':'Stakpak','vtcode':'VT Code'}
FIRST=[('claude-acp','Claude Code'),('codex-acp','Codex'),('opencode','OpenCode'),('github-copilot-cli','GitHub Copilot'),('cursor','Cursor'),('antigravity-acp','Antigravity')]
def svg(i):
  s=open(f'{L}/agents/{i}.svg').read(); s=s[s.index('<svg'):]; s=re.sub(r'<!--.*?-->','',s,flags=re.S); assert '<script' not in s and ' on' not in re.sub(r'(version|region|direction)','',s.split('>')[0])
  head,rest=s.split('>',1); head=re.sub(r'\s(width|height|class|id)="[^"]*"','',head); s=head+' aria-hidden="true">'+rest
  for x in set(re.findall(r'id="([^"]+)"',s)): s=s.replace(f'id="{x}"',f'id="{i}-{x}"').replace(f'url(#{x})',f'url(#{i}-{x})').replace(f'href="#{x}"',f'href="#{i}-{x}"')
  return s.strip()
item=lambda i,n:f'<li data-point>{svg(i)}<span>{n}</span></li>'
w=open(R+'/brand/wordmark.svg').read(); w=re.search(r'viewBox="([^"]+)".*?d="([^"]+)"',w,re.S); word=f'<svg viewBox="{w[1]}" role="img" aria-label="Irbis"><path fill="currentColor" d="{w[2]}"/></svg>'
apple='<svg class="apple" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"/></svg>'
github='<svg class="apple github" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>'
# The mark of the app icon, without its black tile.
mark=re.search(r' d="([^"]+)"',open(R+'/brand/mark.svg').read())[1]; mark=f'<svg class="mark" viewBox="20 28 280 226" aria-hidden="true"><path fill="currentColor" d="{mark}"/></svg>'
# Copies the command. The logo is Homebrew's own file, from brew.sh. The two small pictures are from Lucide, like those of the app.
brew='<button class="brew" type="button" data-copy="brew install --cask irbisapp/tap/irbis"><span class="hide">Copy the Homebrew command: </span><img src="logos/homebrew.svg" alt="" width="16" height="24"><code>brew install --cask <span>irbisapp/tap/irbis</span></code><svg viewBox="0 0 24 24" aria-hidden="true"><g><rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/></g><g><path d="M20 6 9 17l-5-5"/></g></svg><span class="hide" role="status"></span></button>'

icon=lambda n,c='':re.sub(r'\s(width|height|class)="[^"]*"','',(x:=open(f'{H}/icons/{n}.svg').read())[x.index('<svg'):].split('>',1)[0])+f' class="i {c}" aria-hidden="true">'+re.sub(r'\s+',' ',x[x.index('<svg'):].split('>',1)[1]).strip()

# The recordings. Each has a still in full size, and three files: AV1, HEVC for Safari, and H.264 for the rest. `look` says which part a narrow screen shows, from what second on.
FILMS={
 'point':('Point and fix','A failing test is pointed at, an agent fixes it, and the same test passes','0:22,7:0,10.2:100,21.6:45'),
 'race':('Race','Three models fix the same error side by side, and one fix is kept','0:22,7.6:0,11.5:100,13.4:20,18.5:76,22.5:20,25.4:45'),
 'page':('Your web page','A button on a page is pointed at and gets a new look','0:100,9.8:0,11.8:100,34:52'),
 'many':('Many at once','Five agents work on five tasks, and one asks before it installs a package','0:0,18.2:100,20.6:0,21.4:100'),
 'make':('Make your own','A cub gets a face, a name, a model and instructions, and starts to work','0:40,17:0,24.5:100'),
 'terminal':('Terminal','Splits, tabs, the command palette and search','0:0,3.4:100,7.9:24,9.8:49,14.5:30'),
 'phone':('Phone','A command is allowed and a fix is kept on an iPhone, with Face ID',''),
}
def film(n,up='',more=''):
  _,say,look=FILMS[n]; w,h=(1206,2622) if n=='phone' else (2400,1500); f=f'{up}media/{n}'
  return f'<video muted playsinline preload="none" poster="{f}.webp" width="{w}" height="{h}" aria-label="{say}"{f' data-look="{look}"' if look else ""}{more}><source src="{f}-av1.mp4" type=\'video/mp4; codecs="av01.0.12M.10"\'><source src="{f}-hevc.mp4" type=\'video/mp4; codecs="hvc1.2.4.L150.B0"\'><source src="{f}.mp4" type="video/mp4"></video>'
hush=lambda:f'<button class="hush" type="button" aria-label="Pause">{icon("pause","a")}{icon("play","b")}</button>'
clip=lambda n,up='':f'<figure class="clip win">{film(n,up)}{hush()}</figure>'

# The cubs. Each is one picture with four parts: the cub, then its eyes open, happy and asleep.
CATS=[('snow-leopard','Snow leopard'),('black-panther','Black panther'),('tiger','Tiger'),('lynx','Lynx'),('clouded-leopard','Clouded leopard'),('cheetah','Cheetah'),('puma','Puma'),('white-tiger','White tiger')]
cub=lambda c,up,pose='':f'<span class="cub {c} {pose}"><i class="fur"></i><i class="eyes"></i></span>'
MOODS=[('snow-leopard','works','blue','It reads','while its agent works'),('tiger','asks','yellow','It hops','when it needs a yes from you'),('clouded-leopard','happy','green','It smiles','when the fix is proven'),('cheetah','sleeps','gray','It sleeps','once you kept or tossed it')]

HERO=['point','race','page','many']; ALL=FIRST+sorted(NAMES.items(),key=lambda x:x[1].lower())
# What you can point at in media/try.webp, in its own pixels: left, top, width, height. Each has a still of the app with its box open, media/try-NAME.webp.
SPOTS=[('add','the button Add monitor',2171,193,165,50),('error','the failing test',524,285,712,896),('chart','the title Response time',1354,374,195,42),('median','the number 99 ms',1700,950,131,56),('service','the service search',1394,1354,580,42)]+[(f.split('.')[0].lower(),f,28,159+52*k,456,52) for k,f in enumerate(['public','src','test','package.json','README.md','server.js'])]
def spot(n,say,x,y,w,h): return f'<button type="button" data-to="{n}" aria-label="Point at {say}" style="left:{x/24:.3f}%;top:{y/15:.3f}%;width:{w/24:.3f}%;height:{h/15:.3f}%"></button>'
tryit='<div class="desk win"><img class="now" src="media/try.webp" width="2400" height="1500" alt="The Irbis window: files, a failing test in the terminal, and a web page next to it" loading="lazy"><img class="then" width="2400" height="1500" alt="" hidden><div class="spots">'+''.join(spot(*x) for x in SPOTS)+'<i class="cn" aria-hidden="true"></i></div><p class="tip" role="status"><span>Point at something in here</span><button type="button" class="again" hidden>Point again</button></p></div>'
def put(up,**k): return {'up':up,'word':word,'brew':brew,'mark':mark,'apple':apple,'github':github,'arrow':icon('arrow-right'),'first':'\n'.join(item(*x) for x in FIRST),'all':'\n'.join(f'<li><button type="button"{" class=known" if x in FIRST else ""}>{svg(x[0])}<span class="hide">{x[1]}</span></button></li>' for x in ALL).replace('id="','id="z-').replace('url(#','url(#z-').replace('href="#','href="#z-'),'count':str(len(ALL)),**{'clip-'+n:clip(n,up) for n in FILMS},**k}
def page(name,out,up,**k):
  p=open(f'{H}/parts/head.html').read()+open(f'{H}/{name}.html').read()+open(f'{H}/parts/foot.html').read(); v=put(up,**k)
  for _ in range(2):
    for a,b in v.items(): p=p.replace('{{'+a+'}}',b)
  assert '{{' not in p, p[p.index('{{'):][:80]
  if up: p=p.replace('src="logos/',f'src="{up}logos/')
  open(H+'/'+out,'w').write(p); print(out,len(p))
page('page','index.html','',title='Irbis: every click is an agent',about='Irbis is a Mac terminal for coding agents. Point at an error, a file or a button, say what you want, and it becomes its own agent. Irbis runs the check itself and shows you the proof.',path='',**{
 'tabs':''.join(f'<button role="tab" id="t{n}" aria-controls="p{n}" aria-selected="{"true" if n==0 else "false"}"{"" if n==0 else " tabindex=-1"}><b>{FILMS[f][0]}</b><i></i></button>' for n,f in enumerate(HERO))+hush(),
 'panes':''.join(f'<div class="play" role="tabpanel" id="p{n}" aria-labelledby="t{n}"{"" if n==0 else " hidden"}>{film(f)}</div>' for n,f in enumerate(HERO)),
 'cub-hero':cub('snow-leopard',''),'cub-row':''.join(cub(c,'') for c,_ in CATS),'try':tryit,
 'still-panel':'<img src="media/panel.webp" width="932" height="1408" alt="The details of a fix: before, npm test fails with exit 1. After, it passes with exit 0. Below, the changed line." loading="lazy">',
 'iphone':f'<figure class="iphone"><div class="glass">{film("phone")}</div>{hush()}</figure>'})
page('cubs','cubs/index.html','../',title='The cubs of Irbis',about='Every agent in Irbis gets a wild cat of its own. It reads while it works, hops when it needs you and smiles when a fix is proven. You can make your own.',path='cubs/',**{
 'cub-all':''.join(f'<li><button type="button" aria-label="{n}">{cub(c,"../")}</button><span>{n}</span></li>' for c,n in CATS),
 'cub-moods':''.join(f'<li><div class="nest">{cub(c,"../",p)}<u class="{t}"></u></div><h3>{a}</h3><p>{b}</p></li>' for c,p,t,a,b in MOODS)})

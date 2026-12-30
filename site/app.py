"""The app windows of the website, drawn as page code so they stay sharp and can move. They copy the words, colors and places of the real app.
A part with a time (data-at, in milliseconds) shows from then on; main.js runs the clock. The icons are Lucide's, as in the app."""
import os,re
H=os.path.dirname(os.path.abspath(__file__))
def i(n,c=''):
  s=open(f'{H}/icons/{n}.svg').read(); s=re.sub(r'<!--.*?-->','',s,flags=re.S); b=re.sub(r'\s+',' ',s[s.index('>',s.index('<svg'))+1:s.rindex('</svg>')]).strip()
  return f'<svg class="i {c}" viewBox="0 0 24 24" aria-hidden="true">{b}</svg>'
def at(a,html,to=None,c='',tag='div',more=''): return f'<{tag} class="{c}" data-at="{a}"'+(f' data-to="{to}"' if to else '')+f' {more}>{html}</{tag}>'
LOGO={}  # Filled by build.py: claude, gpt, gemini, deepseek.
def app(side,main,panel='',project='pingboard',branch='main',over='',c=''):
  bar=f'<div class="tb"><s></s><s></s><s></s>{LOGO["word"]}<b>{project}</b><span>{i("git-branch")}{branch}</span><em>{i("panel-left","on")}{i("panel-right","on" if panel else "")}</em></div>'
  return f'<div class="app {c}">{bar}<div class="cols"><div class="sd">{side}</div>{main}{panel}</div>{over}</div>'
tabs=lambda files=False:f'<div class="sw"><b class="{"" if files else "on"}">Agents</b><b class="{"on" if files else ""}">Files</b></div>'
def row(color,title,sub,logo='claude',on=False,key=''): return f'<div class="rw {"on" if on else ""}"><u class="{color}"></u><b>{title}</b><kbd>{key}</kbd><span>{LOGO[logo] if logo in LOGO else i(logo)}{sub}</span></div>'
grp=lambda t,n:f'<div class="gp">{t} <span>{n}</span></div>'
files=lambda pick='':tabs(True)+''.join(f'<div class="fl {"in2" if d else ""}">{i("folder" if k=="d" else "file-code")}{n}{pick if n=="stats.js" else ""}</div>' for n,k,d in [('public','d',0),('src','d',0),('alerts.js','f',1),('services.js','f',1),('stats.js','f',1),('test','d',0),('package.json','f',0),('server.js','f',0)])
term=lambda h,c='':f'<div class="tm {c}">{h}</div>'
ps='<span class="g">pingboard</span> % '
def panel(head,body,foot=''): return f'<div class="pn"><div class="hd">{head}<span class="r">{i("message-square")}{i("columns-2")}{i("x")}</span></div><div class="bd">{body}</div>{f"<div class=ft>{foot if 'fx' in foot else '<div class=fx>'+foot+'</div>'}</div>" if foot else ""}</div>'
def who(n,l='claude',t=''): return f'<div class="wh">{LOGO[l]}<b>{n}</b><span>{t}</span></div>'
CORN='<i class="cn"></i>'
def proof(a=None,b=None,cmd='npm test'):
  bad=f'<b class="r1">{i("x")}Fails</b>'; ok=f'<b class="g1">{i("check")}Passes</b>'
  after=(at(a,'<b class="q">Not yet</b>',b)+at(b,ok+CORN)) if a is not None else ok+CORN
  return f'<div class="pf"><div><span>Before<code>Exit 1</code></span>{bad}</div>{i("arrow-right")}<div class="af"><span>After</span>{after}</div></div><div class="cm">{i("terminal")}<code>{cmd}</code></div>'
def diff(name,plus,minus,lines): return f'<div class="ch"><b>Changes</b> <span>1 file</span></div><div class="fn">{i("chevron-down")}{i("file-code")}<b>{name}</b><code class="g1">+{plus}</code><code class="r1">−{minus}</code></div><div class="df">'+''.join(f'<p class="{k}"><s>{n}</s><s>{"−" if k=="d" else "+" if k=="a" else ""}</s><code>{t}</code></p>' for n,k,t in lines)+'</div>'
FIX=[(2,'','function percentile(times, p) {'),(3,'d','  const sorted = times.sort()'),(3,'a','  const sorted = <mark>[...</mark>times<mark>]</mark>.sort(<mark>(a, b) =&gt; a - b</mark>)'),(4,'','  return sorted[Math.ceil(p / 100 * …'),(5,'','}')]
bt=lambda *t:''.join(f'<b class="{"p" if n==0 else ""}">{x}</b>' for n,x in enumerate(t))
FAIL='''<p class="r1">✖ failing tests:</p><p>&nbsp;</p><p>test at test/stats.test.js:9:1</p><p class="r1">✖ p95 of slow and fast answers <span class="q">(0.84ms)</span></p><p>  AssertionError [ERR_ASSERTION]: <b>95 == 1200</b></p><p class="q">      at TestContext.&lt;anonymous&gt; (test/stats.test.js:10:10)</p><p class="q">      at Test.run (node:internal/test_runner/test:931:25)</p><p>    actual: <span class="y">95</span>,</p><p>    expected: <span class="y">1200</span>,</p>'''
def ask(a,b,what,said,y=''): return at(a,f'<div class="tg">{what}</div><div class="sy"><span data-type="{said}" data-from="{a+300}">{said}</span><u class="ca"></u><span class="r">{LOGO["claude"]} Claude Sonnet 5.6</span></div><div class="op on">Fix this</div><div class="op">Explain this</div>',b,'pr '+y)
def cur(m): return f'<svg class="cur" viewBox="0 0 24 24" aria-hidden="true" data-moves="{m}"><path d="M5 2.5v17l4.4-4.2 2.9 6.4 3-1.4-2.9-6.2h6.1z"/></svg>'
hint=lambda a,b:at(a,'<b>Click</b> or <b>Enter</b> to pick. <b>Shift</b> adds more. <b>Esc</b> leaves.',b,'hn')
status=lambda c,t,s='':f'<u class="{c}"></u><b>{t}</b><span>{s}</span>'
def board(new=False,c=''):
  pts='0,62 8,50 16,48 24,58 32,46 40,60 48,54 56,72 64,60 72,76 80,58 88,66 96,56 104,8 112,14 118,62 128,54 138,58 150,46 162,60 172,52'
  return f'<div class="pg {c}"><div class="ph1"><b>Pingboard</b><span class="ad {"nw" if new else ""}">Add monitor{"" if new else CORN if c=="pk" else ""}</span></div><div class="gr"><span>Response time<b>99 ms</b></span><svg viewBox="0 0 172 84" preserveAspectRatio="none" aria-hidden="true"><polyline points="{pts}"/></svg></div><div class="st"><div>Uptime<b>99.77%</b></div><div>Median<b>99 ms</b></div></div>'+''.join(f'<div class="sv"><u class="w"></u>{n}<span>{t} ms</span></div>' for n,t in [('api',101),('auth',45),('checkout',129),('search',54)])+'</div>'
def s_point():
  side=tabs()+at(0,grp('No agents yet','')+'<p class="no">Press ⌘K and point at something.</p>',5000)+at(5000,grp('Working',1)+row('bl','Fix this','<span>npm test</span>',on=True,key='⌘1'),8800)+at(8800,grp('Ready to review',1)+row('gn','Fix this','<span>1 file</span>',on=True,key='⌘1'))
  main=term(f'<p>{ps}npm test</p><p>&nbsp;</p>'+at(500,'<p class="bb">ℹ tests 3</p><p class="bb">ℹ pass 2</p><p class="bb">ℹ fail 1</p><p>&nbsp;</p>')+at(700,f'<div class="er">{FAIL}{at(1500,"",5000,"cn","i")}</div><p>{ps}<u class="ca"></u></p>')+hint(1500,3000)+ask(3000,5000,'npm test · Exit 1','Fix this'))
  pan=at(5000,panel(at(5000,status('bl','Working'),8800,'hx')+at(8800,status('gn','Fixed','11s'),None,'hx'),f'<h4>Fix this</h4>{who("Claude Sonnet 5.6",t="39k tokens")}{proof(5000,8800)}'+at(7000,diff('src/stats.js',1,1,FIX)),at(8800,bt('Keep','Try it','Redirect','Toss'),None,'fx')),None,'pw')
  return app(side,main,pan,over=cur('0:70,88;1100:44,62;5200:60,80;9800:67,93'))
def lane(l,n,st,c,pl,mi,ex,txt,win=False): return f'<div class="ln">{CORN if win else ""}<b>{LOGO[l]}{n}</b><span class="{c}1">● {st}</span><em><code class="g1">+{pl}</code> <code class="r1">−{mi}</code></em><p><code>npm test</code> Exit 1 → {ex}</p><p class="tx">{txt}</p><div class="fx">{bt("Keep this one","Look closer")}</div></div>'
def s_race():
  side=tabs()+at(0,grp('Working',3)+row('bl','Fix this','<span>Racing</span>','claude',True)+row('bl','Fix this','<span>Racing</span>','gpt')+row('bl','Fix this','<span>Racing</span>','gemini'),2600)+at(2600,grp('Ready to review',3)+row('gn','Fix this','<span>1 file</span>','claude',True)+row('rd','Fix this','<span>1 file</span>','gpt')+row('gn','Fix this','<span>2 files</span>','gemini'))
  over=at(2600,'<h4>Race</h4><p class="q">Fix this</p><div class="ls">'+lane('claude','Claude','Fixed','g',1,1,0,'Sorts the times as numbers, on a copy.',True)+at(3200,lane('gpt','GPT','Still broken','r',2,1,1,'Rounded the result. The test still fails.'),c='lw')+at(3800,lane('gemini','Gemini','Fixed','g',6,2,0,'Sorts as numbers and adds a helper.'),c='lw')+'</div><p class="q">Keeping one tosses the others. Those can come back for 7 days.</p>',None,'dl')
  return app(side,term(f'<p>{ps}npm test</p><p>&nbsp;</p><div class="er">{FAIL}</div>'),panel(status('bl','Working'),f'<h4>Fix this</h4>{who("Claude Sonnet 5.6")}{proof(0,2600)}'),over=over+cur('0:60,90;2900:60,70;5200:19,62'),c='race')
def s_page():
  pan=panel(status('bl','Check the look','21s'),f'<h4>Make this the main button. White, black text, easy to see</h4>{who("Claude Sonnet 5.6")}<p class="tx">I made “Add monitor” white with bold black text, and a bit larger.</p><div class="lk"><div>Before<span><i>Add monitor</i></span></div><div>After<span><i class="nw">Add monitor</i></span></div><p class="or">● Looks changed, please check</p></div><div class="cm g1">{i("check")}<code>npm test</code><span>Check passed</span></div>',bt('Keep','Try it','Compare','Redirect','Toss'))
  web=f'<div class="wb"><div class="ur">{i("rotate-cw")}<span>localhost:4310</span></div><div class="vs"><div><label>Your version</label>{board()}</div>'+at(1400,f'<label>Agent’s version</label>{board(True)}')+'</div></div>'
  return app(tabs()+grp('Ready to review',1)+row('bl','Make this the main button','<span>1 file</span>',on=True),web,pan,over=cur('0:60,92;900:80,94;3000:54,26'),c='web')
def s_pull():
  one=lambda st,c:row(c,'Pause alerts for a service',f'<span class="{ {"rd":"r1","gn":"g1","bl":""}[c]}">#24 {st}</span>','git-pull-request',True)
  rest=row('gn','Show uptime per week','<span>#23 Approved</span>','git-pull-request')+row('gy','Dark board','<span>#22 Checks running</span>','git-pull-request')
  side=tabs()+grp('Pull requests',3)+at(0,one('Checks failed','rd'),2200)+at(2200,one('Try 1 of 3','bl'),5200)+at(5200,one('Try 2 of 3','bl'),8000)+at(8000,one('Checks passed','gn'))+rest
  tr=lambda a,t,ok:at(a,f'<div class="cm {"g1" if ok else "r1"}">{i("check" if ok else "x")}<code>unit tests</code><span>{t}</span></div>')
  body='<h4>Pause alerts for a service</h4><p class="q">ada/pingboard, from pause</p><div class="ch"><b>Checks</b></div>'+tr(0,'Failed',0)+tr(4600,'Try 1, failed',0)+tr(8000,'Try 2, passed',1)+f'<div class="ch"><b>Comments</b> <span>1</span></div><div class="ct"><b>ben</b><span>alerts.js line 9</span><p>Failures during a pause should not count once it ends.</p></div>'+at(8000,f'<p class="g1 tx">{i("check")} All checks passed after 2 tries.</p>')
  pan=panel(at(0,status('rd','Checks failed'),2200,'hx')+at(2200,status('bl','Keep going until green'),8000,'hx')+at(8000,status('gn','Green'),None,'hx'),body,at(0,bt('Ask an agent to fix it','Keep going until green'),2200,'fx')+at(2200,bt('Stop'),8000,'fx')+at(8000,bt('See on GitHub'),None,'fx'))
  return app(side,term(f'<p>{ps}git switch pause</p><p class="q">Switched to branch \'pause\'</p><p>{ps}<u class="ca"></u></p>'),pan,branch='pause',over=cur('0:60,70;1300:88,94;3000:58,60'))
def s_server():
  side=tabs()+at(0,grp('Needs you',1)+'<div class="am">'+row('yl','Fix the failing test','<span>Wants to run</span>',on=True,key='⌘1')+'</div>',3600)+at(3600,grp('Ready to review',1)+row('gn','Fix the failing test','<span>1 file</span>',on=True,key='⌘1'))
  pan=panel(at(0,status('yl','Needs you','2s'),3600,'hx')+at(3600,status('gn','Fixed','19s'),None,'hx'),f'<h4>Fix the failing test</h4>{who("Claude Sonnet 5.6")}'+at(0,'<p class="tx">It wants to run this:</p><pre>node --test</pre><p class="or">It runs on studio, as you</p><div class="fx sq">'+bt('Allow once','Allow for this agent','Deny')+'</div>',3600)+at(3600,proof()+diff('src/stats.js',1,1,FIX)),at(3600,bt('Keep','Redirect','Toss'),None,'fx'))
  return app(side,term(f'<p><span class="g">pingboard</span> $ node --test</p><p>&nbsp;</p><div class="er">{FAIL}</div><p><span class="g">pingboard</span> $ <u class="ca"></u></p>'),pan,project='pingboard on studio',over=cur('0:58,80;1600:68,47;5000:67,93'))
SCENES=[('Point and fix',11500,s_point),('Race',8000,s_race),('Your web page',7500,s_page),('Pull requests',11000,s_pull),('On a server',8000,s_server)]
# The three things you can point at.
def p_error(): return app('',term(f'<p>{ps}npm test</p><p>&nbsp;</p><div class="er">{FAIL}{CORN}</div>'+at(0,'<b>Click</b> or <b>Enter</b> to pick. <b>Shift</b> adds more. <b>Esc</b> leaves.',1600,'hn')+ask(1600,None,'npm test · Exit 1','Fix this')),c='bare')
def p_file(): return app(files(CORN),term(f'<p>{ps}<u class="ca"></u></p>'+at(0,'<b>Click</b> or <b>Enter</b> to pick. <b>Shift</b> adds more. <b>Esc</b> leaves.',1600,'hn')+ask(1600,None,'src/stats.js','Add a test for empty lists')))
def p_page(): return app('',f'<div class="wb">{board(c="pk")}'+at(0,'<b>Click</b> or <b>Enter</b> to pick. <b>Shift</b> adds more. <b>Esc</b> leaves.',1600,'hn')+ask(1600,None,'button · Add monitor','Make this the main button')+'</div>',c='bare')
POINT=[('An error','Irbis takes the command, its output and the exit code with it. Nothing to copy.',p_error),('A file','Pick one in the sidebar, or a few with Shift.',p_file),('A button on your page','With its styles and a picture of it, from the page beside your terminal or from Chrome.',p_page)]
def phone():
  return f'<div class="iphone"><div class="glass"><div class="status" aria-hidden="true"><b>9:41</b><i></i>{i("wifi")}</div><div class="mo"><div class="mh">{i("chevron-right","fl")}<div><b>Fix this</b><span>{LOGO["claude"]} Claude Sonnet 5.6 <em class="g1">Fixed</em></span></div></div><div class="sg"><b>Result</b><span>Chat</span></div><div class="pf"><div><span>Before</span><b class="r1">{i("x")}Fails</b><span>Exit 1</span></div><div class="af"><span>After</span><b class="g1">{i("check")}Passes</b><span>Exit 0</span>{CORN}</div></div><div class="cm">{i("terminal")}<code>npm test</code></div><p>I fixed percentile in src/stats.js so it sorts times as numbers, not as text.</p>{diff("src/stats.js",1,1,FIX[:3])}<div class="kp"><b>{i("trash-2")}</b><b class="p">{i("scan-face")} Keep</b></div></div></div></div>'
# The small pictures on the cards.
CARDS=[
('Second opinion','Another model reads a finished change and leaves notes on the lines. One click sends them to the agent.',lambda:f'<div class="mini nh">{diff("src/stats.js",1,1,FIX[1:3])}<div class="nt">{LOGO["gpt"]}<p><b>GPT</b> What about an empty list? This reads an item that is not there.</p></div><div class="fx">{bt("Send 1 note","Keep")}</div></div>'),
('Conflicts, side by side','When two people changed the same lines, keep yours, take theirs, or ask an agent.',lambda:f'<div class="mini"><b>1 file has conflicts</b><div class="cf"><div><span>Mine</span><code>limit = 2</code></div><div><span>Theirs</span><code>limit = 5</code></div></div><div class="fx">{bt("Ask an agent","Keep mine","Take theirs")}</div></div>'),
('Everything in ⌘P','Commands, files, agents and settings, in one box.',lambda:f'<div class="mini pa"><div class="sr">{i("search")}spl<u class="ca"></u></div>'+''.join(f'<div class="op {"on" if n==0 else ""}">{i(a)}{b}<kbd>{k}</kbd></div>' for n,(a,b,k) in enumerate([('columns-2','Split Right','⌘D'),('terminal','Split Down','⇧⌘D'),('file-code','src/split.js','')]))+'</div>'),
('In your menu bar','How many agents need you, with Allow and Deny right there.',lambda:f'<div class="mini mb"><div class="mr">{LOGO["mark"]}<b>1</b><span>Wed 9:41</span></div><div class="mm"><b><u class="yl"></u>Fix the failing test</b><pre>npm test</pre><div class="fx">{bt("Allow once","Deny")}</div></div></div>'),
('Budgets and limits','Set how many tokens a task may use. Irbis pauses it there and asks you. Your Claude limits are in the top bar.',lambda:f'<div class="mini"><b>{i("gauge")} Budget</b><div class="mt"><i style="width:62%"></i></div><p class="q">1.2M of 2M tokens</p><b>{LOGO["claude"]} 5-hour limit</b><div class="mt"><i style="width:34%"></i></div><p class="q">66% left</p></div>'),
('It keeps running','Quit Irbis or update it. What runs in your terminals goes on until you are back.',lambda:f'<div class="mini tmn"><p>{ps}npm start</p><p class="q">Pingboard on http://localhost:4173</p><p>GET /api/checks <span class="g1">200</span></p><p>GET /api/checks <span class="g1">200</span> <u class="ca"></u></p></div>'),
]

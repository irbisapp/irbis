#!/usr/bin/env python3
"""Puts the agents and the wordmark into index.html. The names and logos are those of the Agent Client Protocol registry."""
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
p=open(H+'/page.html').read()
apple='<svg class="apple" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"/></svg>'
github='<svg class="apple github" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>'
# The mark of the app icon, without its black tile.
mark=re.search(r' d="([^"]+)"',open(R+'/brand/mark.svg').read())[1]; mark=f'<svg class="mark" viewBox="20 28 280 226" aria-hidden="true"><path fill="currentColor" d="{mark}"/></svg>'
# Copies the command. The logo is Homebrew's own file, from brew.sh. The two small pictures are from Lucide, like those of the app.
brew='<button class="brew" type="button" data-copy="brew install --cask irbisapp/tap/irbis"><span class="hide">Copy the Homebrew command: </span><img src="logos/homebrew.svg" alt="" width="16" height="24"><code>brew install --cask <span>irbisapp/tap/irbis</span></code><svg viewBox="0 0 24 24" aria-hidden="true"><g><rect width="14" height="14" x="8" y="8" rx="2" ry="2"/><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2"/></g><g><path d="M20 6 9 17l-5-5"/></g></svg><span class="hide" role="status"></span></button>'

import app as A
own=lambda f:re.sub(r'\s(width|height|class|id)="[^"]*"','',(s:=re.sub(r'<title>.*?</title>|<!--.*?-->|<\?xml.*?\?>','',open(f'{L}/{f}').read(),flags=re.S))[s.index('<svg'):].split('>',1)[0])+' aria-hidden="true">'+s[s.index('<svg'):].split('>',1)[1].strip()
A.LOGO.update(word=word.replace('role="img" aria-label="Irbis"','class="lw" aria-hidden="true"'),mark=mark,claude=own('claude.svg').replace('<svg','<svg class="cl"',1),gpt=svg('codex-acp'),gemini=svg('gemini').replace('id="','id="m-').replace('url(#','url(#m-').replace('href="#','href="#m-'))
def tabs(l,k): return ''.join(f'<button role="tab" id="{k}t{n}" aria-controls="{k}p{n}" aria-selected="{"true" if n==0 else "false"}"{"" if n==0 else " tabindex=-1"}><b>{t[0]}</b>{f"<span>{t[1]}</span>" if k=="b" else ""}<i></i></button>' for n,t in enumerate(l))
def panes(l,k): return ''.join(f'<div class="play" role="tabpanel" id="{k}p{n}" aria-labelledby="{k}t{n}" data-len="{t[1] if k=="a" else 4200}"{"" if n==0 else " hidden"}>{t[2]()}</div>' for n,t in enumerate(l))
ALL=sorted(FIRST+list(NAMES.items()),key=lambda x:x[1].lower())
put={'word':word,'brew':brew,'mark':mark,'apple':apple,'github':github,'first':'\n'.join(item(*x) for x in FIRST),'all':'\n'.join(item(*x) for x in ALL).replace('id="','id="z-').replace('url(#','url(#z-').replace('href="#','href="#z-'),'count':str(len(ALL)),
 'hero-tabs':tabs(A.SCENES,'a')+f'<button class="hush" type="button" aria-label="Pause">{A.i("pause","a")}{A.i("play","b")}</button>','hero':panes(A.SCENES,'a'),'point-tabs':tabs(A.POINT,'b'),'point':panes(A.POINT,'b'),'phone':A.phone(),
 'art-proof':'<div class="mini">'+A.proof()+f'<div class="cm g1">{A.i("check")}<code>node --test</code><span>Check passed</span></div></div>','art-diff':'<div class="mini">'+A.diff('src/stats.js',1,1,A.FIX)+'</div>','art-ask':'<div class="mini"><p class="tx">It wants to run this:</p><pre>npm install left-pad</pre><div class="fx">'+A.bt('Allow once','Allow for this agent','Deny')+'</div></div>',
 'cards':''.join(f'<article data-point><div class="art">{f()}</div><h3>{t}</h3><p>{d}</p></article>' for t,d,f in A.CARDS)}
for k,v in put.items(): p=p.replace('{{'+k+'}}',v)
assert '{{' not in p, p[p.index('{{'):][:80]
open(H+'/index.html','w').write(p); print(len(p),len(ALL))

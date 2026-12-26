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
w=open(R+'/brand/wordmark.svg').read(); w=re.search(r'viewBox="([^"]+)".*?d="([^"]+)"',w,re.S); word=f'<svg viewBox="{w[1]}" role="img" aria-label="Nokto"><path fill="currentColor" d="{w[2]}"/></svg>'
p=open(H+'/page.html').read()
apple='<svg class="apple" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12.152 6.896c-.948 0-2.415-1.078-3.96-1.04-2.04.027-3.91 1.183-4.961 3.014-2.117 3.675-.546 9.103 1.519 12.09 1.013 1.454 2.208 3.09 3.792 3.039 1.52-.065 2.09-.987 3.935-.987 1.831 0 2.35.987 3.96.948 1.637-.026 2.676-1.48 3.676-2.948 1.156-1.688 1.636-3.325 1.662-3.415-.039-.013-3.182-1.221-3.22-4.857-.026-3.04 2.48-4.494 2.597-4.559-1.429-2.09-3.623-2.324-4.39-2.376-2-.156-3.675 1.09-4.61 1.09zM15.53 3.83c.843-1.012 1.4-2.427 1.245-3.83-1.207.052-2.662.805-3.532 1.818-.78.896-1.454 2.338-1.273 3.714 1.338.104 2.715-.688 3.559-1.701"/></svg>'
github='<svg class="apple github" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 .297c-6.63 0-12 5.373-12 12 0 5.303 3.438 9.8 8.205 11.385.6.113.82-.258.82-.577 0-.285-.01-1.04-.015-2.04-3.338.724-4.042-1.61-4.042-1.61C4.422 18.07 3.633 17.7 3.633 17.7c-1.087-.744.084-.729.084-.729 1.205.084 1.838 1.236 1.838 1.236 1.07 1.835 2.809 1.305 3.495.998.108-.776.417-1.305.76-1.605-2.665-.3-5.466-1.332-5.466-5.93 0-1.31.465-2.38 1.235-3.22-.135-.303-.54-1.523.105-3.176 0 0 1.005-.322 3.3 1.23.96-.267 1.98-.399 3-.405 1.02.006 2.04.138 3 .405 2.28-1.552 3.285-1.23 3.285-1.23.645 1.653.24 2.873.12 3.176.765.84 1.23 1.91 1.23 3.22 0 4.61-2.805 5.625-5.475 5.92.42.36.81 1.096.81 2.22 0 1.606-.015 2.896-.015 3.286 0 .315.21.69.825.57C20.565 22.092 24 17.592 24 12.297c0-6.627-5.373-12-12-12"/></svg>'
# The mark of the app icon, without its black tile.
mark='<svg class="mark" viewBox="24 24 52 52" aria-hidden="true"><path d="M29 58V41a12 12 0 0 1 12-12h17M71 42v17a12 12 0 0 1-12 12H42" fill="none" stroke="currentColor" stroke-width="10"/><path d="M44 41h12v18H44z" fill="currentColor"/></svg>'
p=p.replace('{{word}}',word).replace('{{mark}}',mark).replace('{{apple}}',apple).replace('{{github}}',github).replace('{{first}}','\n'.join(item(*x) for x in FIRST)).replace('{{rest}}','\n'.join(item(i,n) for i,n in sorted(NAMES.items(),key=lambda x:x[1].lower()))).replace('{{count}}',str(len(FIRST)+len(NAMES)))
def film(m):
  n,alt=m[1],m[2]; return f'<video muted playsinline loop preload="none" poster="films/{n}.jpg" data-src="films/{n}.mp4" aria-label="{alt}" width="1600" height="1070"></video>'
p=re.sub(r'\{\{film (\S+) "([^"]+)"\}\}',film,p)
p=re.sub(r'\{\{phone (\S+) "([^"]+)"\}\}',lambda m: film(m).replace('width="1600" height="1070"','width="804" height="1624"'),p); open(H+'/index.html','w').write(p); print(len(p),len(FIRST)+len(NAMES))

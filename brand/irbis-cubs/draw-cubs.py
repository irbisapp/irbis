import math,random,sys
f=lambda v:f'{v:.1f}'.rstrip('0').rstrip('.')
def smooth(P):
    n=len(P);d=f'M{f(P[0][0])} {f(P[0][1])}'
    for i in range(n):
        a,b,c,e=P[i-1],P[i],P[(i+1)%n],P[(i+2)%n]
        d+=f'C{f(b[0]+(c[0]-a[0])/6)} {f(b[1]+(c[1]-a[1])/6)} {f(c[0]-(e[0]-b[0])/6)} {f(c[1]-(e[1]-b[1])/6)} {f(c[0])} {f(c[1])}'
    return d+'Z'
def blot(x,y,s,ang,seed,st=1.5):
    r=random.Random(seed);n=7;q=math.radians(ang);P=[]
    for i in range(n):
        t=2*math.pi*i/n+r.uniform(-.2,.2);k=s*r.uniform(.84,1.1);u,v=k*st*math.cos(t),k*math.sin(t);P.append((x+u*math.cos(q)-v*math.sin(q),y+u*math.sin(q)+v*math.cos(q)))
    return smooth(P)
def ring(x,y,s,ang,seed):
    """A broken ring: two or three uneven blots around an empty middle."""
    r=random.Random(seed);d='';q=math.radians(ang)
    for a0,a1,w in ((195,325,.62),(5,80,.54),(112,162,.50)):
        o,i=[],[]
        for k in range(5):
            t=math.radians(a0+(a1-a0)*k/4);h=w*s*(.55 if k in(0,4) else 1)*r.uniform(.88,1.1);R=s*r.uniform(.96,1.05)
            for l,z in((o,R+h/2),(i,R-h/2)):
                u,v=z*1.25*math.cos(t),z*.85*math.sin(t);l.append((x+u*math.cos(q)-v*math.sin(q),y+u*math.sin(q)+v*math.cos(q)))
        d+=smooth(o+i[::-1])
    return d
ROUND=('C4 94 18 54 54 50C84 46 106 60 114 80','C252 36 280 16 310 28C342 40 344 80 326 106')
TUFT=('C16 92 14 46 28 4C60 20 94 48 114 80','C262 34 286 2 318 -22C338 14 344 66 326 106')
BODY=lambda e:f'M-30 440C-40 384 -14 344 8 320C-24 280 -28 216 0 166C8 150 16 138 26 126{e[0]}C152 60 202 52 246 62{e[1]}C356 138 374 182 367 228C362 264 346 288 322 302C342 332 352 384 350 440Z'
TAIL='M222 490C272 480 302 440 304 400C305 352 298 330 304 300C314 246 350 209 395 209C438 210 457 262 454 318C451 392 420 458 372 496L222 510Z'
STUB='M222 490C280 480 300 440 304 400C306 346 330 306 372 304C414 304 434 344 431 390C427 440 402 476 362 500L222 510Z'
TIP='M290 180H480V268C452 250 424 246 398 250C372 253 344 260 290 256Z'
B1='M290 292C350 280 410 286 470 306C468 318 464 328 460 336C420 317 372 311 290 322Z';B2='M290 354C350 343 408 349 460 370C455 382 449 392 442 400C410 379 360 373 290 383Z';B3='M290 416C340 405 392 413 432 436C425 446 416 455 407 462C378 441 340 435 290 442Z'
MUZ='M142 270C138 244 170 229 206 237C232 219 276 217 291 240C303 266 282 293 249 295C237 303 224 309 208 311C175 315 147 297 142 270Z'
WHISK='M150 279C134 278 117 280 102 285M153 292C139 295 125 301 114 309M283 254C298 247 314 243 329 243M283 268C298 265 312 266 325 269'
FORE='M186 56C184 84 190 106 200 126C206 104 208 82 204 56ZM140 66C144 92 156 110 174 124C174 102 168 82 160 62ZM250 60C248 86 242 104 230 120C228 100 230 80 234 58Z'
SIDE='M-30 176C6 178 26 186 40 202C18 206 -4 206 -34 200ZM-34 236C2 232 22 238 38 250C14 258 -8 262 -34 262ZM-40 370C12 352 44 356 72 374C40 388 0 392 -40 396ZM380 168C360 172 346 180 338 192C352 197 368 198 384 196ZM382 226C362 226 350 232 342 242C354 248 366 250 380 250Z'
def spots(L,small):  # (kind,x,y,size,angle,keep when small)
    return ''.join((ring if k=='o' and not small else blot)(x,y,(s*.82 if k=='o' and small else s),a,i+3) for i,(k,x,y,s,a,keep) in enumerate(L) if keep or not small)
SNOW=[('b',146,97,12,-20,1),('o',197,87,17,4,1),('b',245,94,8,18,0),('b',118,128,7,-34,0),('o',162,133,14,-14,1),('b',217,128,9,10,0),('b',256,122,6,28,1),('b',199,163,6,0,0),('b',281,130,9,34,1),
 ('b',27,180,10,-66,1),('b',17,230,7,-86,0),('b',44,212,5,-70,0),('b',344,190,9,80,1),('b',343,240,6,76,0),('b',8,372,11,-30,1),('o',62,374,15,-20,1),('b',30,412,8,10,0)]
CHEE=[('b',x,y,s,a,k) for x,y,s,a,k in [(142,92,6,-20,1),(170,82,5,-10,0),(198,80,6,0,1),(226,82,5,8,0),(252,92,6,18,1),(126,116,5,-34,0),(156,112,6,-16,1),(186,108,5,0,0),(214,108,6,6,1),(244,116,5,20,0),(272,122,6,32,1),(172,136,5,-10,0),(202,136,5,0,1),(230,138,4,12,0),(24,166,6,-60,1),(12,196,6,-76,0),(34,200,5,-60,1),(12,230,6,-88,1),(32,240,4,80,0),(342,176,6,76,1),(350,208,5,84,0),(340,232,6,80,1),(4,356,7,-30,1),(38,350,6,-20,0),(66,372,7,-10,1),(18,392,7,-20,0),(52,410,6,0,1)]]
CLOUD=[('b',150,98,17,-16,1),('b',204,88,16,4,1),('b',254,100,15,20,1),('b',178,136,11,-6,1),('b',228,134,10,10,0),('b',22,190,15,-72,1),('b',346,206,12,80,1),('b',26,378,19,-20,1),('b',76,400,13,20,0)]
C={
'snow-leopard':dict(n='Snow leopard',a='#d2d8de',h='#ffffff',d='#9ca7b3',l='#2c343e',s='#535d69',m='#ffffff',spots=SNOW,tail=[TIP,B1,B2,B3]),
'black-panther':dict(n='Black panther',a='#3a434f',h='#707d8c',d='#20272f',l='#0c1015',s='#262d36',m='#7d8997',edge='#929ca8',eye='#f3c552',wh='#b7c0ca',spots=[(k,x,y,s,a,p) for k,x,y,s,a,p in SNOW if k=='o' or s>9],tail=[]),
'tiger':dict(n='Tiger',a='#efa862',h='#ffdcae',d='#c07536',l='#43220f',s='#582b13',m='#ffffff',flip=1,mark=FORE+SIDE,tail=[TIP,B1,B2,B3]),
'lynx':dict(n='Lynx',a='#ceb69d',h='#f5e7d6',d='#96795e',l='#38271b',s='#6b4f3d',m='#ffffff',flip=1,ears=TUFT,shape=STUB,spots=[('b',172,104,6,80,1),('b',198,98,7,88,1),('b',226,102,6,96,1),('b',28,196,7,-70,0),('b',345,204,6,80,0),('b',30,372,8,-24,1),('b',64,392,6,-10,0)],tail=['M290 280H460V366C430 346 400 340 370 342C344 344 320 348 290 346Z']),
'clouded-leopard':dict(n='Clouded leopard',a='#b5c1b3',h='#eaf1e4',d='#7d8d7c',l='#27312a',s='#4a594d',m='#ffffff',cloud=1,spots=CLOUD,tail=[TIP,B1,B2,B3]),
'cheetah':dict(n='Cheetah',a='#f0d089',h='#fff2cb',d='#c2984b',l='#49350f',s='#5a4119',m='#ffffff',spots=CHEE,tail=[TIP,B1,blot(376,372,8,10,1)+blot(418,382,8,20,2)+blot(384,412,8,0,4)+blot(400,440,7,0,5)]),
'puma':dict(n='Puma',a='#d3aa92',h='#f7ddce',d='#9f745c',l='#3f281d',s='#6f4b39',m='#ffffff',flip=1,tail=[TIP],ring=1),
'white-tiger':dict(n='White tiger',a='#eef1f3',h='#ffffff',d='#a9b4bf',l='#1d232a',s='#2f3842',m='#ffffff',eye='#8cc4ee',mark=FORE+SIDE,tail=[TIP,B1,B2,B3])}
def svg(k,small=False,tile=True,size=None):
    c=C[k];p=k+('-s' if small else '');u=lambda x:f'url(#{p}-{x})';O=BODY(c.get('ears',ROUND));T=c.get('shape',TAIL);l,s=c['l'],c['s'];ed=c.get('edge','#aeb6bf');g=-1 if c.get('flip') else 1
    blur=lambda n,v,y=20:f'<filter id="{p}-{n}" x="-{y}%" y="-{y*4 if n=="chin" else y}%" width="{100+2*y}%" height="{100+2*(y*4 if n=="chin" else y)}%"><feGaussianBlur stdDeviation="{v}"/></filter>'
    def eye(x,y):
        e='M1 -23C13 -23 19 -11 18 2C17 15 9 23 -1 23C-13 22 -19 11 -18 -2C-17 -15 -10 -23 1 -23Z'; o=f'<path transform="translate({x} {y}) rotate(-8)" d="{e}" fill="{l}"/>'
        if 'eye' in c: o=f'<path transform="translate({x} {y}) rotate(-8) scale(1.08)" d="{e}" fill="{l}"/><path transform="translate({x} {y}) rotate(-8) scale(.88)" d="{e}" fill="{c["eye"]}"/><path transform="translate({x} {y+1}) rotate(-8) scale({".5 .6" if small else ".7 .76"})" d="{e}" fill="{l}"/>'
        return f'<g class="eye">{o}<path transform="translate({x+6*g} {y-9})" d="M.4 -6.500C4 -6 6 -3 5.800 .4C5.500 4 3 6.400 -.4 6.300C-4 6 -6 3 -5.800 -.4C-5.500 -4 -3 -6.500 .4 -6.500Z" fill="#fff"/></g>'
    ey=-24 if 'ears' in c else 0
    inner=''.join(f'<path d="{blot(x,y+ey,19 if not ey else 20,r,i+40,1.1 if not ey else 1.4)}" fill="{c["d"]}" filter="{u("soft")}"/>' for i,(x,y,r) in enumerate(((60,86,-60 if not ey else -80),(300,64,64 if not ey else 100))))
    if ey: inner+=f'<g fill="{l}" filter="{u("soft")}"><path d="M0 -14H78L62 36C48 28 34 32 10 46Z"/><path d="M270 -40H350L344 32C330 20 308 14 286 20Z"/></g>'
    mk=(f'<path d="{c["mark"]}" fill="{s}" opacity=".88"/>' if 'mark' in c else '')
    if 'spots' in c:
        mk+=f'<path class="spots" d="{spots(c["spots"],small)}" fill="{s}" opacity="{".95" if k=="black-panther" else ".82"}"/>'
        if c.get('cloud'): mk+=f'<path d="{spots([(a,x+2,y+2,z*.55,r,q) for a,x,y,z,r,q in c["spots"]],small)}" fill="{c["d"]}" opacity=".9"/>'
    if c.get('brow'): mk+=f'<g fill="{c["h"]}" filter="{u("muz")}"><path d="{blot(120,206,13,-14,8,1.8)}"/><path d="{blot(288,166,13,-14,9,1.8)}"/></g>'
    ruff=''
    if c.get('ring'): ruff=f'<path d="{MUZ}" transform="translate(216 266) scale(1.2 1.22) translate(-216 -266)" fill="{s}" opacity=".5" filter="{u("muz")}"/>'
    muz=ruff+f'<path d="{MUZ}" fill="{c["m"]}" filter="{u("muz")}"/>'
    if c.get('tear'): muz+=f'<g fill="{s}" opacity=".85"><path d="M144 262C152 270 156 282 154 298C146 292 142 282 138 270Z"/><path d="M272 224C270 236 274 248 284 258C286 248 284 238 280 229Z"/></g>'
    tl=''.join(f'<path d="{d}" fill="{l if ey else s}" opacity="{".95" if i==0 else ".82"}"/>' for i,d in enumerate(c['tail']))
    if k=='black-panther': tl=f'<path d="{TIP}" fill="{l}" opacity=".45"/>'
    J='stroke-linejoin="round"'
    o=f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 500"'+(f' width="{size}" height="{size}"' if size else '')+f' role="img" aria-label="{c["n"]} cub"><title>{c["n"]} cub</title><defs><clipPath id="{p}-tile"><rect width="500" height="500" rx="{120 if tile else 0}"/></clipPath><clipPath id="{p}-body"><path d="{O}"/></clipPath><clipPath id="{p}-tail"><path d="{T}"/></clipPath><radialGradient id="{p}-light" cx="40%" cy="16%" r="58%"><stop offset="0" stop-color="{c["h"]}" stop-opacity=".75"/><stop offset="1" stop-color="{c["h"]}" stop-opacity="0"/></radialGradient>{blur("soft",3.5,30)}{blur("muz",6,30)}{blur("in",8)}{blur("chin",8,30)}</defs><g clip-path="{u("tile")}">'
    if tile: o+='<g id="tile"><rect width="500" height="500" fill="#33373d"/></g>'
    o+=('<g transform="translate(34 72)">' if g==1 else '<g transform="translate(466 72) scale(-1 1)">')
    o+=f'<g class="edge" fill="{ed}" stroke="{ed}" {J}><path d="{T}" stroke-width="20"/><path d="{O}" stroke-width="20"/><path d="{O}" transform="translate(5 7)" stroke-width="18"/></g>'
    o+=f'<g class="tail"><path d="{T}" fill="{c["a"]}"/><g clip-path="{u("tail")}">{tl}<path d="{T}" fill="none" stroke="{c["d"]}" stroke-width="24" filter="{u("in")}" opacity=".7"/></g><path d="{T}" fill="none" stroke="{l}" stroke-width="13" {J}/></g>'
    o+=f'<path d="{O}" transform="translate(5 7)" fill="{l}" stroke="{l}" stroke-width="11" {J}/><path d="{O}" fill="{c["a"]}" stroke="{l}" stroke-width="13" {J}/><g clip-path="{u("body")}"><rect x="-40" y="-40" width="480" height="500" fill="{u("light")}"/>{inner}{mk}'
    o+=f'<path d="M36 318C72 350 130 362 178 354C236 346 288 328 320 306" fill="none" stroke="{c["d"]}" stroke-width="20" stroke-linecap="round" filter="{u("chin")}" opacity=".8"/><path d="{O}" fill="none" stroke="{c["d"]}" stroke-width="24" filter="{u("in")}" opacity=".7"/>{muz}<path d="{O}" fill="none" stroke="{l}" stroke-width="13" {J}/></g>'
    if not small: o+=f'<path class="whiskers" d="{WHISK}" fill="none" stroke="{c.get("wh",l)}" stroke-width="4.500" stroke-linecap="round"/>'
    o+=eye(126,247)+eye(291,207)+f'<g transform="translate(213 236) rotate(-13)"><path d="M-12 -7C-6 -11 6 -11 12 -7C13 0 5 7 0 7C-5 7 -13 0 -12 -7Z" fill="{l}"/><path d="M-15 15C-10 22 -3 21 0 14C3 21 10 22 15 15" fill="none" stroke="{l}" stroke-width="5.500" stroke-linecap="round" {J}/></g></g></g></svg>'
    return o

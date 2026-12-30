"""Draws the Irbis logo wherever it is needed: Resources/brand/wordmark.svg (the leopard and "Irbis"), Resources/brand/mark.svg, the app icon's Brand/AppIcon.icon and the phone page.
The logo is five shapes. The space between them is the head of a snow leopard. Do not change the shapes.
Usage: logo.py inter-latin-wght-normal.woff2   (from the @fontsource-variable/inter package; needs fontTools and brotli). Then run Brand/make.sh."""
import os, re, sys
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
H = os.path.dirname(os.path.abspath(__file__)); N = H + '/..'
EAR, BROW, EYE, JAW = 'M102 88C90 62 98 38 120 30C142 36 154 52 156 70C134 66 116 72 102 88Z', 'M172 66C204 54 242 70 262 104C270 114 282 118 292 126C300 134 298 148 288 154C276 152 268 142 256 134C232 122 214 88 172 66Z', 'M184 126C197 113 219 115 232 133C215 141 196 139 184 126Z', 'M290 170C292 194 268 212 226 208C240 202 250 192 256 180C266 180 278 176 290 170Z'
# The long neck goes beside the name, the short one stands alone.
LONG, SHORT = 'M88 108C136 124 172 172 168 252C136 204 60 184 -60 202C16 178 90 164 88 108Z', 'M88 108C136 124 170 172 166 252C140 212 92 190 22 196C64 174 90 148 88 108Z'
HEAD = EAR + BROW + EYE + JAW; MARK = HEAD + SHORT
f = TTFont(sys.argv[1]); f = instantiateVariableFont(f, {'wght': 600}); g, cmap, em = f.getGlyphSet(), f.getBestCmap(), f['head'].unitsPerEm
size, x, base, word = 284, 386, 230, ''
for i, c in enumerate('Irbis'):
    n = cmap[ord(c)]; k = size / em
    if i == 0: x -= f['glyf'][n].xMin * k
    p = SVGPathPen(g, ntos=lambda v: f'{v:.1f}'.rstrip('0').rstrip('.')); g[n].draw(TransformPen(p, (k, 0, 0, -k, x, base))); word += p.getCommands(); right = x + f['glyf'][n].xMax * k; x += g[n].width * k - .05 * size * (.6 if i == 0 else 1)
box = (-60, 4, round(right) + 60, 252)
def put(p, s): open(N + '/' + p, 'w').write(s + '\n')
put('Resources/brand/wordmark.svg', f'<svg xmlns="http://www.w3.org/2000/svg" width="{box[2]}" height="{box[3]}" viewBox="{box[0]} {box[1]} {box[2]} {box[3]}"><path fill="#F5F5F5" d="{HEAD}{LONG}{word}"/></svg>')
put('Resources/brand/mark.svg', f'<svg xmlns="http://www.w3.org/2000/svg" width="280" height="226" viewBox="20 28 280 226"><path fill="#F5F5F5" d="{MARK}"/></svg>')
put('Brand/AppIcon.icon/Assets/mark.svg', f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 100 100"><path transform="translate(13 20.1) scale(.264286) translate(-20 -28)" fill="#E8EAED" d="{MARK}"/></svg>')
page = N + '/../relay/page/index.html'; s = open(page).read()
s = re.sub(r'<symbol id="mark".*?</symbol>', f'<symbol id="mark" viewBox="20 28 280 226"><path d="{MARK}" fill="currentColor" stroke="none"/></symbol>', s, count=1, flags=re.S)
w0 = 384; s = re.sub(r'<symbol id="word".*?</symbol>', f'<symbol id="word" viewBox="{w0} 4 {round(right) - w0 + 2} 232"><path d="{word}" fill="currentColor" stroke="none"/></symbol>', s, count=1, flags=re.S); open(page, 'w').write(s)
print('lockup', box, 'word', round(right) - w0 + 2, 232)

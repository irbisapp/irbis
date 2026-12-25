"""Makes Resources/brand/wordmark.svg: "NOKTO" in Saira Expanded (width 125, weight 600), as outlines.
Usage: wordmark.py saira-latin-wdth-normal.woff2   (from the @fontsource-variable/saira package; needs fontTools and brotli)"""
import os, sys
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.boundsPen import BoundsPen
f = TTFont(sys.argv[1]); print({a.axisTag: (a.minValue, a.maxValue) for a in f['fvar'].axes}); f = instantiateVariableFont(f, {'wdth': 125, 'wght': 600})
g, cmap, em = f.getGlyphSet(), f.getBestCmap(), f['head'].unitsPerEm; gap = .06 * em; x = 0; d = []; box = None
for c in 'NOKTO':
    n = cmap[ord(c)]; b = BoundsPen(g); g[n].draw(TransformPen(b, (1, 0, 0, -1, x, 0))); q = b.bounds; box = q if box is None else (min(box[0], q[0]), min(box[1], q[1]), max(box[2], q[2]), max(box[3], q[3]))
    p = SVGPathPen(g, ntos=lambda v: f'{v:.1f}'.rstrip('0').rstrip('.')); g[n].draw(TransformPen(p, (1, 0, 0, -1, x, 0))); d.append(p.getCommands()); x += g[n].width + gap
w, h = box[2] - box[0], box[3] - box[1]
open(os.path.dirname(os.path.abspath(__file__)) + '/../Resources/brand/wordmark.svg', 'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w:.0f}" height="{h:.0f}" viewBox="{box[0]:.1f} {box[1]:.1f} {w:.1f} {h:.1f}"><path fill="#F5F5F5" d="{"".join(d)}"/></svg>\n'); print('wordmark', round(w), round(h), round(w / h, 2))

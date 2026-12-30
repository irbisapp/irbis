"""The cubs of the app: every cub without its eyes, and three pairs of eyes to lay over it. Nothing else of a cub changes.
Usage: python3 draw-poses.py OUT  (writes one SVG per cub, size and part; native/Resources/cubs has them as sheets of four)"""
import importlib.util,os,re,sys
D=os.path.dirname(os.path.abspath(__file__));q=importlib.util.spec_from_file_location('draw',D+'/draw-cubs.py');m=importlib.util.module_from_spec(q);q.loader.exec_module(m)
PARTS=('cat','open','happy','asleep')
LID={'happy':'M-19 8C-13 -11 13 -11 19 8','asleep':'M-18 -4C-11 10 11 10 18 -4'}
def part(k,p,small):
    s=m.svg(k,small=small,tile=False);eyes=re.findall(r'<g class="eye">.*?</g>',s);assert len(eyes)==2
    if p=='cat': return s.replace(eyes[0],'').replace(eyes[1],'')
    c=m.C[k];go='translate(34 72)' if not c.get('flip') else 'translate(466 72) scale(-1 1)';ink=c['wh'] if 'wh' in c else c['l']
    if p!='open': eyes=[f'<path transform="translate({x} {y+4}) rotate(-13)" d="{LID[p]}" fill="none" stroke="{ink}" stroke-width="{12 if small else 8.5}" stroke-linecap="round"/>' for x,y in((126,247),(291,207))]
    return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 500 500"><g transform="{go}">{"".join(eyes)}</g></svg>'
if __name__=='__main__':
    o=sys.argv[1];os.makedirs(o,exist_ok=True)
    for k in m.C:
        for small in(0,1):
            for p in PARTS: open(f'{o}/{k}-{p}{"-small" if small else ""}.svg','w').write(part(k,p,small))

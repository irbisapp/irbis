#!/usr/bin/env python3
"""One real Claude fix in a throwaway project: point, Enter, proof, Keep, Undo. `real.py MODEL pause MODEL_ID` gives it a tiny budget instead: pause, compact, stop here. Uses a little of your plan. Your own Nokto data is not touched."""
import json, os, shutil, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.path.realpath(tempfile.mkdtemp(prefix='nokto-real-')); P = D + '/coffee-shop'; OUT = R + '/native/build/ui'; os.makedirs(P + '/src'); os.makedirs(P + '/test'); os.makedirs(OUT, exist_ok=True)
put = lambda f, t: open(P + '/' + f, 'w').write(t)
put('package.json', '{ "name": "coffee-shop", "scripts": { "test": "node --test" } }\n'); put('src/cart.js', "// Adds up a cart. Prices are in cents.\nfunction total(items, coupon) {\n  const sum = items.reduce((t, i) => t + i.price * i.count, 0)\n  return Math.round(sum * (1 - coupon.percent / 100))\n}\nmodule.exports = { total }\n")
put('test/cart.test.js', "const test = require('node:test')\nconst assert = require('node:assert')\nconst { total } = require('../src/cart')\n\ntest('adds up a cart without a coupon', () => {\n  assert.equal(total([{ price: 420, count: 2 }]), 840)\n})\n")
g = lambda *a: subprocess.run(['git', '-C', P, '-c', 'user.name=t', '-c', 'user.email=t@t', *a], check=True, capture_output=True, text=True).stdout
g('init', '-q', '-b', 'main'); g('add', '.'); g('commit', '-qm', 'x')
model = sys.argv[1] if len(sys.argv) > 1 else 'Claude Haiku 5.5'
steps = [['wait', 9000 if 'pause' not in sys.argv else 9000], ['type', 'npm test'], ['key', 'return'], ['ran'], ['wait', 300], ['cmd', 'k'], ['key', 'return'], ['model', model], ['wait', 100], ['state'], ['ui', OUT + '/real-say.png'], ['key', 'return'], ['card', 'Fixed', 150], ['wait', 300], ['ui', OUT + '/real-fixed.png'], ['state'], ['cmd', 'u'], ['wait', 200], ['usage'], ['ui', OUT + '/real-usage.png'], ['key', 'escape'], ['agent', 'Fix'], ['press', 'Keep'], ['card', 'Kept'], ['wait', 800], ['state'], ['shell', 'git -C "%s" diff --stat; git -C "%s" diff --cached --stat; cd "%s" && node --test 2>&1 | grep -E "pass|fail"' % (P, P, P)], ['agent', 'Fix'], ['press', 'Undo Keep'], ['card', 'Fixed'], ['wait', 800], ['state'], ['shell', 'git -C "%s" status --short | wc -l' % P], ['quit']]
if 'pause' in sys.argv: # the window size is made up, so that the offer to compact shows
  os.makedirs(D + '/data'); json.dump({'budget': 15000, 'windows': {sys.argv[3]: 15000}}, open(D + '/data/settings.json', 'w'))
  steps = steps[:steps.index(['card', 'Fixed', 150])] + [['card', 'Budget used', 100], ['agent', 'Fix'], ['wait', 300], ['usage'], ['ui', OUT + '/real-paused.png'], ['press', 'Compact'], ['card', 'Working'], ['card', 'Budget used', 100], ['wait', 300], ['ui', OUT + '/real-compacted.png'], ['state'], ['press', 'Stop here'], ['ready', 1], ['state'], ['shell', 'cat "%s"/data/cards/*/log.jsonl | tail -4 | cut -c1-300' % D], ['quit']]
open(D + '/steps', 'w').write('\n'.join(map(json.dumps, steps)))
subprocess.run([R + '/native/build/NoktoDriver.app/Contents/MacOS/Nokto'], env={**os.environ, 'NOKTO_DATA': D + '/data', 'NOKTO_PROJECT': P, 'NOKTO_SCRIPT': D + '/steps', 'NOKTO_OUT': D + '/out'}, cwd=D, timeout=200)
for l in open(D + '/out'):
  d = json.loads(l); print(json.dumps({k: d[k] for k in ('cards', 'covers', 'changes', 'failed', 'text', 'shell', 'panel', 'meter', 'ask') if k in d}))
print(D)

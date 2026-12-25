#!/usr/bin/env python3
"""One agent, for real, in a throwaway project: point at a failing test, Fixed, Keep, Undo Keep, Redirect (the same session again), then a second one that is stopped.

  perf/agent.py 'GPT-5.6-Luna' [settings.json text]      uses a little of your plan
"""
import json, os, shutil, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); D = os.path.realpath(tempfile.mkdtemp(prefix='nokto-agent-')); P = D + '/shop'; OUT = R + '/native/build/ui'; os.makedirs(P + '/src'); os.makedirs(OUT, exist_ok=True); model = sys.argv[1]; tag = ''.join(c for c in model.lower() if c.isalnum())
def put(f, t): open(P + '/' + f, 'w').write(t)
put('package.json', '{ "name": "shop", "scripts": { "test": "node --test" } }\n'); put('src/cart.js', "// Adds up a cart. Prices are in cents.\nfunction total(items, coupon) {\n  const sum = items.reduce((t, i) => t + i.price, 0)\n  return sum - coupon.amount\n}\nmodule.exports = { total }\n")
put('cart.test.js', "const test = require('node:test')\nconst assert = require('node:assert')\nconst { total } = require('./src/cart')\n\ntest('adds up a cart without a coupon', () => {\n  assert.equal(total([{ price: 200 }, { price: 300 }]), 500)\n})\n")
g = lambda *a: subprocess.run(['git', '-C', P, '-c', 'user.name=t', '-c', 'user.email=t@t', *a], check=True, capture_output=True, text=True).stdout
g('init', '-q', '-b', 'main'); g('add', '.'); g('commit', '-qm', 'x'); os.makedirs(D + '/data')
if len(sys.argv) > 2: open(D + '/data/settings.json', 'w').write(sys.argv[2])
left = "ps -Eww -axo pid,command | grep 'NOKTO_OWNER=' | grep '%s' | grep -vc grep" % os.path.basename(D)
steps = [['wait', 12000], ['type', 'npm test'], ['key', 'return'], ['ran'], ['wait', 300], ['cmd', 'k'], ['key', 'return'], ['model', model], ['wait', 100], ['ui', f'{OUT}/agent-{tag}-say.png'], ['key', 'return'], ['wait', 4000], ['agent', 'Fix'], ['ui', f'{OUT}/agent-{tag}-working.png'],
  ['card', 'Fixed', 170], ['wait', 300], ['ui', f'{OUT}/agent-{tag}-fixed.png'], ['state'], ['press', 'Keep'], ['card', 'Kept'], ['wait', 800], ['shell', f'cd "{P}" && git status --short; node --test 2>&1 | grep -E "^. (pass|fail)"'], ['agent', 'Fix'], ['press', 'Undo Keep'], ['card', 'Fixed'], ['wait', 800], ['shell', f'git -C "{P}" status --short | wc -l'],
  ['agent', 'Fix'], ['press', 'Redirect'], ['type', 'Add the comment "coupon is optional" on its own line above the function in src/cart.js. Change nothing else.'], ['key', 'return'], ['card', 'Working'], ['card', 'Fixed', 170], ['shell', f'grep -h "coupon is optional" "{D}"/data/cards/*/change.diff'], ['state'],
  ['press', 'Files'], ['cmd', 'k'], ['file-row', 'package.json'], ['model', model], ['type', 'Read every file here twice, then write a long story about a shop into story.txt'], ['key', 'return'], ['count', 2], ['press', 'Agents'], ['wait', 6000], ['agent', 'Read every'], ['press', 'Stop'], ['wait', 3000], ['ui', f'{OUT}/agent-{tag}-stopped.png'], ['state'], ['shell', left + '; true'], ['quit']]
if 'ask' in sys.argv: # needs the network, so it has to ask
  steps = [['wait', 12000], ['press', 'Files'], ['cmd', 'k'], ['file-row', 'package.json'], ['model', model], ['menu'], ['type', 'Use curl to save https://example.com as page.html in this folder. Do not write the file any other way.'], ['key', 'return'], ['press', 'Agents'], ['card', 'Needs you', 100], ['agent', 'Use curl'], ['wait', 300], ['ui', f'{OUT}/agent-{tag}-ask.png'], ['state'], ['press', 'Allow once'], ['ready', 1], ['wait', 500], ['state'], ['shell', f'cat "{D}"/data/cards/*/change.diff | grep -c "Example Domain"; ' + left + '; true'], ['quit']]
open(D + '/steps', 'w').write('\n'.join(map(json.dumps, steps)))
subprocess.run([R + '/native/build/NoktoDriver.app/Contents/MacOS/Nokto'], env={**os.environ, 'NOKTO_DATA': D + '/data', 'NOKTO_PROJECT': P, 'NOKTO_SCRIPT': D + '/steps', 'NOKTO_OUT': D + '/out'}, cwd=D, timeout=520)
for l in open(D + '/out'):
  d = json.loads(l); print(json.dumps({k: ([[c['request'][:20], c['word'], c['files']] for c in d[k]] if k == 'cards' else d[k]) for k in ('cards', 'failed', 'text', 'shell', 'ask') if k in d}))
for c in sorted(os.listdir(D + '/data/cards')):
  f = D + '/data/cards/' + c + '/log.jsonl'
  if os.path.exists(f): print('--', c); print('\n'.join(json.loads(l)['kind'] + ': ' + json.loads(l)['text'][:160].replace('\n', ' / ') for l in open(f)))
print(D)

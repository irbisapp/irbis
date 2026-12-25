#!/usr/bin/env python3
"""Walks the real app through one agent of each kind in a throwaway project and saves pictures to native/build/ui."""
import json, os, shutil, subprocess, sys, tempfile
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__))); home = os.path.realpath(tempfile.mkdtemp(prefix='cue-shots-')); P = home + '/coffee-shop'; OUT = R + '/native/build/ui'; os.makedirs(OUT, exist_ok=True); os.makedirs(home + '/fake')
files = {
 'package.json': '{\n  "name": "coffee-shop",\n  "scripts": { "test": "node --test" }\n}\n',
 'src/cart.js': "// Adds up a cart. Prices are in cents.\nfunction total(items, coupon) {\n  const sum = items.reduce((t, i) => t + i.price * i.count, 0)\n  return Math.round(sum * (1 - coupon.percent / 100))\n}\nmodule.exports = { total }\n",
 'src/menu.js': "module.exports = [\n  { name: 'Flat white', price: 420 },\n  { name: 'Filter', price: 310 }\n]\n",
 'src/receipt.js': "const { total } = require('./cart')\nmodule.exports = items => `Total: $${(total(items) / 100).toFixed(2)}`\n",
 'test/cart.test.js': "const test = require('node:test')\nconst assert = require('node:assert')\nconst { total } = require('../src/cart')\n\ntest('adds up a cart without a coupon', () => {\n  assert.equal(total([{ price: 420, count: 2 }]), 840)\n})\n",
 'README.md': '# Coffee shop\n\nA tiny shop for trying things.\n', '.gitignore': 'node_modules\n' }
for f, t in files.items(): os.makedirs(os.path.dirname(f'{P}/{f}') or P, exist_ok=True); open(f'{P}/{f}', 'w').write(t)
g = lambda *a: subprocess.run(['git', '-C', P, '-c', 'user.name=t', '-c', 'user.email=t@t', *a], check=True, stdout=subprocess.DEVNULL)
g('init', '-q', '-b', 'main'); g('add', '.'); g('commit', '-qm', 'x'); open(P + '/README.md', 'a').write('Open daily.\n'); open(P + '/notes.txt', 'w').write('Buy oat milk\n'); open(home + '/.zshrc', 'w').write("PROMPT='%F{blue}%1~%f %% '\n")
node = os.path.dirname(shutil.which('node')); photo = sys.argv[2] if len(sys.argv) > 2 else ''
fix = '[sleep 1500] [sub src/cart.js coupon.percent=>(coupon?.percent ?? 0)] [say A cart without a coupon now counts as 0 percent off, so `total` no longer reads a missing value.]'
json.dump({'Fix this error': fix, 'Resize the menu photos': '[ask npm install sharp]'}, open(home + '/fake/plan.json', 'w'))
S = {
 'main': [['until', '% ?$'], ['retina'], ['size', 1440, 868], ['wait', 900], ['ui', OUT + '/1-empty.png'], ['type', 'npm test'], ['key', 'return'], ['until', 'duration_ms[^\\n]*\\n(.|\\n)*% ?$'], ['wait', 300], ['cmd', 'k'], ['wait', 200], ['state'], ['ui', OUT + '/2-point.png'], ['key', 'return'], ['wait', 200], ['ui', OUT + '/3-say.png'], ['key', 'down'], ['wait', 60], ['key', 'return'], ['wait', 2300], ['ui', OUT + '/4-working.png'], ['state'], ['card', 'Fixed'], ['wait', 300], ['ui', OUT + '/5-fixed.png'], ['ui', OUT + '/5-fixed-white.png', 'white']] + ([['ui', OUT + '/5-fixed-photo.png', photo]] if photo else []) + [['state'],
  ['cmd', 'k'], ['file-row', 'README.md'], ['wait', 100], ['type', 'Resize the menu photos'], ['wait', 100], ['ui', OUT + '/6-say-file.png'], ['key', 'return'], ['card', 'Needs you'], ['wait', 300], ['ui', OUT + '/6-needs-you.png'], ['press', 'Deny'], ['card', 'Done, not verified'], ['state'], ['wait', 100],
  ['press', 'Keep'], ['card', 'Kept'], ['wait', 600], ['state'], ['ui', OUT + '/7-kept.png'], ['press', 'Undo Keep'], ['wait', 600], ['state'], ['cmd', ','], ['wait', 200], ['ui', OUT + '/8-settings.png'], ['key', 'escape'], ['wait', 100], ['type', 'echo typing goes to the shell'], ['key', 'return'], ['until', 'shell\nc'], ['state']],
}[sys.argv[1] if len(sys.argv) > 1 else 'main']
open(home + '/steps', 'w').write('\n'.join(map(json.dumps, S + [['quit']])))
env = {'HOME': home, 'SHELL': '/bin/zsh', 'PATH': node + ':/usr/bin:/bin', 'USER': os.environ['USER'], 'CUE_PROJECT': P, 'CUE_SCRIPT': home + '/steps', 'CUE_OUT': home + '/out', 'CUE_FAKE_AGENT': R + '/tests/fake-agent.mjs', 'CUE_FAKE_NODE': node + '/node', 'CUE_FAKE_DIR': home + '/fake'}
p = subprocess.run([R + '/native/build/Cue.app/Contents/MacOS/Cue'], env=env, cwd=home, timeout=80); print('exit', p.returncode, home); print(open(home + '/out').read())

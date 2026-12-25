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
 'src/app.ts': 'export {}\n', 'src/old.py': 'print(1)\n', 'App.swift': 'print(1)\n', 'Dockerfile': 'FROM node\n', 'LICENSE': 'MIT\n', 'data.csv': 'a,b\n', 'run.sh': 'npm start\n', 'logo.svg': '<svg/>\n', 'notes.ipynb': '{}\n', '.env.example': 'A=1\n', 'README.md': '# Coffee shop\n\nA tiny shop for trying things.\n', '.gitignore': 'node_modules\n' }
for f, t in files.items(): os.makedirs(os.path.dirname(f'{P}/{f}') or P, exist_ok=True); open(f'{P}/{f}', 'w').write(t)
g = lambda *a: subprocess.run(['git', '-C', P, '-c', 'user.name=t', '-c', 'user.email=t@t', *a], check=True, stdout=subprocess.DEVNULL)
g('init', '-q', '-b', 'main'); g('add', '.'); g('commit', '-qm', 'x'); open(P + '/README.md', 'a').write('Open daily.\n'); open(P + '/notes.txt', 'w').write('Buy oat milk\n'); open(home + '/.zshrc', 'w').write("PROMPT='%F{blue}%1~%f %% '\n")
node = os.path.dirname(shutil.which('node')); photo = sys.argv[2] if len(sys.argv) > 2 else ''
fix = '[sleep 1500] [sub src/cart.js coupon.percent=>(coupon?.percent ?? 0)] [say A cart without a coupon now counts as 0 percent off, so `total` no longer reads a missing value.]'
json.dump({'Fix this error': fix, 'Resize the menu photos': '[ask npm install sharp]'}, open(home + '/fake/plan.json', 'w'))
S = {
 'main': [['until', '% ?$'], ['retina'], ['size', 1440, 868], ['wait', 900], ['ui', OUT + '/1-empty.png'], ['type', 'npm test'], ['key', 'return'], ['until', 'duration_ms[^\\n]*\\n(.|\\n)*% ?$'], ['wait', 500], ['ui', OUT + '/2-marks.png'], ['cmd', 'k'], ['wait', 200], ['state'], ['ui', OUT + '/2-point.png'], ['key', 'return'], ['wait', 200], ['ui', OUT + '/3-say.png'], ['key', 'return'], ['wait', 1700], ['ui', OUT + '/4-working.png'], ['agent', 'Fix'], ['wait', 200], ['ui', OUT + '/4-working-details.png'], ['card', 'Fixed'], ['wait', 500], ['ui', OUT + '/5-fixed.png'], ['ui', OUT + '/5-fixed-white.png', 'white'], ['press', 'Show changes side by side'], ['wait', 300], ['ui', OUT + '/5-beside.png'], ['press', 'Show changes inline']] + ([['ui', OUT + '/5-fixed-photo.png', photo]] if photo else []) + [['state'], ['press', 'Close details'],
  ['press', 'Files'], ['wait', 100], ['ui', OUT + '/6-files.png'], ['cmd', 'k'], ['file-row', 'README.md'], ['wait', 100], ['type', 'Resize the menu photos'], ['wait', 100], ['ui', OUT + '/6-say-file.png'], ['key', 'return'], ['card', 'Needs you'], ['wait', 300], ['ui', OUT + '/6-calls.png'], ['press', 'Agents'], ['wait', 100], ['ui', OUT + '/6-needs-you.png'], ['agent', 'Resize'], ['wait', 100], ['ui', OUT + '/6-needs-you-details.png'], ['press', 'Deny'], ['card', 'Done, not verified'], ['wait', 100],
  ['agent', 'Fix'], ['press', 'Keep'], ['card', 'Kept'], ['wait', 600], ['agent', 'Fix'], ['wait', 200], ['state'], ['ui', OUT + '/7-kept.png'], ['press', 'Undo Keep'], ['wait', 600], ['press', 'Redirect'], ['wait', 100], ['ui', OUT + '/7-redirect.png'], ['key', 'escape'], ['press', 'Close details'], ['cmd', ','], ['wait', 200], ['ui', OUT + '/8-settings.png'], ['key', 'escape'], ['wait', 100], ['type', 'echo typing goes to the shell'], ['key', 'return'], ['until', 'shell\\nc'], ['state']],
}[sys.argv[1] if len(sys.argv) > 1 else 'main']
open(home + '/steps', 'w').write('\n'.join(map(json.dumps, S + [['quit']])))
env = {'HOME': home, 'SHELL': '/bin/zsh', 'PATH': node + ':/usr/bin:/bin', 'USER': os.environ['USER'], 'CUE_PROJECT': P, 'CUE_SCRIPT': home + '/steps', 'CUE_OUT': home + '/out', 'CUE_FAKE_AGENT': R + '/tests/fake-agent.mjs', 'CUE_FAKE_NODE': node + '/node', 'CUE_FAKE_DIR': home + '/fake'}
p = subprocess.run([R + '/native/build/CueDriver.app/Contents/MacOS/Cue'], env=env, cwd=home, timeout=80); print('exit', p.returncode, home); print(open(home + '/out').read())

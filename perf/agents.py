#!/usr/bin/env python3
"""Irbis with four fake agents printing at once, then after they finish. The agents' own processes are listed apart."""
import json, os, shutil, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
home = os.path.realpath(tempfile.mkdtemp(prefix='irbis-agents-')); b = m.ROOT + '/native/build/IrbisDriver.app'; subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True); node = shutil.which('node')
try:
  m.prepare(home, 'irbis-native'); os.makedirs(home + '/fake'); json.dump({f'Job {i}': f'[write out{i}.txt x] [flood 24000]' for i in range(4)}, open(home + '/fake/plan.json', 'w'))
  one = lambda i: ([['press', 'Files']] if i else []) + [['cmd', 'k'], ['file-row', f'file{i}.js'], ['type', f'Job {i}'], ['key', 'return'], ['wait', 300]]
  steps = [['until', '% ?$'], ['retina'], ['size', 1412, 850], ['wait', 4000], ['mark', 'idle', 300]] + sum((one(i) for i in range(4)), []) + [['wait', 6000], ['mark', 'four_agents', 6000], ['latency', 40], ['state'], ['wait', 1000], ['card', 'Done, not verified'], ['wait', 9000], ['mark', 'after', 500], ['state'], ['quit']]
  open(home + '/steps', 'w').write('\n'.join(map(json.dumps, steps))); env = {**m.clean_env(home, 'irbis-native'), 'PATH': os.path.dirname(node) + ':/usr/bin:/bin', 'NOKTO_SCRIPT': home + '/steps', 'NOKTO_OUT': home + '/out', 'NOKTO_FAKE_AGENT': m.ROOT + '/tests/fake-agent.mjs', 'NOKTO_FAKE_NODE': node, 'NOKTO_FAKE_DIR': home + '/fake'}
  p = subprocess.Popen([m.exe(b)], env=env, cwd=home, stdout=subprocess.DEVNULL); seen, res, end = 0, {}, time.time() + 85
  while time.time() < end and p.poll() is None:
    ls = open(home + '/out').read().split('\n')[:-1] if os.path.exists(home + '/out') else []
    for l in ls[seen:]:
      d = json.loads(l); seen += 1
      if 'mark' in d:
        if d['mark'] == 'four_agents': s = m.sample(p.pid, b, 4); res['four_agents_mb'] = round(s['memory'] / 1048576, 1); res['their_processes_mb'] = round(s['inside'] / 1048576, 1); res['cpu_percent'] = s['cpu_percent']
        else: res[d['mark'] + '_mb'] = round(m.mem(m.split(p.pid, b)[0]) / 1048576, 1)
      elif 'cards' in d: res.setdefault('cards', []).append([c['word'] for c in d['cards']])
      else: res.update(d)
    time.sleep(.03)
  if p.poll() is None: p.terminate(); res['failed'] = 'timed out'
  m.crashed(p, res)
  print(json.dumps(res))
finally: shutil.rmtree(home, ignore_errors=True)

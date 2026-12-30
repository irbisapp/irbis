#!/usr/bin/env python3
"""One busy terminal and four fake agents for MINUTES, memory every 10 seconds.

  perf/soak.py IRBIS_DRIVER_COPY MINUTES OUT.csv
"""
import json, os, shutil, statistics, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
b, mins, out = sys.argv[1], float(sys.argv[2]), sys.argv[3]; home = os.path.realpath(tempfile.mkdtemp(prefix='irbis-soak-')); node = shutil.which('node')
subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True)
try:
  m.prepare(home, 'irbis-native'); os.makedirs(home + '/fake'); rounds = int(mins * 60 / 2.2)
  # A chatty agent: a burst of 40 to 60 lines, then two seconds of thought. Never the same step twice, or Irbis would pause it for going in circles.
  json.dump({f'Job {i}': f'[write out{i}.txt x] ' + ' '.join(f'[flood {40 + (r + i) % 20} {r}] [sleep {2000 + r % 50}]' for r in range(rounds)) for i in range(4)}, open(home + '/fake/plan.json', 'w'))
  open(home + '/busy.sh', 'w').write("i=0; while :; do i=$((i+1)); for c in 1 2 3 4 5 6; do printf '\\033[3%dm%8d\\033[0m src/part%d.ts: the quick brown fox jumps over \\033[1mthe lazy dog\\033[0m\\n' $c $i $c; done; sleep 0.02; done\n")
  one = lambda i: ([['press', 'Files']] if i else []) + [['cmd', 'k'], ['file-row', f'file{i}.js'], ['type', f'Job {i}'], ['key', 'return'], ['wait', 300]]
  steps = [['until', '% ?$'], ['size', 1412, 850], ['wait', 4000]] + sum((one(i) for i in range(4)), []) + [['type', f'sh {home}/busy.sh'], ['key', 'return'], ['wait', int(mins * 60000)], ['state'], ['ctrl', 'c'], ['wait', 20000], ['state'], ['quit']]
  open(home + '/steps', 'w').write('\n'.join(map(json.dumps, steps))); env = {**m.clean_env(home, 'irbis-native'), 'PATH': os.path.dirname(node) + ':/usr/bin:/bin', 'IRBIS_SCRIPT': home + '/steps', 'IRBIS_OUT': home + '/out', 'IRBIS_FAKE_AGENT': m.ROOT + '/tests/fake-agent.mjs', 'IRBIS_FAKE_NODE': node, 'IRBIS_FAKE_DIR': home + '/fake'}
  p = subprocess.Popen([m.exe(b)], env=env, cwd=home, stdout=subprocess.DEVNULL); t0 = time.time(); rows = []; f = open(out, 'w'); f.write('seconds,app_mb,inside_mb,cpu_s,agents\n')
  while p.poll() is None and time.time() - t0 < mins * 60 + 120:
    app, other = m.split(p.pid, b)
    try: r = (round(time.time() - t0), round(m.mem(app) / 1048576, 1), round(m.mem(other) / 1048576, 1), round(m.cpu(app)[0], 1), len([x for x in other if 'node' in m.sh('/bin/ps', '-o', 'comm=', '-p', str(x))]))
    except Exception: break
    rows.append(r); f.write(','.join(map(str, r)) + '\n'); f.flush(); time.sleep(10)
  if p.poll() is None: p.terminate(); print('timed out')
  m.crashed(p, {}); print('exit', p.returncode)
  for l in open(home + '/out'):
    d = json.loads(l); print({k: ([c['word'] for c in d[k]] if k == 'cards' else str(d[k])[:300]) for k in ('cards', 'failed') if k in d})
  a = [r for r in rows if 60 < r[0] < mins * 60]; q = max(1, len(a) // 5); print('median MB per fifth', [statistics.median(r[1] for r in a[i:i + q]) for i in range(0, q * 5, q) if a[i:i + q]], 'max', max(r[1] for r in rows), 'last', rows[-1])
finally: shutil.rmtree(home, ignore_errors=True)

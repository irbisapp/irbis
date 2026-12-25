#!/usr/bin/env python3
"""Harder, scripted cases for the two Nokto apps: Retina memory, 40 MB of colored output, a full scrollback, typing delay.

  perf/load.py native | electron

Both windows are put on the Retina screen at the same size. Typing delay runs from the key event inside the app to the frame being handed to macOS. It leaves out the keyboard and the screen.
"""
import json, os, shutil, subprocess, sys, tempfile, threading, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
which = sys.argv[1]; home = os.path.realpath(tempfile.mkdtemp(prefix='nokto-load-')); b = m.DRIVER if which == 'native' else next(x for x in m.APPS['nokto-' + which] if os.path.exists(x))
subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True)
BLAST = 'zmodload zsh/datetime; a=$EPOCHREALTIME; cat ~/big; print $((EPOCHREALTIME-a)) > ~/took.tmp; mv ~/took.tmp ~/took\n'
try:
  m.prepare(home, 'nokto-' + which); open(home + '/b.sh', 'w').write(BLAST)
  with open(home + '/big', 'w') as f:
    i = 0
    while f.tell() < 40 << 20: f.write(''.join(f'\033[3{(i + k) % 8}m{i + k:>8}\033[0m src/part{(i + k) % 97}.ts: the quick brown fox jumps over \033[1mthe lazy dog\033[0m {(i + k) * 7919 % 100003}\n' for k in range(1000))); i += 1000
  env = m.clean_env(home, 'nokto-' + which); res = {'app': 'nokto-' + which}
  def take(name, pid): app, other = m.split(pid, b); res[name + '_mb'] = round(m.mem(app) / 1048576, 1)
  if which == 'native':
    steps = [['until', '% ?$'], ['retina'], ['size', 1412, 850], ['wait', 5000], ['mark', 'idle', 400], ['latency', 60], ['ctrl', 'c'], ['type', 'zsh ~/b.sh'], ['key', 'return'], ['file', home + '/took'], ['mark', 'after_output', 400], ['wait', 8000], ['mark', 'after_output_settled', 2000], ['quit']]
    open(home + '/steps', 'w').write('\n'.join(map(json.dumps, steps))); env.update(NOKTO_SCRIPT=home + '/steps', NOKTO_OUT=home + '/out')
    p = subprocess.Popen([m.exe(b)], env=env, cwd=home, stdout=subprocess.DEVNULL); seen = 0; end = time.time() + 80
    while time.time() < end:
      lines = open(home + '/out').read().split('\n')[:-1] if os.path.exists(home + '/out') else []
      for l in lines[seen:]:
        d = json.loads(l); seen += 1
        if 'mark' in d: take(d['mark'], p.pid); res['scale'] = d['scale']; res[d['mark'] + '_terminal_mb'] = round(d['terminal'] / 1048576, 1)
        else: res.update(d)
      if p.poll() is not None: break
      time.sleep(.02)
    else: p.terminate(); res['failed'] = 'timed out'
  else:
    p = subprocess.Popen(['node', m.HERE + '/load-electron.cjs', home], env={**os.environ, 'HOME': home}, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    for l in p.stdout:
      d = json.loads(l)
      if 'mark' in d: take(d['mark'], d['pid']); res['scale'] = d['scale']; p.stdin.write('ok\n'); p.stdin.flush()
      else: res.update(d)
    p.wait(20)
  if os.path.exists(home + '/took'): t = float(open(home + '/took').read()); res['output_s'] = round(t, 2); res['output_mb_per_s'] = round(40 / t)
  m.crashed(p, res)
  print(json.dumps(res))
finally: shutil.rmtree(home, ignore_errors=True)

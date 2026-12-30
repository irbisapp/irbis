#!/usr/bin/env python3
"""The same from outside for any terminal: one window on the Retina screen, 6 quiet seconds, 5 seconds of nonstop colored output, 10 quiet seconds.

  perf/burst.py irbis-native ghostty       one after the other

The shell starts the output itself, so no app needs special support. Memory is sampled 5 times a second.
"""
import json, os, shutil, statistics, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
RC = m.ZSHRC + '''
_go() { add-zsh-hook -d precmd _go; { sleep 6; } ; print $EPOCHREALTIME > ~/begin; integer n=0; local a=$EPOCHREALTIME; while (( EPOCHREALTIME - a < 5 )); do cat ~/big; n+=1; done; print $n $((EPOCHREALTIME - a)) $COLUMNS $LINES > ~/end }
autoload -Uz add-zsh-hook; add-zsh-hook precmd _go
'''
def one(name):
  b = next((x for x in m.APPS[name] if os.path.exists(x)), None)
  if not b: return dict(app=name, skipped='not installed')
  if m.running(b): return dict(app=name, skipped='already running, left alone')
  home = os.path.realpath(tempfile.mkdtemp(prefix='irbis-burst-'))
  try:
    m.prepare(home, name); open(home + '/.zshrc', 'w').write(RC)
    with open(home + '/big', 'w') as f:
      for i in range(120000): f.write(f'\033[3{i % 8}m{i:>8}\033[0m src/part{i % 97}.ts: the quick brown fox jumps over \033[1mthe lazy dog\033[0m {i * 7919 % 100003}\n')
    mb = os.path.getsize(home + '/big') / 1048576; env = m.clean_env(home, name)
    if name == 'irbis-native': open(home + '/steps', 'w').write('["retina"]\n["size",1412,850]\n'); env['NOKTO_SCRIPT'] = home + '/steps'
    p = subprocess.Popen([m.exe(b)] + m.args(name, home), env=env, cwd=home, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    try: return watch(p, b, home, name, mb)
    finally: m.quit_(p)
  finally: shutil.rmtree(home, ignore_errors=True)
def watch(p, b, home, name, mb):
    t, before, during, after, c0, done = time.time(), [], [], [], None, None
    while time.time() - t < 40:
      app, _ = m.split(p.pid, b); v = m.mem(app) / 1048576; begun = os.path.exists(home + '/begin')
      if done is None and os.path.exists(home + '/end') and os.path.getsize(home + '/end'): done = time.time(); cpu = m.cpu(app)[0] - c0
      if done: after.append(v)
      elif begun: during.append(v); c0 = m.cpu(app)[0] if c0 is None else c0
      else: before.append(v)
      if done and time.time() - done > 10: break
      time.sleep(.2)
    n, secs, cols, rows = open(home + '/end').read().split(); w = m.probe('window', p.pid, 1).split()
    return dict(app=name, idle_mb=round(before[-1], 1), peak_mb=round(max(during), 1), typical_during_mb=round(statistics.median(during), 1), after_10s_mb=round(after[-1], 1), mb_per_s=round(int(n) * mb / float(secs)), app_cpu_s=round(cpu, 1), grid=f'{cols}x{rows}', window='x'.join(w[1:]))
subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True)
if __name__ == '__main__':
  for n in sys.argv[1:]: print(json.dumps(one(n)), flush=True)

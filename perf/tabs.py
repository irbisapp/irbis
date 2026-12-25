#!/usr/bin/env python3
"""Memory of the native app with 1, 4 and 8 tabs that each printed 2,000 lines, then after closing back to one."""
import json, os, shutil, subprocess, sys, tempfile, time
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import measure as m
home = os.path.realpath(tempfile.mkdtemp(prefix='nokto-tabs-')); b = m.DRIVER; subprocess.run(['swiftc', '-O', m.HERE + '/probe.swift', '-o', m.PROBE], check=True)
try:
  m.prepare(home, 'nokto-native'); one = [['until', '% ?$'], ['type', 'seq 1 2000'], ['key', 'return'], ['until', '\n2000\n'], ['wait', 150]]
  tab = [['cmd', 't']] + one; steps = [['until', '% ?$'], ['retina'], ['size', 1412, 850]] + one + [['wait', 5000], ['mark', '1_tab', 400]] + tab * 3 + [['wait', 5000], ['mark', '4_tabs', 400]] + tab * 4 + [['wait', 6000], ['mark', '8_tabs', 6000]] + [['cmd', 'w']] * 7 + [['wait', 5000], ['mark', 'back_to_1', 400], ['quit']]
  open(home + '/steps', 'w').write('\n'.join(map(json.dumps, steps))); env = {**m.clean_env(home, 'nokto-native'), 'NOKTO_SCRIPT': home + '/steps', 'NOKTO_OUT': home + '/out'}
  p = subprocess.Popen([m.exe(b)], env=env, cwd=home, stdout=subprocess.DEVNULL); seen = 0; end = time.time() + 70; res = {}
  while time.time() < end:
    for l in (open(home + '/out').read().split('\n')[:-1] if os.path.exists(home + '/out') else [])[seen:]:
      d = json.loads(l); seen += 1
      if 'mark' in d:
        app, other = m.split(p.pid, b); res[d['mark']] = round(m.mem(app) / 1048576, 1); res[d['mark'] + '_shells'] = round(m.mem(other) / 1048576, 1) if other else 0
        if d['mark'] == '8_tabs': t0 = subprocess.run(['ps', '-o', 'time=', '-p', str(p.pid)], capture_output=True, text=True).stdout; time.sleep(5); t1 = subprocess.run(['ps', '-o', 'time=', '-p', str(p.pid)], capture_output=True, text=True).stdout; f = lambda t: sum(float(x) * 60 ** i for i, x in enumerate(reversed(t.strip().split(':')))); res['8_tabs_idle_cpu_pct'] = round((f(t1) - f(t0)) / 5 * 100, 2)
      else: res.update(d)
    if p.poll() is not None: break
    time.sleep(.02)
  else: p.terminate(); res['failed'] = 'timed out'
  m.crashed(p, res)
  print(json.dumps(res))
finally: shutil.rmtree(home, ignore_errors=True)

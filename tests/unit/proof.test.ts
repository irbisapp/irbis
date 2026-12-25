import { describe, expect, test } from 'vitest'
import { judgeAfter, judgeBefore, stillThere, type RunFacts } from '../../src/shared/proof'
import { rerunRisk, retarget } from '../../src/main/rerun'
import { detectErrors } from '../../src/shared/errors'
import { tmp, write } from './repo'

const run = (exitCode: number, output = '', timedOut = false): RunFacts => ({ exitCode, output, ms: 1, timedOut })
const seen = { exitCode: 1, title: "TypeError: Cannot read properties of undefined (reading 'name')", file: 'app.js' }
const ERR = "/w/app.js:9\n  user.name\nTypeError: Cannot read properties of undefined (reading 'name')\n    at greet (/w/app.js:9:15)"
describe('verdicts', () => {
  test('before', () => {
    expect(judgeBefore(seen, run(1, ERR)).state).toBe('reproduced'); expect(judgeBefore(seen, run(0, 'ok'))).toMatchObject({ state: 'not-reproduced', note: expect.stringContaining('passed') })
    expect(judgeBefore(seen, run(1, 'Error: Cannot find module x'))).toMatchObject({ state: 'not-reproduced', note: expect.stringContaining('different way') }); expect(judgeBefore(seen, run(124, '', true)).state).toBe('not-reproduced'); expect(judgeBefore(seen, run(124, ERR, true)).state).toBe('reproduced')
  })
  test('fixed needs a pass and the error gone', () => {
    const b = run(1, ERR), after = (r: RunFacts) => judgeAfter(seen, b, r).state
    expect(after(run(0, 'ok'))).toBe('fixed'); expect(after(run(1, 'ReferenceError: y'))).toBe('partly'); expect(after(run(0, ERR))).toBe('partly'); expect(after(run(1, ERR))).toBe('broken'); expect(after(run(124, '', true))).toBe('unproven')
    expect(judgeAfter(seen, run(0, ERR), run(0, ERR)).state).toBe('broken')
  })
  test('one failing test is told apart from others, even when its message changes', () => {
    const s = { exitCode: 1, title: 'total adds: expected 5 to be 10', test: 'total adds' }
    expect(stillThere(s, '✖ total adds (2.4ms)\n  AssertionError: 6 == 10')).toBe(true); expect(stillThere(s, 'not ok 3 - total adds')).toBe(true); expect(stillThere(s, '✔ total adds (1ms)\n✖ discount works (1ms)')).toBe(false)
    expect(stillThere({ exitCode: 2, title: "TS2322: Type 'x' is not assignable", file: 'src/a.ts' }, "src/b.ts(1,1): error TS2322: Type 'x' is not assignable")).toBe(false)
    expect(stillThere({ exitCode: 2, title: "TS2322: Type 'x' is not assignable", file: 'src/a.ts' }, "src/a.ts(44,1): error TS2322: Type 'x' is not assignable")).toBe(true)
  })
  test('detected tests carry their bare name', () => expect(detectErrors(['✖ total adds (1.2ms)', '  AssertionError [ERR_ASSERTION]: 5 == 10', '      at x (/p/a.test.js:2:4)'])[0]).toMatchObject({ test: 'total adds' }))
})
describe('rerun safety', () => {
  const d = tmp(); write(d, 'package.json', JSON.stringify({ scripts: { test: 'node --test', build: 'tsc && vite build', lint: 'eslint . --fix', ship: 'npm run build && vercel', check: 'npm run lint', posttest: 'echo ok', loop: 'npm run loop' } }))
  write(d, 'app.js', "require('./src/util')\nconsole.log(1)\n"); write(d, 'src/util.js', 'exports.x = 1\n'); write(d, 'wipe.js', "require('fs').rmSync('x')\n"); write(d, 'deep.js', "import './src/db.js'\n"); write(d, 'src/db.js', "db.exec('DELETE FROM users')\n"); write(d, 'a.py', 'import helper\n'); write(d, 'helper.py', 'import requests\n'); write(d, 'b.py', 'print(1/0)\n')
  test.each(['node app.js', 'npm test', 'npm run build', 'node --test test/a.test.js', 'pytest -k total', 'python3 b.py', 'npx --no-install tsc', 'cargo test', 'go test ./...', 'cd src && ls', 'make test', 'NODE_ENV=test npm test'])('runs %s without asking', c => expect(rerunRisk(c, d, d)).toBeNull())
  test.each(['npm run ship', 'npm run lint', 'npm run check', 'npm run loop', 'npm run nope', 'node wipe.js', 'node deep.js', 'python3 a.py', 'node -e "x"', 'node missing.js', 'vercel deploy', 'terraform apply', 'rm -rf dist', './run.sh', 'make', 'make deploy', 'npx prisma migrate reset', 'curl x.com', 'git push', 'psql -c "select 1"', 'cd .. && ls', 'node app.js && ./x', 'DATABASE=prod npm test', 'python3 manage.py migrate', 'cargo run', 'jest -u', 'npm install', 'node app.js > ~/x', 'echo $(./x)', ''])('asks before %s', c => expect(rerunRisk(c, d, d)).toBeTruthy())
  test('commands that name the real folder run in the copy', () => { expect(retarget('node /Users/me/shop/app.js ~/shop/b $HOME/shop/c', '/Users/me/shop', '/w', '/Users/me')).toBe('node /w/app.js /w/b /w/c') })
})

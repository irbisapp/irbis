import { expect, test } from 'vitest'
import { detectErrors } from '../../src/shared/errors'
const one = (s: string) => detectErrors(s.split('\n'))
test('Python traceback', () => {
  const e = one(`$ python app.py\nTraceback (most recent call last):\n  File "/x/app.py", line 10, in <module>\n    main()\n  File "/x/lib.py", line 4, in main\n    return 1/0\n           ~^~\nZeroDivisionError: division by zero\n$ `)
  expect(e).toEqual([{ start: 1, end: 7, tool: 'Python', title: 'ZeroDivisionError: division by zero', file: '/x/lib.py', line: 4 }])
})
test('pytest', () => {
  const e = one(`=================================== FAILURES ===================================\n_________________________________ test_total __________________________________\n\n    def test_total():\n>       assert total([1]) == 2\nE       assert 1 == 2\n\ntests/test_cart.py:5: AssertionError\n=========================== short test summary info ============================\nFAILED tests/test_cart.py::test_total - assert 1 == 2`)
  expect(e[0]).toMatchObject({ tool: 'pytest', title: 'test_total: assert 1 == 2', file: 'tests/test_cart.py', line: 5 }); expect(e[1]).toMatchObject({ file: 'tests/test_cart.py' })
})
test('Node', () => {
  const e = one(`/x/server.js:3\n  foo.bar()\n      ^\n\nTypeError: Cannot read properties of undefined (reading 'bar')\n    at Object.<anonymous> (/x/server.js:3:7)\n    at node:internal/main/run_main_module:36:49\n\nNode.js v24.0.0`)
  expect(e).toEqual([expect.objectContaining({ start: 0, end: 6, tool: 'Node', file: '/x/server.js', line: 3 })])
})
test('node:test', () => {
  const e = one(`✔ adds (0.4ms)\n✖ applies discount (1.2ms)\nℹ tests 2\n✖ failing tests:\n\ntest at test/cart.test.js:12:1\n✖ applies discount (1.2ms)\n  AssertionError [ERR_ASSERTION]: Expected values to be strictly equal:\n  90 !== 80\n      at TestContext.<anonymous> (file:///x/test/cart.test.js:14:10)`)
  expect(e).toHaveLength(1); expect(e[0]).toMatchObject({ tool: 'Node test', file: '/x/test/cart.test.js', line: 14 })
})
test('TypeScript, both styles', () => {
  const e = one(`src/a.ts(4,2): error TS2322: Type 'string' is not assignable to type 'number'.\nsrc/b.ts:9:3 - error TS2304: Cannot find name 'x'.`)
  expect(e.map(x => [x.file, x.line])).toEqual([['src/a.ts', 4], ['src/b.ts', 9]])
})
test('ESLint', () => {
  const e = one(`\n/x/src/a.js\n  1:10  error    'x' is defined but never used  no-unused-vars\n  2:1   warning  Unexpected console  no-console\n  7:3   error    Missing semicolon  semi`)
  expect(e.map(x => [x.file, x.line, x.title])).toEqual([['/x/src/a.js', 1, "'x' is defined but never used (no-unused-vars)"], ['/x/src/a.js', 7, 'Missing semicolon (semi)']])
})
test('Vite', () => expect(one(`10:02:11 PM [vite] Internal server error: Failed to parse source\n  Plugin: vite:import-analysis\n  File: /x/src/App.jsx:12:5\n  10 | a`)[0]).toMatchObject({ tool: 'Vite', file: '/x/src/App.jsx', line: 12 }))
test('Jest and Vitest', () => {
  expect(one(`FAIL src/sum.test.js\n  ● math › adds\n\n    expect(received).toBe(expected)\n\n      at Object.<anonymous> (src/sum.test.js:5:20)\n\nTests: 1 failed`).find(x => x.tool === 'Jest')).toMatchObject({ file: 'src/sum.test.js', line: 5 })
  expect(one(` FAIL  src/cart.test.ts > cart > total\nAssertionError: expected 1 to be 2 // Object.is equality\n ❯ src/cart.test.ts:8:20\n      6|`)[0]).toMatchObject({ tool: 'Vitest', file: 'src/cart.test.ts', line: 8 })
})
test('ordinary output is not an error', () => expect(one(`$ ls\nREADME.md  src\n$ git log\nFix error handling\nAll tests passed\n200 OK in 5ms`)).toEqual([]))

test('a plain Error is found too', () => expect(detectErrors(['/p/a.js:3', "  throw new Error('boom')", '  ^', '', 'Error: boom', '    at Object.<anonymous> (/p/a.js:3:9)'])[0]).toMatchObject({ title: 'Error: boom', file: '/p/a.js', line: 3 }))

import { describe, expect, test, vi } from 'vitest'
import { agentCap, budgetFor, budgetStep, crossed, holdFor, isSimple, lighter, Loop, meter, parseLimits, STALE_AFTER } from '../../src/shared/guard'
import { trimOutput } from '../../src/shared/trim'
import { group, Notifier, type Note } from '../../src/main/notify'
import { DEFAULT_SETTINGS } from '../../src/shared/types'
import { detectErrors } from '../../src/shared/errors'

const NOW = 1_800_000_000_000, S = NOW / 1000
const info = (five: number | undefined, week?: number, extra = {}) => ({ status: 'allowed', rateLimitType: 'five_hour', unifiedWindows: { five_hour: { utilization: five, resetsAt: S + 3600, status: 'allowed' }, ...(week === undefined ? {} : { seven_day: { utilization: week, resetsAt: S + 90_000, status: 'allowed' } }) }, ...extra })
const at = (five: number, week?: number) => parseLimits(info(five, week), NOW)!
describe('meter', () => {
  test('normal, 75%, 90% and reached', () => {
    expect(meter(at(.13, .31), NOW).rows.map(r => [r.label, r.used, r.tone])).toEqual([['5h', .13, 'ok'], ['Week', .31, 'ok']])
    expect(meter(at(.75), NOW).worst?.tone).toBe('warn'); expect(meter(at(.9), NOW).worst?.tone).toBe('high'); expect(meter(at(1), NOW).worst?.tone).toBe('reached')
    expect(meter(parseLimits(info(.4, .2, { status: 'rejected' }), NOW), NOW).worst).toMatchObject({ key: 'five', tone: 'reached' })
  })
  test('missing data is never filled in', () => {
    for (const x of [undefined, null, {}, { status: 'allowed' }, { unifiedWindows: {} }, { unifiedWindows: { five_hour: { utilization: 'x' } } }, { unifiedWindows: { five_hour: { resetsAt: S } } }]) expect(parseLimits(x, NOW)).toBeNull()
    expect(meter(null, NOW)).toEqual({ rows: [], stale: false, worst: null })
    const hit = parseLimits({ status: 'rejected', rateLimitType: 'five_hour', resetsAt: S + 60 }, NOW); expect(meter(hit, NOW).rows).toMatchObject([{ key: 'five', tone: 'reached' }]); expect(meter(hit, NOW).rows[0]!.used).toBeUndefined()
  })
  test('old readings are marked, and a number is dropped once its limit has reset', () => {
    expect(meter(at(.5), NOW + STALE_AFTER - 1).stale).toBe(false); expect(meter(at(.5), NOW + STALE_AFTER + 1).stale).toBe(true)
    const m = meter(at(1, .2), NOW + 3_700_000); expect(m.rows[0]).toMatchObject({ over: true }); expect(m.rows[0]!.used).toBeUndefined(); expect(m.worst?.key).toBe('week')
  })
  test('a report with one window keeps the other', () => { expect(parseLimits(info(.5), NOW + 1, at(.4, .3))).toMatchObject({ five: { used: .5 }, week: { used: .3 } }) })
  test('each line is announced once per period', () => { expect(crossed(at(.7), at(.76))).toEqual([{ key: 'five', at: 75 }]); expect(crossed(at(.76), at(.8))).toEqual([]); expect(crossed(at(.8), at(.95))).toEqual([{ key: 'five', at: 90 }]); expect(crossed(null, at(.95))).toEqual([{ key: 'five', at: 90 }]) })
  test('near the limit one at a time, at the limit none', () => { expect(holdFor(at(.89), NOW, 3)).toBeNull(); expect(holdFor(at(.92), NOW, 0)).toBeNull(); expect(holdFor(at(.92), NOW, 1)?.why).toBe('near'); expect(holdFor(at(1), NOW, 0)?.why).toBe('reached'); expect(holdFor(at(1), NOW + 3_700_000, 0)).toBeNull(); expect(holdFor(null, NOW, 5)).toBeNull() })
})
test('budgets, saver limits and lighter models', () => {
  expect([799, 800, 1000].map(n => budgetStep(n, 1000))).toEqual(['ok', 'near', 'over']); expect(budgetStep(9e9, 0)).toBe('ok'); expect(budgetFor(1000, true)).toBe(400); expect(agentCap(4, true)).toBe(2); expect(agentCap(1, true)).toBe(1)
  const m = (name: string, maker = 'claude') => ({ key: name, id: name, name, maker, adapter: 'claude', billing: 'unknown' }) as any, all = [m('Claude Opus 5.6'), m('GPT mini', 'openai'), m('Claude Haiku 5.5')]
  expect(lighter(all, all[0])?.name).toBe('Claude Haiku 5.5'); expect(lighter([all[0]], all[0])).toBeUndefined(); expect(isSimple('Explain this', 'explain')).toBe(true); expect(isSimple('Fix a typo', 'fix')).toBe(true); expect(isSimple('Fix the login race', 'fix')).toBe(false)
})
test('an agent going in circles is caught, normal retries are not', () => {
  const run = (key: string, failed: boolean) => ({ kind: 'command' as const, key, label: key, failed }), l = new Loop()
  expect([run('a', true), run('a', true), run('b', true), run('a', false), run('a', true), run('a', true)].map(s => l.see(s))).toEqual(Array(6).fill(null)); expect(l.see(run('a', true))).toMatch('3 times')
  const e = new Loop(), ed = (key: string) => ({ kind: 'edit' as const, key, label: 'x.js', failed: false }); expect([ed('1'), ed('2'), ed('1')].map(s => e.see(s))).toEqual([null, null, null]); expect(e.see(ed('1'))).toMatch('same edit')
})
describe('trimmed output', () => {
  const noise = (n: number, w: string) => Array.from({ length: n }, (_, i) => `${w} step ${i}`)
  test('keeps the first error with its file and line, and the last lines', () => {
    for (const err of ["src/cart.ts(12,5): error TS2322: Type 'x' is not assignable", 'TypeError: Cannot read properties of undefined\n    at total (/p/src/cart.js:4:15)', 'Traceback (most recent call last):\n  File "app/cart.py", line 9, in total\nValueError: bad', ' FAIL  src/cart.test.ts > adds\nAssertionError: expected 1\n ❯ src/cart.test.ts:7:3', '✖ total counts\n  AssertionError [ERR_ASSERTION]: 5 == 10\n      at TestContext.<anonymous> (/p/test/cart.test.js:2:44)']) {
      const out = trimOutput([...noise(3000, 'compiling'), err, ...noise(3000, 'later'), 'LAST LINE'].join('\n')); for (const l of err.split('\n')) expect(out).toContain(l); expect(out).toContain('LAST LINE'); expect(out.split('\n').length).toBeLessThan(260)
    }
  })
  test('removes colors, progress bars and repeats, and leaves short output alone', () => {
    expect(trimOutput('\x1b[31mred\x1b[0m\n10% [====>      ]\n⠋ loading\ndownloading 1%\rdownloading 100%\nsame\nsame\nsame\nend')).toBe('red\ndownloading 100%\nsame\n[the line above repeated 2 more times]\nend')
    const s = '  indented\n\n- a list\n| a | b |\nfoo.js:3 bad'; expect(trimOutput(s)).toBe(s.trim())
  })
})
test('notifications group, and only show in the background for the types left on', async () => {
  vi.useFakeTimers(); const shown: any[] = []; let focused = false; const s = { ...DEFAULT_SETTINGS, notify: { ...DEFAULT_SETTINGS.notify, failed: false } }
  const n = new Notifier({ settings: () => s, focused: () => focused, show: g => shown.push(g) }), note = (type: Note['type'], cardId = type): Note => ({ type, title: type, body: 'b', cardId })
  n.add(note('done')); n.add(note('failed')); n.add(note('stuck')); vi.advanceTimersByTime(1300); expect(shown).toHaveLength(1); expect(shown[0]).toMatchObject({ title: '2 updates from Cue', cardId: 'stuck' })
  n.add(note('done')); vi.advanceTimersByTime(1300); expect(shown[1].title).toBe('done'); focused = true; n.add(note('done')); vi.advanceTimersByTime(1300); expect(shown).toHaveLength(2); vi.useRealTimers(); expect(group([note('reset')]).title).toBe('reset')
})
test('bullets in a shell greeting are not errors', () => { expect(detectErrors(['  ● ● ● ● ● ●', '', '● nginx is running', '  since Monday', ''])).toEqual([]); expect(detectErrors(['  ● cart › adds', '', '    expect(received).toBe(expected)', '      at Object.<anonymous> (src/cart.test.js:4:9)'])).toHaveLength(1) })

import { execFileSync } from 'node:child_process'
import { expect, test } from 'vitest'
import { killOwner, Tracked } from '../../src/main/proc'
const wait = (ms: number) => new Promise(r => setTimeout(r, ms)), count = (n: string) => execFileSync('/bin/ps', ['-axo', 'command=']).toString().split('\n').filter(l => l.trim() === `sleep ${n}`).length
const start = (owner: string, sh: string) => new Tracked(process.execPath, ['-e', `require('child_process').spawn('/bin/sh',['-c',${JSON.stringify(sh)}],{detached:true,stdio:'ignore'}).unref();setTimeout(()=>{},60000)`], { env: process.env, stdio: 'ignore' }, owner)

test('cleaning up one run never touches the next run of the same card', async () => {
  const a = start('card1', 'trap "" TERM; sleep 98711; sleep 98711'); await wait(400); expect(count('98711')).toBe(1)
  const stopping = a.stop(), b = start('card1', 'sleep 98712') // starts while the old one still resists
  await stopping; await wait(300)
  expect(count('98711')).toBe(0); expect(b.exited).toBe(false); expect(count('98712')).toBe(1); await b.stop(); expect(count('98712')).toBe(0)
})
test('ending a card by owner covers every run, and only that card', async () => {
  const a = start('card2', 'sleep 98713'), b = start('card22', 'sleep 98714'); await wait(400); await killOwner('card2'); expect(count('98713')).toBe(0); expect(count('98714')).toBe(1); await a.stop(); await b.stop(); expect(count('98714')).toBe(0)
})
test('a process that keeps starting others leaves none behind', async () => {
  for (let i = 0; i < 4; i++) {
    const a = new Tracked(process.execPath, ['-e', `setInterval(()=>require('child_process').spawn('/bin/sleep',['98715'],{detached:true,stdio:'ignore'}).unref(),15)`], { env: process.env, stdio: 'ignore' }, `card3${i}`); await wait(350)
    await (i % 2 ? a.stop() : killOwner(`card3${i}`)); await wait(100); const left = execFileSync('/bin/ps', ['-axo', 'pid=,command=']).toString().split('\n').filter(l => /^\s*\d+ \/bin\/sleep 98715$/.test(l)); left.forEach(l => process.kill(parseInt(l, 10))); expect(left).toEqual([])
  }
})

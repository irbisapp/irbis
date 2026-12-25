import fs from 'node:fs'
import path from 'node:path'
import { describe, expect, test } from 'vitest'
import { addWorktree, applyPatch, capture, dropRefs, keep, removeWorktree, snapshot, undoKeep } from '../../src/main/git/worktrees'
import { gitInfo } from '../../src/main/git/git'
import { files, fingerprint, g, repo, tmp, write } from './repo'

const start = async (root: string, id = 'x1') => {
  const home = tmp('cue-home-'), wt = path.join(home, id)
  const snap = await snapshot(root, id); await addWorktree(root, wt, snap.base)
  return { home, wt, ...snap, id, finish: async () => { const c = await capture(root, wt, id, snap.base); return { ...c, patch: await applyPatch(root, snap.base, c.result) } } }
}

describe('git safety', () => {
  test('1. starting an agent leaves branch, index, stash and files exactly as they were', async () => {
    const r = repo(); write(r, 'a.txt', 'stashed\n'); g(r, 'stash')
    write(r, 'a.txt', 'staged\n'); g(r, 'add', 'a.txt'); write(r, 'a.txt', 'staged then edited\n'); write(r, 'new.txt', 'untracked')
    const before = fingerprint(r)
    await start(r)
    expect(fingerprint(r)).toEqual(before)
  })

  test('2. the agent sees uncommitted and untracked files, but not secrets or ignored files', async () => {
    const r = repo({ 'a.txt': 'a\n', '.gitignore': 'ignored.txt\n', '.env.local': 'TRACKED=secret\n', 'gone.txt': 'x' })
    write(r, 'a.txt', 'edited\n'); write(r, 'src/new file ü.ts', 'new'); write(r, '.env', 'KEY=1'); write(r, 'certs/server.pem', 'k'); write(r, 'config/credentials.json', '{}')
    write(r, '.env.example', 'KEY='); write(r, 'ignored.txt', 'i'); write(r, 'node_modules/x/i.js', '1'); fs.rmSync(path.join(r, 'gone.txt'))
    const a = await start(r)
    expect(Object.keys(files(a.wt)).filter(f => !f.endsWith('/')).sort()).toEqual(['.env.example', '.gitignore', 'a.txt', 'src/new file ü.ts'])
    expect(fs.readFileSync(path.join(a.wt, 'a.txt'), 'utf8')).toBe('edited\n')
    expect(a.leftOut.map(l => l.path).sort()).toEqual(['.env', '.env.local', 'certs/server.pem', 'config/credentials.json'])
    expect((await a.finish()).files).toEqual([])
  })

  test('3. Keep works for new, edited, deleted, renamed and binary files, without staging', async () => {
    const bin = Buffer.from([0, 1, 2, 255, 0, 9])
    const r = repo({ 'edit.txt': 'one\ntwo\n', 'del.txt': 'bye\n', 'old.txt': 'rename me\nplease\nok\n', 'pic.bin': bin, 'run.sh': '#!/bin/sh\n' })
    write(r, 'mine.txt', 'my own work\n'); const index = fingerprint(r).index, head = g(r, 'rev-parse', 'HEAD')
    const a = await start(r)
    write(a.wt, 'edit.txt', 'one\nTWO\n'); write(a.wt, 'deep/dir/né w.txt', 'hi'); fs.rmSync(path.join(a.wt, 'del.txt')); fs.renameSync(path.join(a.wt, 'old.txt'), path.join(a.wt, 'renamed.txt'))
    const bin2 = Buffer.from([9, 0, 0, 200, 1]); write(a.wt, 'pic.bin', bin2); write(a.wt, 'new.bin', bin); fs.chmodSync(path.join(a.wt, 'run.sh'), 0o755); fs.symlinkSync('edit.txt', path.join(a.wt, 'link'))
    const f = await a.finish()
    expect(f.files.find(x => x.path === 'renamed.txt')).toMatchObject({ status: 'renamed', oldPath: 'old.txt' })
    expect((await keep(r, f.patch, tmp())).ok).toBe(true)
    expect(files(r)).toEqual({ ...files(a.wt) })
    expect(fingerprint(r).index).toBe(index); expect(g(r, 'rev-parse', 'HEAD')).toBe(head)
  })

  test('3b. Keep merges with my edits elsewhere in the same file', async () => {
    const r = repo({ 'a.txt': Array.from({ length: 30 }, (_, i) => `line ${i}`).join('\n') + '\n' })
    const a = await start(r); const p = path.join(a.wt, 'a.txt'); fs.writeFileSync(p, fs.readFileSync(p, 'utf8').replace('line 25', 'agent'))
    write(r, 'a.txt', fs.readFileSync(path.join(r, 'a.txt'), 'utf8').replace('line 2\n', 'me\n'))
    expect((await keep(r, (await a.finish()).patch, tmp())).ok).toBe(true)
    const t = fs.readFileSync(path.join(r, 'a.txt'), 'utf8'); expect(t).toContain('agent'); expect(t).toContain('me\n')
  })

  test('4. a conflicting Keep changes nothing and names the files', async () => {
    const r = repo(); const a = await start(r)
    write(a.wt, 'a.txt', 'one\nAGENT\nthree\n'); write(a.wt, 'fresh.txt', 'agent'); write(a.wt, 'b.txt', 'fits\n')
    write(r, 'a.txt', 'one\nME\nthree\n'); write(r, 'fresh.txt', 'mine')
    const before = fingerprint(r), res = await keep(r, (await a.finish()).patch, tmp())
    expect(res.ok).toBe(false); if (!res.ok) expect(res.conflicts.sort()).toEqual(['a.txt', 'fresh.txt'])
    expect(fingerprint(r)).toEqual(before)
  })

  test('5. Undo Keep restores the earlier files exactly, and refuses after later edits', async () => {
    const r = repo({ 'a.txt': 'one\n', 'del.txt': 'x', 'b.bin': Buffer.from([0, 1]), 'thing': 'a file' }); write(r, 'a.txt', 'one\nmy edit\n')
    const a = await start(r)
    write(a.wt, 'a.txt', 'zero\none\nmy edit\n'); fs.rmSync(path.join(a.wt, 'del.txt')); write(a.wt, 'n/e/w.txt', 'n'); write(a.wt, 'b.bin', Buffer.from([0, 2])); fs.rmSync(path.join(a.wt, 'thing')); write(a.wt, 'thing/inside.txt', 'folder now')
    const { patch } = await a.finish(), before = fingerprint(r), d1 = tmp()
    expect((await keep(r, patch, d1)).ok).toBe(true); expect(fingerprint(r)).not.toEqual(before)
    expect((await undoKeep(d1)).ok).toBe(true); expect(fingerprint(r)).toEqual(before)
    const d2 = tmp(); await keep(r, patch, d2); write(r, 'a.txt', 'later\n'); const now = fingerprint(r)
    const u = await undoKeep(d2); expect(u).toMatchObject({ ok: false, changed: ['a.txt'] }); expect(fingerprint(r)).toEqual(now)
  })

  test('6. Toss removes only its own worktree and refs', async () => {
    const r = repo(), a = await start(r, 'one'), b = await start(r, 'two'), before = fingerprint(r)
    await a.finish(); await b.finish()
    await removeWorktree(r, a.wt, a.home); await dropRefs(r, 'one')
    expect(fs.existsSync(a.wt)).toBe(false); expect(fs.existsSync(path.join(b.wt, 'a.txt'))).toBe(true)
    expect(g(r, 'for-each-ref', 'refs/cue').match(/refs\/cue\/\S+/g)).toEqual(['refs/cue/two/base', 'refs/cue/two/result'])
    expect(fingerprint(r)).toEqual(before)
    await expect(removeWorktree(r, r, a.home)).rejects.toThrow(/Refusing/); expect(fs.existsSync(path.join(r, 'a.txt'))).toBe(true)
  })
})

describe('unusual repositories', () => {
  test('not a repo, and a repo with no commits', async () => {
    expect((await gitInfo(tmp())).isRepo).toBe(false)
    const r = repo({ 'a.txt': 'hi\n' }, false), i = await gitInfo(r); expect(i).toMatchObject({ isRepo: true, hasCommits: false, branch: 'main' })
    const a = await start(r); write(a.wt, 'a.txt', 'changed\n'); expect((await keep(r, (await a.finish()).patch, tmp())).ok).toBe(true)
    expect(fs.readFileSync(path.join(r, 'a.txt'), 'utf8')).toBe('changed\n'); expect((await gitInfo(r)).hasCommits).toBe(false)
  })
  test('detached HEAD, merge in progress, large files, submodules, nested repos', async () => {
    const r = repo(); g(r, 'checkout', '-q', '-b', 'other'); write(r, 'a.txt', 'other\n'); g(r, 'commit', '-qam', 'o'); g(r, 'checkout', '-q', 'main'); write(r, 'a.txt', 'main\n'); g(r, 'commit', '-qam', 'm')
    try { g(r, 'merge', 'other') } catch { /* conflict wanted */ }
    expect((await gitInfo(r)).operation).toBe('merge'); const before = fingerprint(r), m = await start(r, 'm')
    expect(fs.readFileSync(path.join(m.wt, 'a.txt'), 'utf8')).toContain('<<<<<<<'); expect(fingerprint(r)).toEqual(before)
    const d = repo(); g(d, 'checkout', '-q', '--detach'); expect((await gitInfo(d)).detached).toBe(true); await start(d)
    write(d, 'big.dat', Buffer.alloc(2000)); const inner = repo(); fs.cpSync(inner, path.join(d, 'inner'), { recursive: true })
    expect((await snapshot(d, 'big', 1000)).leftOut).toEqual(expect.arrayContaining([{ path: 'big.dat', why: 'large' }, { path: 'inner/', why: 'nested repo' }]))
    const s = repo(); g(s, '-c', 'protocol.file.allow=always', 'submodule', 'add', '-q', inner, 'sub'); g(s, 'commit', '-qm', 'sub')
    const a = await start(s); expect((await gitInfo(s)).submodules).toBe(true); expect((await a.finish()).files).toEqual([])
  })
})

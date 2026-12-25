import { build } from 'esbuild'
import { build as vite } from 'vite'
import react from '@vitejs/plugin-react'
import fs from 'node:fs'
fs.rmSync('dist', { recursive: true, force: true })
const node = { bundle: true, platform: 'node', format: 'cjs', target: 'node24', external: ['electron', 'node-pty'], logLevel: 'warning', sourcemap: 'linked' }
// xterm's GPU renderer paints underlined cells solid black, even on a see-through terminal. This fails loudly if an update moves the code.
const glass = { name: 'glass-terminal', enforce: 'pre', transform(code, id) {
  if (!id.includes('addon-webgl')) return
  const at = code.search(/_updateRectangle\(\w+,\w+,\w+,\w+,\w+,\w+,\w+\)\{/), args = code.slice(at).match(/\((\w+),(\w+),(\w+),(\w+)/), rest = code.slice(at)
  const fixed = rest.replace(/=1,this\._addRectangle\(/, `=(${args?.[4]}&50331648||${args?.[3]}&67108864)?1:0,this._addRectangle(`)
  if (at < 0 || fixed === rest) throw new Error('The see-through terminal patch no longer fits @xterm/addon-webgl.')
  return { code: code.slice(0, at) + fixed, map: null }
} }
await Promise.all([
  build({ ...node, entryPoints: ['src/main/index.ts'], outfile: 'dist/main/index.js' }),
  build({ ...node, entryPoints: ['src/preload/index.ts'], outfile: 'dist/preload/index.js' }),
  vite({ configFile: false, root: 'src/renderer', base: './', plugins: [glass, react()], logLevel: 'warn', build: { outDir: '../../dist/renderer', emptyOutDir: true, assetsInlineLimit: 0, chunkSizeWarningLimit: 3000 } })
])
// npm drops the executable bit from node-pty's prebuilt helper.
fs.chmodSync('node_modules/node-pty/prebuilds/darwin-arm64/spawn-helper', 0o755)

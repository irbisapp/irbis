import { build } from 'esbuild'
import { build as vite } from 'vite'
import react from '@vitejs/plugin-react'
import fs from 'node:fs'
fs.rmSync('dist', { recursive: true, force: true })
const node = { bundle: true, platform: 'node', format: 'cjs', target: 'node24', external: ['electron', 'node-pty'], logLevel: 'warning', sourcemap: 'linked' }
await Promise.all([
  build({ ...node, entryPoints: ['src/main/index.ts'], outfile: 'dist/main/index.js' }),
  build({ ...node, entryPoints: ['src/preload/index.ts'], outfile: 'dist/preload/index.js' }),
  vite({ configFile: false, root: 'src/renderer', base: './', plugins: [react()], logLevel: 'warn', build: { outDir: '../../dist/renderer', emptyOutDir: true, assetsInlineLimit: 0, chunkSizeWarningLimit: 3000 } })
])
// npm drops the executable bit from node-pty's prebuilt helper.
fs.chmodSync('node_modules/node-pty/prebuilds/darwin-arm64/spawn-helper', 0o755)

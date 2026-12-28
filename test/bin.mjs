import { existsSync, statSync } from 'node:fs'
import { fileURLToPath } from 'node:url'

const built = ['native/.build/release/headroom', 'native/.build/debug/headroom', 'native/build/headroom', 'bin/headroom']
  .map(f => fileURLToPath(new URL(`../${f}`, import.meta.url))).filter(existsSync).sort((a, b) => statSync(b).mtimeMs - statSync(a).mtimeMs)

export const BIN = process.env.HEADROOM_BIN || built[0]
if (!BIN) throw new Error('no headroom binary: run "swift build" in native first')

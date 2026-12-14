import { existsSync } from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { fileURLToPath } from 'node:url'

export const ROOT = fileURLToPath(new URL('..', import.meta.url)).replace(/\/$/, '')
export const stateDir = () => process.env.HEADROOM_STATE || path.join(os.homedir(), 'Library', 'Application Support', 'Headroom')
export const configFiles = () => [path.join(stateDir(), 'headroom.config.json'), path.join(ROOT, 'headroom.config.json')]
export const configFile = () => process.env.HEADROOM_CONFIG || configFiles().find(f => existsSync(f)) || configFiles()[0]

import { copyFileSync, existsSync } from 'node:fs'
import { resolve } from 'node:path'

const source = resolve(process.cwd(), '..', 'install.sh')
const target = resolve(process.cwd(), 'public', 'install')

if (existsSync(source)) {
  copyFileSync(source, target)
}

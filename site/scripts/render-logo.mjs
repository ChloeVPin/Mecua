import { spawnSync } from 'node:child_process'
import { mkdirSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import sharp from 'sharp'

const source = fileURLToPath(new URL('../assets/logo-source.png', import.meta.url))
const iconDir = fileURLToPath(new URL('../public/icons', import.meta.url))
const publicDir = fileURLToPath(new URL('../public/', import.meta.url))

mkdirSync(iconDir, { recursive: true })

for (const size of [1024, 512, 256, 192, 128, 64, 48, 32, 16]) {
  await sharp(source)
    .resize(size, size, { fit: 'contain' })
    .png()
    .toFile(`${iconDir}/logo-${size}.png`)
  console.log(`logo-${size}.png`)
}

await sharp(source)
  .resize(180, 180, { fit: 'contain' })
  .png()
  .toFile(`${publicDir}apple-touch-icon.png`)
console.log('apple-touch-icon.png')

const ico = spawnSync(
  'sips',
  [
    '-s',
    'format',
    'ico',
    `${iconDir}/logo-256.png`,
    '--out',
    `${publicDir}favicon.ico`,
  ],
  { stdio: 'ignore' },
)
console.log(ico.status === 0 ? 'favicon.ico' : 'favicon.ico skipped')
// site.webmanifest is maintained by hand in public/.

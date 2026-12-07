import { spawnSync } from 'node:child_process'
import { mkdirSync, writeFileSync } from 'node:fs'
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

writeFileSync(
  `${publicDir}site.webmanifest`,
  JSON.stringify(
    {
      name: 'MECUA',
      short_name: 'MECUA',
      description:
        'My Everyday Computer Use Agent. Codex Computer Use for any MCP-capable coding agent.',
      start_url: '/',
      display: 'standalone',
      background_color: '#f8f6f6',
      theme_color: '#f8f6f6',
      icons: [
        { src: '/icons/logo-192.png', sizes: '192x192', type: 'image/png' },
        { src: '/icons/logo-512.png', sizes: '512x512', type: 'image/png' },
      ],
    },
    null,
    2,
  ) + '\n',
)
console.log('site.webmanifest')

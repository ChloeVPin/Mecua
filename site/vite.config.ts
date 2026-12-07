import { existsSync, readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

const versionFile = fileURLToPath(new URL('../server/VERSION', import.meta.url))
const VERSION = existsSync(versionFile)
  ? readFileSync(versionFile, 'utf8').trim()
  : '0.1.1'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react(), tailwindcss()],
  define: { __MECUA_VERSION__: JSON.stringify(VERSION) },
})

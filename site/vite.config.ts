import tailwindcss from '@tailwindcss/vite'
import react from '@vitejs/plugin-react'
import { readFileSync } from 'node:fs'
import { fileURLToPath } from 'node:url'
import { defineConfig, type Plugin } from 'vite'

const repo = (path: string) => fileURLToPath(new URL(`../${path}`, import.meta.url))
const VERSION = readFileSync(repo('server/VERSION'), 'utf8').trim()

/** Absolute origin for canonical, Open Graph and sitemap URLs. */
function siteUrl() {
  const explicit = process.env.SITE_URL
  if (explicit) return explicit.replace(/\/+$/, '')
  const vercel =
    process.env.VERCEL_PROJECT_PRODUCTION_URL ?? process.env.VERCEL_URL
  if (vercel) return `https://${vercel}`
  return 'http://localhost:4173'
}

function seo(): Plugin {
  const url = siteUrl()
  return {
    name: 'mecua-seo',
    transformIndexHtml: (html) => html.replaceAll('%SITE_URL%', url),
    generateBundle(_, bundle) {
      if (this.environment?.config.build.ssr) return
      void bundle
      this.emitFile({
        type: 'asset',
        fileName: 'robots.txt',
        source: `User-agent: *\nAllow: /\n\nSitemap: ${url}/sitemap.xml\n`,
      })
      this.emitFile({
        type: 'asset',
        fileName: 'sitemap.xml',
        source: `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n  <url><loc>${url}/</loc><changefreq>monthly</changefreq><priority>1.0</priority></url>\n</urlset>\n`,
      })
      // The one-line installer, served from the repo's install.sh.
      this.emitFile({ type: 'asset', fileName: 'install', source: readFileSync(repo('install.sh'), 'utf8') })
    },
  }
}

// https://vite.dev/config/
export default defineConfig({
  plugins: [react(), tailwindcss(), seo()],
  define: { __MECUA_VERSION__: JSON.stringify(VERSION) },
})

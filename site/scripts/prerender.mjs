// Writes the rendered page into dist/index.html so crawlers and link previews
// see real content without running JavaScript.
import { readFileSync, rmSync, writeFileSync } from 'node:fs'
import { fileURLToPath, pathToFileURL } from 'node:url'

const root = fileURLToPath(new URL('..', import.meta.url))
const ssr = `${root}.ssr/entry-server.js`
const page = `${root}dist/index.html`

const { render } = await import(pathToFileURL(ssr).href)
const html = render()
const template = readFileSync(page, 'utf8')

if (!template.includes('<!--app-->')) {
  throw new Error('prerender: <!--app--> marker missing from dist/index.html')
}

writeFileSync(page, template.replace('<!--app-->', html))
rmSync(`${root}.ssr`, { recursive: true, force: true })
console.log(`prerender: ${html.length} characters written to dist/index.html`)

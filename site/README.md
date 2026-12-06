# Mecua site

The landing page. React 19, Vite 8, TypeScript, Bun.

```bash
bun install
bun run dev      # http://localhost:5173
bun run build    # dist/, prerendered
bun run icons    # regenerate icons from assets/logo-source.png
bun run og       # regenerate public/og.png (needs Google Chrome)
```

## Pieces

| | |
| --- | --- |
| `PrismEdge` | WebGL2 glass rim at the viewport edges, refracting the live page and video behind it |
| `CommandPill` | Liquid-glass copy pill; the copy icon morphs into a check |
| `LiveLogo` | Spring-driven tilt that follows the pointer |
| `HeroVideo` | AV1 WebM with H.264 fallback, plays only on screen |

Motion respects `prefers-reduced-motion`.

## Build

`bun run build` renders the page to static HTML, so search engines and link
previews see the full content without JavaScript; the app then hydrates.

Canonical, Open Graph and sitemap URLs use, in order: `SITE_URL`, then Vercel's
production domain, then `http://localhost:4173`. Set `SITE_URL` when you add a
custom domain. The build also writes `robots.txt` and `sitemap.xml`.

## Deploy

On Vercel, set the project root to `site`. `vercel.json` handles the rest:
install and build commands, long-lived caching for hashed assets, security
headers with a strict Content Security Policy, and the branded `404.html`.

## Credits

- [Allo](https://allo.joshpuckett.me) by Josh Puckett — SIL OFL 1.1, `public/fonts/OFL.txt`
- [JetBrains Mono](https://www.jetbrains.com/lp/mono/) — SIL OFL 1.1, via `@fontsource/jetbrains-mono`
- [Liquid Glass](https://github.com/bilalgursen/liquid-glass) by Bilal Gürşen — MIT, `src/components/liquid-glass/LICENSE`

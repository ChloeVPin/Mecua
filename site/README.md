# Mecua site

The landing page. React 19, Vite 8, TypeScript, Bun.

```bash
bun install
bun run dev      # http://localhost:5173
bun run build    # dist/
bun run icons    # regenerate icons from assets/logo-source.png
```

## Pieces

| | |
| --- | --- |
| `PrismEdge` | WebGL2 glass rim at the viewport edges, refracting the live page and video behind it |
| `CommandPill` | Liquid-glass copy pill; the copy icon morphs into a check |
| `LiveLogo` | Spring-driven tilt that follows the pointer |
| `HeroVideo` | AV1 WebM with H.264 fallback, plays only on screen |

Motion respects `prefers-reduced-motion`.

## Deploy

Static output in `dist/`. On Vercel: framework **Vite**, root `site`, build
`bun run build`, output `dist`.

## Credits

- [Allo](https://allo.joshpuckett.me) by Josh Puckett — SIL OFL 1.1, `public/fonts/OFL.txt`
- [Liquid Glass](https://github.com/bilalgursen/liquid-glass) by Bilal Gürşen — MIT, `src/components/liquid-glass/LICENSE`

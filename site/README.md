# MECUA site

MECUA: **My Everyday Computer Use Agent**. Direction **A** from Juice, ported into React + Vite. MECUA wraps Codex Computer Use and exposes it to any MCP-capable coding agent.

## Stack

- React 19 + TypeScript
- Vite 8
- Allo by Josh Puckett (variable, self-hosted) + JetBrains Mono
- Bun

## Run

```bash
bun install
bun run dev      # http://localhost:5173
bun run build    # dist/
bun run preview
```

## Hero video

Drop your recording in `public/`; see [VIDEO.md](./VIDEO.md). The stage is a
frameless 16:9 black panel; until the file exists the poster shows.

## Corrections from the Juice draft

- "local socket" → **stdio** (the real transport).
- Invented model name `GPT-5.6-Sol` → **Codex**.
- Removed the fake player bar (play pill, `0:15 / 0:15`, LIVE, speaker) and the
  unrelated generated photo; the stage now holds the real video.
- "No background recording" → **Captures on demand**, matching how screenshots
  are requested.
- Footer's dead Changelog/GitHub/Docs links → in-page **Setup / How it works /
  Safety**.
- Copy buttons show the short command but copy the full verified install
  command (`--transport stdio --scope user`, absolute `$HOME` path).
- Top-left brand glyph → the new app icon.
- Favicon, Apple touch icon, PWA icons, and `site.webmanifest` all generated
  from the same source.

## Logo

Source: `assets/logo-source.png` (1024×1024). Run `bun run icons` to regenerate
`public/favicon.ico`, the 16–1024 px PNGs in `public/icons/`,
`public/apple-touch-icon.png`, and `public/site.webmanifest`.

## Design

- Juice direction A: warm paper `#f8f6f6`, near-black ink, oversized Inter
  headline, 1236 px media stage, one Codex thread artifact, safety rows.
- Motion is the original Juice script ported to React: hero entrance (40 px
  rise, tracking settle), feature-icon stroke draw, one-shot scroll reveals,
  copy feedback. Reduced motion disables all of it.

## Deploy

Static `dist/`. On Vercel: framework **Vite**, build `bun run build`, output
`dist`.

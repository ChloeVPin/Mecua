# Changelog

## 0.1.1

Everything is about getting from zero to working with as little as possible.

- **One-line install:** `curl -fsSL https://mecua.vercel.app/install | sh`. Installs
  to `~/.mecua`, puts `mecua` on your PATH, registers MECUA with Claude Code and
  opencode, installs the skill, and opens the permission panes. Running it again
  updates in place.
- **Finds Codex on its own.** No more `CUA_HOME`: the launcher looks in
  `~/.codex/computer-use` and inside the Codex app.
- **The Codex CLI is optional.** Without it, MECUA uses the runtime's built-in
  no-sandbox mode instead of refusing to start.
- **New `mecua` command:** `doctor`, `update`, `register`, `permissions`,
  `uninstall`, `version`.
- **MECUA Kit:** MECUA's own layer, loaded into the runtime after Codex's. The
  foundation for shipping MECUA improvements without touching Codex.
- **Version check:** `mecua doctor` warns when the Codex runtime is newer than the
  versions MECUA has been verified with.
- The skill is now named `mecua`, and the site shows the version and links here.

## 0.1.0

First release: the MECUA MCP server for the installed Codex Computer Use runtime,
its skill and smoke test, and the site at mecua.vercel.app.

# Changelog

## 0.1.2

Fixes from a black-box test on a Mac with only the runtime (no Codex app or plugin).

- **Computer use works without the Codex plugin.** MECUA now starts the runtime's
  `cua` API itself when the plugin cache is absent. Before, the server started but
  `cua` was undefined and every action failed.
- **`mecua doctor` names what's missing.** It now checks the server, the `cua` API,
  the tool descriptions and the Kit separately, instead of calling everything
  "Server didn't start".
- **Honest smoke test.** Missing tool descriptions are a warning, not a failure with
  an empty message; real failures always say why.
- **Settings reach every client.** `mecua register` saves `CUA_HOME`,
  `SKY_CUA_SERVICE_PATH` and friends to `~/.config/mecua/env`, so opencode and other
  clients get them too. Stale saved paths are ignored, never fatal.
- **Latest release without the GitHub API.** The installer follows the release
  page redirect, so API rate limits can't block an install.
- **Clients found in headless shells.** `mecua` also looks in `~/.local/bin`,
  `~/.opencode/bin` and Homebrew paths, not only `PATH`.
- `mecua uninstall` removes the saved settings too.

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

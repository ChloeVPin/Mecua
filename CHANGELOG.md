# Changelog

## 0.1.2

- **The site source moved to a private repository.** The public repo now carries
  only the MCP server, installer, skill and docs.
- **User-facing names are capitalized.** `mecua version` and `mecua doctor` print
  `Mecua`, `Kit` and `Codex runtime`; command names stay lowercase.
- **Installer stays at `/install`.** The site serves the canonical installer and
  syncs it at build time.
- **Public git history cleaned.** The site source is no longer present in any
  public commit.

## 0.1.1

First release: one line from nothing to an agent driving your Mac.

**Install**
- **One-line install:** `curl -fsSL https://mecua.vercel.app/install | sh`. Installs
  to `~/.mecua`, puts `mecua` on your PATH, registers with Claude Code and opencode,
  installs the skill, and opens the permission panes. Re-running updates in place.
- **Finds Codex on its own.** No `CUA_HOME` needed: `~/.codex/computer-use`, inside
  the Codex app, or an older kit install.
- **The Codex CLI is optional.** Without it, MECUA uses the runtime's built-in
  no-sandbox mode instead of refusing to start.
- **New `mecua` command:** `doctor`, `update`, `register`, `permissions`,
  `uninstall`, `version`. Clients are found even in headless shells.
- **Version check:** doctor warns when the Codex runtime is newer than what MECUA has
  been verified with.

**MECUA Kit**
- **MECUA Kit**, MECUA's own layer loaded into the runtime after Codex's. It only
  adds, never patches, and never skips an approval.
- **Computer use works without the Codex plugin.** MECUA starts the runtime's `cua`
  API itself when the plugin cache is absent.

**Diagnostics and clients**
- **`mecua doctor` names what's missing** — server, `cua` API, tool descriptions and
  Kit are checked separately.
- **Honest smoke test.** Missing descriptions are a warning; real failures say why.
  It also reads 391 from the runtime's diff-shaped accessibility output, not only
  from a `Value:` line.
- **Settings reach every client.** `mecua register` saves paths to
  `~/.config/mecua/env`; stale saved paths are ignored, never fatal.
- **Latest release without the GitHub API**, via the release page redirect.
- `mecua uninstall` removes the launcher, skill, registrations and saved settings.

## 0.1.0

First release: the MECUA MCP server for the installed Codex Computer Use runtime,
its skill and smoke test, and the site at mecua.vercel.app.

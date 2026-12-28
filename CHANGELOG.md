# Changelog

## 0.2.0

- **Spaces.** `mecua space` gives an agent its own display, so it can use apps while
  you keep your screen, pointer and keyboard. A live preview floats on your screen:
  drag it anywhere, tuck it into a side, hide it from the menu bar, or step in and
  use the agent's screen yourself. `mecua space ask` shows you a message there and
  waits until you are done.
- **Several at once.** Up to six spaces, each labelled with its agent and task. Their
  previews stack: scroll to flip through, fan them out, drag one off on its own, or
  line them all up from the menu bar. Agents can work in them at the same moment.
- **Your links don't vanish.** Open a link or file while an agent has that app in its
  space, and the preview comes out to show you where it went.
- **One approval per app.** Outside the Codex app, every single action asked for
  permission again. Now a yes counts for that app until you quit or restart your
  agent, and the prompt says so.
- **A new skill.** It walks through a job from choosing where to work to cleaning up,
  and keeps the details in `references/`, which `mecua register` installs with it.

## 0.1.3

- **Agent guidance is Mecua's own.** The `js` tool description and server
  instructions now come from `lib/agent-guidance.json` instead of the Codex app's
  plugin text: no @-mentions, browser activities or marker tokens, plus a plain
  request to say intent in chat and in `title`. `MECUA_TOOL_PROFILE=codex` keeps
  the installed plugin's text.
- **Agents reason in the open.** The skill asks for one sentence of intent before
  each call, the same intent in `title`, one sentence about what was observed
  after, and no code or marker tokens in chat.
- **The skill reaches opencode too.** `mecua register` installs it in
  `$XDG_CONFIG_HOME/opencode/skills/mecua` (or `~/.config`), backs up a differing
  copy as `SKILL.md.bak`, and `mecua doctor` warns when an installed skill is
  outdated.
- **Uninstall cleans opencode.** It removes the MCP entry from `opencode.json`
  directly, in both V1 and V2 shapes, since opencode has no remove command.
- **Smaller fixes.** Doctor shows the launcher's real error message; the plugin
  version it inspects matches the one the launcher uses; the installer verifies
  `MECUA_SHA256` when set.
- **Docs and CI.** The server README covers the guidance profile, the
  runtime-update workflow and the elicitation requirement; CI checks that the
  guidance keeps the entry-point rule and no Codex app chrome.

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

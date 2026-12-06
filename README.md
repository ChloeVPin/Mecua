<div align="center">

<img src=".github/assets/logo.png" width="104" height="104" alt="Mecua" />

# Mecua

**My Everyday Computer Use Agent**

Codex Computer Use, for any MCP coding agent.
A local MCP server that gives your agent a real mouse, a keyboard, and the screen itself.

<br />

<img src=".github/assets/hero.webp" width="820" alt="An agent registering Mecua, then computing 17 × 23 = 391 in Calculator" />

</div>

<br />

## Why

Codex ships the most efficient computer-use agent we've used for coding work.
Generic CUA isn't as efficient for coding agents. Mecua doesn't pretend to be a new
model: it wraps the Codex Computer Use runtime already on your Mac and exposes it
over stdio to any MCP client.

- **Local.** Runs on your Mac. Screenshots, keystrokes and accessibility data stay there.
- **Reads, doesn't guess.** Accessibility state first, pixels when needed.
- **Asks first.** Purchases, sending, deletion, account changes, credentials and CAPTCHAs need your approval.

## Install

```bash
curl -fsSL https://mecua.vercel.app/install | sh
```

That's it. The installer puts MECUA in `~/.mecua`, finds Codex on its own,
registers MECUA with **Claude Code** and **opencode** if you have them, installs
the skill, and opens the two permission panes. Run it again any time to update.

**Needs:** macOS on Apple Silicon, and the Codex app with Computer Use turned on.
The Codex CLI is optional: with it, agent code runs in Codex's sandbox.

## Permissions

In **System Settings → Privacy & Security**, turn on **Codex Computer Use** under
**Accessibility** and **Screen Recording**. `mecua permissions` opens both panes.

## The `mecua` command

| | |
| --- | --- |
| `mecua doctor` | Checks everything and tells you how to fix what's wrong |
| `mecua update` | Updates to the latest release |
| `mecua register` | Registers MECUA with your MCP clients again |
| `mecua permissions` | Opens the two Privacy & Security panes |
| `mecua uninstall` | Removes MECUA. Codex is never touched |
| `mecua version` | Shows the MECUA, Kit and Codex runtime versions |

## MECUA Kit

MECUA loads its own JavaScript layer, the Kit, into the runtime right after
Codex's. It only adds; it never changes Codex's files or API, and it never skips
an approval. It's how MECUA ships improvements on its own schedule. Agents can
read `globalThis.mecua.info()`.

<details>
<summary><b>Manual setup</b></summary>

<br />

Copy `server/` anywhere, then register its launcher with your client:

```bash
claude mcp add --transport stdio --scope user mecua -- "/path/to/server/bin/cua-mcp"
opencode mcp add --global mecua -- "/path/to/server/bin/cua-mcp"
```

Any stdio client: merge [`server/mcp/generic.mcp.json`](server/mcp/generic.mcp.json).
Load [`server/SKILL.md`](server/SKILL.md) as agent instructions. Clients must support
MCP form elicitation to approve actions.

The launcher finds Codex automatically. To point it somewhere specific, set
`CUA_HOME`, `SKY_CUA_SERVICE_PATH` or `CODEX_CLI_PATH`. `mecua register` saves those
in `~/.config/mecua/env` so every client, including opencode, gets them.

Full test: `server/smoke-test.sh` opens Calculator, enters 17 × 23, reads `391`,
takes a screenshot, quits, and resets.

</details>

## Repository

| Path | |
| --- | --- |
| [`server/`](server) | What gets installed: launcher, `mecua` command, Kit, skill, smoke test |
| [`install.sh`](install.sh) | The installer served at mecua.vercel.app/install |
| [`site/`](site) | The landing page — React, Vite, WebGL glass |

## Safety

Mecua's skill tells agents to confirm before anything irreversible, stop at
permission dialogs, and never exfiltrate screen content. These are instructions,
not a sandbox: the macOS permission prompts are the hard boundary. One agent should
own the desktop at a time. See [SECURITY.md](SECURITY.md).

Read [CHANGELOG.md](CHANGELOG.md) for what changed in each release.

## Notice

Mecua is an independent, unofficial project. It is not affiliated with or endorsed
by OpenAI. It does not include or redistribute Codex binaries; it runs the copy
already installed on your Mac.

<br />

<div align="center">
<sub>MIT · Allo by Josh Puckett · Liquid Glass by Bilal Gürşen</sub>
</div>

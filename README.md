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

## Requirements

- macOS on Apple Silicon
- The Codex desktop app with Computer Use enabled, and the Codex CLI
- Python 3, for the smoke test
- An MCP client that supports **form elicitation** for approvals

## Install

```bash
git clone https://github.com/ChloeVPin/Mecua.git
mkdir -p ~/agents-shared
cp -R Mecua/server ~/agents-shared/codex-computer-use
```

The wrapper looks for the Codex runtime at `~/.codex/computer-use`. If yours lives
inside the Codex app instead, point it there:

```bash
export CUA_HOME="/Applications/ChatGPT.app/Contents/Resources/cua_node"
```

Check the transport:

```bash
~/agents-shared/codex-computer-use/smoke-test.sh --handshake
```

## Connect a client

**Claude Code**

```bash
claude mcp add --transport stdio --scope user mecua -- "$HOME/agents-shared/codex-computer-use/bin/cua-mcp"
```

**opencode**

```bash
opencode mcp add mecua -- "$HOME/agents-shared/codex-computer-use/bin/cua-mcp"
```

**Any stdio client** — merge [`server/mcp/generic.mcp.json`](server/mcp/generic.mcp.json).

Then load [`server/SKILL.md`](server/SKILL.md) as agent instructions. For Claude Code:

```bash
mkdir -p ~/.claude/skills/mecua
cp ~/agents-shared/codex-computer-use/SKILL.md ~/.claude/skills/mecua/SKILL.md
```

## Permissions

In **System Settings → Privacy & Security**, enable **Accessibility** and
**Screen Recording** for **Codex Computer Use**. macOS asks once.

## Verify

```bash
~/agents-shared/codex-computer-use/smoke-test.sh
```

Opens Calculator, enters 17 × 23, reads `391` from the accessibility tree, takes a
screenshot, quits, and resets. Every stage prints `PASS` or `FAIL`.

## Repository

| Path | |
| --- | --- |
| [`server/`](server) | The MCP wrapper, skill, smoke test and client configs |
| [`site/`](site) | The landing page — React, Vite, WebGL glass |

## Safety

Mecua's skill tells agents to confirm before anything irreversible, stop at
permission dialogs, and never exfiltrate screen content. These are instructions,
not a sandbox: the macOS permission prompts are the hard boundary. One agent should
own the desktop at a time. See [SECURITY.md](SECURITY.md).

## Notice

Mecua is an independent, unofficial project. It is not affiliated with or endorsed
by OpenAI. It does not include or redistribute Codex binaries; it runs the copy
already installed on your Mac.

<br />

<div align="center">
<sub>MIT · Allo by Josh Puckett · Liquid Glass by Bilal Gürşen</sub>
</div>

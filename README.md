<img src=".github/assets/logo.png" alt="Mecua" width="64">

# Mecua

Codex Computer Use, for any MCP coding agent. A local MCP server that gives your agent a real mouse, a keyboard, and the screen.

It runs on your Mac and keeps screenshots, keystrokes, and accessibility data there. It reads accessibility state first and pixels only when needed, and it asks before purchases, sending, deletion, account changes, credentials, or CAPTCHAs.

## Install

```sh
curl -fsSL https://mecua.vercel.app/install | sh
```

Needs macOS on Apple Silicon and the Codex app with Computer Use turned on. The installer puts Mecua in `~/.mecua`, finds Codex, registers Mecua with Claude Code and opencode if they are installed, installs its skill for each client, and opens the permission panes. Run it again to update.

## Spaces

<a href="https://mecua.vercel.app/#film"><img src=".github/assets/spaces.webp" alt="I just want to finish one sentence. My agents can do the rest. Beside it, six live previews of agents at work." width="480"></a>

[Watch the film](https://mecua.vercel.app/#film). Thirty seconds, better with sound.

```sh
mecua space start "Fix login bug" --by Claude
```

Gives an agent its own display, so it can use apps while you keep your screen, pointer and keyboard. You watch it in a small live preview labelled `Claude · Fix login bug`, which you can drag anywhere or tuck into a side of the screen. When the agent needs you, the preview says so: step in, do your part, and press Control-Option-Escape to come back.

Up to six can be open. Their previews stack: scroll to flip through, fan them out, or drag one off on its own.

The first run builds it, which needs the Xcode Command Line Tools (`xcode-select --install`). It uses a private macOS feature, so a macOS update could break it. [How it works](server/README.md#spaces).

## Permissions

In System Settings → Privacy & Security, turn on **Codex Computer Use** under **Accessibility** and **Screen Recording**. `mecua permissions` opens both panes.

To use spaces, turn on both for the app your agent runs in too, such as Terminal or Claude, and reopen it. Without them a space can't move windows or show its preview.

## Commands

| | |
| --- | --- |
| `mecua doctor` | Check everything and say how to fix what is wrong |
| `mecua update` | Update to the latest release |
| `mecua register` | Register with your MCP clients again |
| `mecua permissions` | Open the two Privacy & Security panes |
| `mecua space` | Open, use and close displays for agents |
| `mecua uninstall` | Remove Mecua. Codex is never touched |
| `mecua version` | Mecua, Kit, and Codex runtime versions |

## Manual setup

```sh
claude mcp add --transport stdio --scope user mecua -- "/path/to/server/bin/cua-mcp"
opencode mcp add --global mecua -- "/path/to/server/bin/cua-mcp"
```

Any stdio client can merge [`server/mcp/generic.mcp.json`](server/mcp/generic.mcp.json). Clients must support MCP form elicitation to approve actions. `mecua register` saves custom Codex paths in `~/.config/mecua/env`.

Full test: `server/smoke-test.sh` opens Calculator, enters 17 × 23, reads 391, takes a screenshot, quits, and resets.

## Safety

The skill tells agents to confirm before anything irreversible, stop at permission dialogs, and never exfiltrate screen content. Those are instructions, not a sandbox: the macOS permission prompts are the hard boundary. You allow each app once, until you quit or restart your agent. Agents can work at the same time in spaces of their own. On your screen, one at a time. See [SECURITY.md](SECURITY.md) and [CHANGELOG.md](CHANGELOG.md).

## Notice

Independent and unofficial. Not affiliated with or endorsed by OpenAI. Mecua includes no Codex binaries; it runs the copy already installed on your Mac.

MIT · Allo by Josh Puckett · Liquid Glass by Bilal Gürşen

Film music: [Funk Trunk](https://freemusicarchive.org/music/Ketsa/cc-by-free-to-use-for-anything/funk-trunk/) by Ketsa, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), edited

# MECUA server

This folder is what the installer puts in `~/.mecua`.

| Path | |
| --- | --- |
| `bin/cua-mcp` | The MCP server your client runs. Finds Codex, loads the Kit, starts the runtime |
| `bin/mecua` | `doctor`, `update`, `register`, `permissions`, `uninstall`, `version` |
| `lib/discover.sh` | Finds the Codex runtime, helper and CLI |
| `lib/agent-guidance.json` | The client-agnostic `js` tool description every agent gets |
| `kit/` | MECUA Kit, loaded into the runtime after Codex's `cua` |
| `SKILL.md` | Agent instructions |
| `smoke-test.sh` | `--handshake` checks the server; no flag runs the full Calculator test |
| `compat.json` | Codex runtime versions MECUA has been verified with |
| `VERSION` | The MECUA version everything reads |
| `mcp/*.mcp.json` | Client entries for manual setup |

## Finding Codex

The launcher uses the first match:

| Piece | Override | Then searches |
| --- | --- | --- |
| Runtime | `CUA_HOME` | `~/.codex/computer-use/cua_node`, then inside the Codex app |
| Helper | `SKY_CUA_SERVICE_PATH` | `~/.codex/computer-use/Codex Computer Use.app` |
| CLI (optional) | `CODEX_CLI_PATH` | the standalone install, `codex` on your PATH, then inside the app |

With the CLI, agent code runs in Codex's sandbox. Without it, the runtime starts its
JavaScript kernel directly, using the runtime's own `--disable-sandbox` mode.

## How it launches

```
MCP client → bin/cua-mcp → runtime's signed Node → node_repl → Codex Computer Use
```

The helper only accepts a launcher whose parent is the runtime's own signed Node,
so the launcher always starts `node_repl` through it. No vendor binary is patched or
re-signed. Tool descriptions and policies are read at launch from the Codex plugin
under `$CODEX_HOME/plugins`; MECUA ships none of that text.

## MECUA Kit

The runtime builds the `cua` API from one startup line. The launcher appends a
second one that imports `@mecua/kit` from `kit/node_modules`. The Kit only adds to
the runtime, never patches `cua`, and never bypasses approvals. If it fails to
load, the server still starts.

## What agents see

The runtime's own tool text is written for the Codex app: @-mentions, browser
activities and marker tokens that mean nothing to another MCP client. MECUA replaces
the `js` description and the server instructions with `lib/agent-guidance.json`. It
keeps the entry-point rule and the core API, drops the Codex app chrome, and asks the
agent to say its intent in chat and in `title` instead of pasting actions. Set
`MECUA_TOOL_PROFILE=codex` to keep the installed plugin's text unchanged.

`mecua register` installs `SKILL.md` for Claude Code (`~/.claude/skills/mecua`) and
opencode (`$XDG_CONFIG_HOME/opencode/skills/mecua`, or `~/.config/opencode/skills/mecua`).
A differing installed copy is kept as `SKILL.md.bak`. For any other client, point it
at `~/.mecua/SKILL.md`.

The Codex runtime updates often. `compat.json` lists the versions MECUA has been
verified with, and `mecua doctor` warns when the installed runtime is newer. When you
add a verified version, re-read `agent-guidance.json` against the APIs the runtime
returns: the guidance tells agents to trust the returned documentation, so a stale
sentence is a hint, not a hard limit.

Approvals use MCP form elicitation. A client that doesn't support it stalls at the
first approval, and MECUA can't grant that capability from the server side; the skill
tells the agent to stop and say so.

## Tools

`js`, `js_reset`, `js_add_node_module_dir`, `turn_ended`, from the Codex runtime.

The first `js` call, and the first after a reset, must be exactly one entry point,
such as `let app = await cua.getApp("com.apple.calculator")`. Read the returned
state before acting, and re-read it after every action. Clients must support MCP
form elicitation to approve actions.

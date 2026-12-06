# Mecua server

A POSIX wrapper that launches the locally installed Codex Computer Use runtime as a
stdio MCP server.

| File | |
| --- | --- |
| `bin/cua-mcp` | The server. Checks dependencies, then starts `node_repl` under the runtime's signed Node |
| `SKILL.md` | Agent instructions: first-call rule, API, confirmations, sharing the desktop |
| `smoke-test.sh` | `--handshake` checks the transport; no flag runs the full Calculator test |
| `mcp/*.mcp.json` | Ready-to-merge client entries |

## Tools

`js`, `js_reset`, `js_add_node_module_dir`, `turn_ended`.

## Overrides

| Variable | Default |
| --- | --- |
| `CUA_HOME` | `~/.codex/computer-use/cua_node` |
| `CODEX_HOME` | `~/.codex` |
| `SKY_CUA_SERVICE_PATH` | `~/.codex/computer-use/Codex Computer Use.app` |
| `CODEX_CLI_PATH` | `~/.codex/packages/standalone/current/bin/codex` |

A missing dependency exits with one line naming the path.

## How it launches

```
MCP client → bin/cua-mcp → signed Node supervisor → node_repl → Codex Computer Use
```

The helper authenticates the launcher's parent process, so the wrapper keeps the
runtime's own signed Node as the parent. Do not replace the configured command with
a direct `node_repl` launch. No vendor binary is patched or re-signed.

The runtime's tool descriptions and policies are read at launch from the Codex
Computer Use plugin installed under `$CODEX_HOME/plugins`. Mecua ships none of that
text. Point `CUA_PLUGIN_MCP_JSON` at a plugin `.mcp.json` to use a specific one.

## First call

The first `js` call, and the first after a reset, must be exactly one entry point:

```js
let app = await cua.getApp("com.apple.calculator")
```

Other entry points: `cua.getState()`, `cua.getTab(...)`, `cua.createBrowserTab(...)`.
Read the returned state before acting, and re-read it after every action.

## Clients

Clients must support MCP form elicitation to approve app actions. The smoke test
approves only its own Calculator actions; real agents must ask the user.

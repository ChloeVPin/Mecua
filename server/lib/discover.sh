# MECUA: finds the Codex Computer Use pieces on this Mac. Sourced, not run.
# Each finder honours its override variable, then searches the known places.

mecua_is_runtime() { [ -x "$1/bin/node_repl" ] && [ -x "$1/bin/node" ] && [ -d "$1/lib/node_modules/@oai/cua" ]; }

mecua_codex_apps() {
  for app in "/Applications/ChatGPT.app" "/Applications/Codex.app" "$HOME/Applications/ChatGPT.app" "$HOME/Applications/Codex.app"; do
    if [ -d "$app" ]; then printf '%s\n' "$app"; fi
  done
  if command -v mdfind >/dev/null 2>&1; then
    mdfind "kMDItemCFBundleIdentifier == 'com.openai.codex'" 2>/dev/null || true
  fi
}

mecua_find_runtime() {
  if [ -n "${CUA_HOME:-}" ]; then mecua_is_runtime "$CUA_HOME"; return; fi
  if mecua_is_runtime "$HOME/.codex/computer-use/cua_node"; then CUA_HOME="$HOME/.codex/computer-use/cua_node"; return 0; fi
  found=$(mecua_codex_apps | while IFS= read -r app; do
    if mecua_is_runtime "$app/Contents/Resources/cua_node"; then printf '%s\n' "$app/Contents/Resources/cua_node"; break; fi
  done || true)
  [ -n "$found" ] || return 1
  CUA_HOME=$found
}

mecua_find_helper() {
  if [ -n "${SKY_CUA_SERVICE_PATH:-}" ]; then [ -x "$SKY_CUA_SERVICE_PATH/Contents/MacOS/SkyComputerUseService" ]; return; fi
  for app in "$HOME/.codex/computer-use/Codex Computer Use.app"; do
    if [ -x "$app/Contents/MacOS/SkyComputerUseService" ]; then SKY_CUA_SERVICE_PATH=$app; return 0; fi
  done
  return 1
}

# The CLI is optional. Without it MECUA runs the runtime without Codex's sandbox.
mecua_find_cli() {
  if [ -n "${CODEX_CLI_PATH:-}" ]; then [ -x "$CODEX_CLI_PATH" ]; return; fi
  for cli in "$HOME/.codex/packages/standalone/current/bin/codex" "$(command -v codex 2>/dev/null)"; do
    if [ -n "$cli" ] && [ -x "$cli" ]; then CODEX_CLI_PATH=$cli; return 0; fi
  done
  found=$(mecua_codex_apps | while IFS= read -r app; do
    if [ -x "$app/Contents/Resources/codex-cli/bin/codex" ]; then printf '%s\n' "$app/Contents/Resources/codex-cli/bin/codex"; break; fi
  done || true)
  [ -n "$found" ] || return 1
  CODEX_CLI_PATH=$found
}

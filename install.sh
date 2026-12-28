#!/bin/sh
# MECUA installer
#   curl -fsSL https://mecua.vercel.app/install | sh
#
# Installs to ~/.mecua, links `mecua` into ~/.local/bin, registers MECUA with
# the MCP clients it finds, and runs `mecua doctor`. Safe to run again: it
# updates in place. It never modifies Codex.
#
# Options (environment):
#   MECUA_REF=v0.1.1     install a specific release or branch (default: latest release)
#   MECUA_SHA256=<hex>   verify the downloaded tarball against this sha256
#   MECUA_SOURCE=/path   install from a local checkout instead of downloading
set -eu

REPO="ChloeVPin/Mecua"
DEST="$HOME/.mecua"
BIN_DIR="$HOME/.local/bin"

if [ -t 1 ]; then B=$(printf '\033[1m'); D=$(printf '\033[2m'); G=$(printf '\033[32m'); R=$(printf '\033[31m'); N=$(printf '\033[0m'); else B= D= G= R= N=; fi
say() { printf '%s\n' "$1"; }
step() { printf '%s→%s %s\n' "$D" "$N" "$1"; }
die() { printf '%s✗ %s%s\n' "$R" "$1" "$N" >&2; exit 1; }

[ "$(uname -s)" = Darwin ] || die "MECUA runs on macOS."
[ "$(uname -m)" = arm64 ] || die "MECUA needs a Mac with Apple Silicon."

UPDATING=0
[ -f "$DEST/VERSION" ] && UPDATING=1

say "${B}MECUA${N} ${D}Codex Computer Use for any MCP agent${N}"
say ""

WORK=$(mktemp -d "${TMPDIR:-/tmp}/mecua.XXXXXX")
trap 'rm -rf "$WORK"' EXIT INT TERM

if [ -n "${MECUA_SOURCE:-}" ]; then
  [ -d "$MECUA_SOURCE/server" ] || die "MECUA_SOURCE has no server/ folder: $MECUA_SOURCE"
  step "Using local source $MECUA_SOURCE"
  cp -R "$MECUA_SOURCE/server" "$WORK/server"
  rm -f "$WORK/server/space/space" # built from whatever the source was then; build it afresh
else
  command -v curl >/dev/null 2>&1 || die "The installer needs curl."
  REF=${MECUA_REF:-}
  if [ -z "$REF" ]; then
    # The release page redirect gives the latest tag without the rate-limited API.
    REF=$(curl -fsSIL -o /dev/null -w '%{url_effective}' "https://github.com/$REPO/releases/latest" 2>/dev/null \
      | sed -n 's#.*/tag/##p' | head -n 1 || true)
    case "$REF" in v[0-9]*) ;; *) REF=main ;; esac
  fi
  step "Downloading MECUA $REF"
  curl -fsSL "https://codeload.github.com/$REPO/tar.gz/$REF" -o "$WORK/mecua.tar.gz" \
    || die "Couldn't download MECUA $REF."
  if [ -n "${MECUA_SHA256:-}" ]; then
    command -v shasum >/dev/null 2>&1 || die "MECUA_SHA256 needs shasum."
    actual=$(shasum -a 256 "$WORK/mecua.tar.gz" | awk '{print $1}')
    [ "$actual" = "$MECUA_SHA256" ] || die "Checksum mismatch for MECUA $REF: expected $MECUA_SHA256, got $actual."
    step "Checksum verified"
  fi
  tar -xzf "$WORK/mecua.tar.gz" -C "$WORK"
  SRC=$(find "$WORK" -mindepth 2 -maxdepth 2 -type d -name server | head -n 1)
  [ -n "$SRC" ] && [ -f "$SRC/VERSION" ] || die "The download didn't contain a MECUA server."
  mv "$SRC" "$WORK/server"
fi

VERSION=$(cat "$WORK/server/VERSION")
step "Installing MECUA $VERSION to $DEST"
chmod +x "$WORK/server/bin/"* "$WORK/server/smoke-test.sh"
rm -rf "$DEST.new" "$DEST.old"
cp -R "$WORK/server" "$DEST.new"
[ -d "$DEST" ] && mv "$DEST" "$DEST.old"
mv "$DEST.new" "$DEST"
rm -rf "$DEST.old"

mkdir -p "$BIN_DIR"
ln -sfn "$DEST/bin/mecua" "$BIN_DIR/mecua"
step "Linked mecua into $BIN_DIR"

step "Registering with your MCP clients"
"$DEST/bin/mecua" register

if [ -d "$HOME/agents-shared/codex-computer-use" ]; then
  say "  ${D}An older install exists at ~/agents-shared/codex-computer-use. It's no longer used; delete it when you like.${N}"
fi

say ""
"$DEST/bin/mecua" doctor || true

if [ "$UPDATING" = 0 ] && [ -z "${MECUA_UPDATE:-}" ] && [ -z "${MECUA_SOURCE:-}" ]; then
  say ""
  say "Last step: turn on ${B}Codex Computer Use${N} in Accessibility and Screen Recording."
  "$DEST/bin/mecua" permissions || true
fi

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) say ""; say "Add ${B}$BIN_DIR${N} to your PATH to use the mecua command:"; say "  echo 'export PATH=\"\$HOME/.local/bin:\$PATH\"' >> ~/.zshrc" ;;
esac

say ""
say "${G}MECUA $VERSION is installed.${N} Restart your agent, then ask it to use your Mac."

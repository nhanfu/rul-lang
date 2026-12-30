#!/usr/bin/env sh
# Installer of the Rux toolchain in this tree: the `rul` command and the `ruxc` compiler, built from source.
# The toolchain is Linux x86_64 only (it starts from the seed programs in rux/seed). No Rust is needed.
# Usage: sh install.sh                      from a checkout: installs the committed state of that checkout
#        curl -fsSL <url of this file> | sh  clones the repository first
# Optional overrides:
#   RUX_REF=develop                 branch or tag to clone (not used from a checkout)
#   RUX_REPO=<url or path>          repository to clone (not used from a checkout)
#   RUX_HOME=$HOME/.local/share/rux where the source tree and the built tools are kept
#   RUL_INSTALL_DIR=$HOME/.local/bin where the `rul` and `ruxc` commands are put
set -eu

REPO=${RUX_REPO:-https://github.com/nhanfu/rul-lang.git}
REF=${RUX_REF:-develop}
ROOT=${RUX_HOME:-$HOME/.local/share/rux}
BIN=${RUL_INSTALL_DIR:-$HOME/.local/bin}
MARK=.rux-install

die() { echo "install: $1" >&2; exit 1; }

case "$(uname -s) $(uname -m)" in
  "Linux x86_64"|"Linux amd64") ;;
  *) die "only Linux x86_64 is supported, this is $(uname -s) $(uname -m)" ;;
esac
for tool in bash git tar awk sed sha256sum nproc mktemp; do
  command -v "$tool" >/dev/null 2>&1 || die "the command '$tool' is needed and was not found"
done
# the paths are written into the two command files between single quotes
case "$ROOT$BIN" in *\'*) die "RUX_HOME and RUL_INSTALL_DIR must not contain a single quote" ;; esac
case $ROOT in /*) ;; *) ROOT=$(pwd)/$ROOT ;; esac
# an existing RUX_HOME is replaced only when an earlier run of this script made it
if [ -e "$ROOT" ] && [ ! -f "$ROOT/$MARK" ]; then
  die "$ROOT exists and was not made by this installer: move it away or set RUX_HOME"
fi

NEW=$ROOT.new.$$
trap 'rm -rf "$NEW"' EXIT
mkdir -p "$NEW"

SRC=
case $0 in
  */install.sh|install.sh)
    here=$(cd "$(dirname "$0")" && pwd)
    if [ -f "$here/rux/bootstrap.sh" ] && [ -e "$here/.git" ]; then SRC=$here; fi ;;
esac
if [ -n "$SRC" ]; then
  echo "==> Copying the committed tree of $SRC"
  git -C "$SRC" archive --format=tar HEAD > "$NEW/tree.tar"
  tar -xf "$NEW/tree.tar" -C "$NEW"
  rm "$NEW/tree.tar"
else
  echo "==> Cloning $REPO ($REF)"
  git clone --quiet --depth 1 --branch "$REF" "$REPO" "$NEW"
fi
[ -f "$NEW/rux/bootstrap.sh" ] || die "this tree has no rux/bootstrap.sh (is RUX_REF right?)"

echo "==> Building the tools (a few minutes)"
bash "$NEW/rux/bootstrap.sh"
[ -x "$NEW/rux/build/rul" ] && [ -x "$NEW/rux/build/ruxc" ] || die "the build did not make rul and ruxc (is RUX_REF right?)"
: > "$NEW/$MARK"

rm -rf "$ROOT"
mv "$NEW" "$ROOT"

# not links: each tool finds the others and the standard library from the path it is started by
mkdir -p "$BIN"
for name in rul ruxc; do
  printf '#!/bin/sh\nexec '\''%s/rux/build/%s'\'' "$@"\n' "$ROOT" "$name" > "$BIN/.$name.tmp.$$"
  chmod 0755 "$BIN/.$name.tmp.$$"
  mv -f "$BIN/.$name.tmp.$$" "$BIN/$name"
done

echo "==> Installed: $BIN/rul and $BIN/ruxc (tree and tools in $ROOT)"
case ":$PATH:" in
  *":$BIN:"*) ;;
  *) echo "==> $BIN is not in PATH: add it, for example: export PATH=\"$BIN:\$PATH\"" ;;
esac
echo "==> Try: rul new hello && cd hello && rul run"

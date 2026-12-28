#!/bin/sh
# examples/checklist/build.sh [--ir] OUT: build the checklist (--ir: the verified image instead, for web/build.sh). A package path may not leave the folder of rux.toml, so the
# program and packages/ui are put together in a temporary project first.
R=$(cd "$(dirname "$0")/../.." && pwd)
IR=
if [ "$1" = --ir ]; then IR=--ir; shift; fi
[ $# -eq 1 ] || { echo "usage: build.sh [--ir] OUT" >&2; exit 64; }
out=$(cd "$(dirname "$1")" && pwd)/$(basename "$1")
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/pkgs/ui"
cp "$R/examples/checklist/checklist.rux" "$R/examples/checklist/rux.toml" "$W/"
cp "$R/packages/ui/ui.rux" "$R/packages/ui/package.toml" "$W/pkgs/ui/"
cd "$W" && "$R/rux/build/rulc" $IR checklist.rux "$out"

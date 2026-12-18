#!/bin/sh
# Required release entry point: never package stale generated world data.
set -eu
cd "$(dirname "$0")/../.."
if [ "$#" -ne 2 ]; then
    echo "Usage: $0 <Godot export preset> <output>" >&2
    exit 2
fi
GODOT="${GODOT:-godot}"
"$GODOT" --headless --path . -s res://tools/knowledge/build_catalog.gd -- --check
"$GODOT" --headless --path . --export-release "$1" "$2"

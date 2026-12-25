#!/usr/bin/env bash
# Launch C&C Generals: Zero Hour Online Multiplayer Server powered by the Home Runtime.
# Usage:
#   ./scripts/play-online.sh [PORT]
#
# Resolves the Home JS/TS runtime automatically (HOME_BIN -> `home` -> local Home runtime -> bun fallback).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
PORT="${1:-${PORT:-4173}}"

resolve_home_runtime() {
    if [ -n "${HOME_BIN:-}" ] && [ -x "$HOME_BIN" ]; then
        echo "$HOME_BIN"
        return 0
    fi
    for candidate in \
        "$(command -v home 2>/dev/null || true)" \
        "$HOME/.cache/home-eco/netwk/home" \
        "$HOME/Code/Home/lang/zig-out/bin/home" \
        "$HOME/Code/Home/lang-release/zig-out/bin/home" \
        "$(command -v bun 2>/dev/null || true)"
    do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            if "$candidate" -e "if (typeof Bun?.serve !== 'function') process.exit(1)" >/dev/null 2>&1; then
                echo "$candidate"
                return 0
            fi
        fi
    done
    return 1
}

RUNTIME="$(resolve_home_runtime || true)"
if [ -z "$RUNTIME" ]; then
    echo "ERROR: Could not locate a Home runtime binary with Bun.serve support." >&2
    echo "Set HOME_BIN=/path/to/home or install Home / Bun." >&2
    exit 1
fi

echo "Starting Generals Online with runtime: $RUNTIME"
cd "$PROJECT_DIR"
PORT="$PORT" exec "$RUNTIME" online/server.ts

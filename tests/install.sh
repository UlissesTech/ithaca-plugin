#!/usr/bin/env bash
# Installs the plugin from this folder into a throwaway config folder and
# checks that Claude Code lists it. Signs in to nothing.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
CLAUDE_CONFIG_DIR="$(mktemp -d)"
export CLAUDE_CONFIG_DIR
trap 'rm -rf "$CLAUDE_CONFIG_DIR"' EXIT
claude plugin marketplace add "$root"
claude plugin install ithaca@ulissestech
claude plugin list --json | jq -e 'any(.[]; .id == "ithaca@ulissestech" and .enabled)' >/dev/null
echo "install: ok"

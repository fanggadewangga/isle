#!/usr/bin/env bash
set -euo pipefail

echo "Stopping Isle if running..."
pkill -x Isle 2>/dev/null || true

echo "Removing /Applications/Isle.app..."
rm -rf /Applications/Isle.app

echo "Removing local Isle data & preferences..."
rm -rf "$HOME/Library/Application Support/dev.isle.macos"
defaults delete dev.isle.macos 2>/dev/null || true

echo "Resetting macOS TCC permissions for dev.isle.macos (best-effort)..."
tccutil reset Accessibility dev.isle.macos 2>/dev/null || true

echo "Isle uninstalled cleanly."

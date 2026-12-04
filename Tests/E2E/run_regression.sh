#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT_DIR"

echo "[E2E] Building release Isle binary linked against libisle_core.a..."
swift build -c release \
  -Xlinker "-L${ROOT_DIR}/target/release" \
  -Xlinker -lisle_core \
  -Xlinker -lsqlite3

echo "[E2E] Running compiled binary --self-test..."
"${ROOT_DIR}/.build/release/Isle" --self-test

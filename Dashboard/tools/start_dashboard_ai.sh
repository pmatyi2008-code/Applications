#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export LOCAL_AI_URL="${LOCAL_AI_URL:-http://127.0.0.1:8770}"
exec python3 train_server.py

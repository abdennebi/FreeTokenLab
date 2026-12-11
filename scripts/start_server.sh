#!/usr/bin/env bash
# ==============================================================================
# start_server.sh — Lancement du serveur FreeToken optimisé (RTX 3070 8GB / 32GB RAM)
# ==============================================================================
set -euo pipefail

LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${LAB_DIR}/../FreeToken" 2>/dev/null && pwd || pwd)"
cd "$REPO_ROOT"

source "${LAB_DIR}/env.sh" || source .venv/bin/activate

MODEL="${1:-RadixArk/Qwen4-35B-A3B-NVFP4}"
HOST="${2:-127.0.0.1}"
PORT="${3:-1919}"
NUM_TOKENS="${NUM_TOKENS:-32768}"
MAX_PREFILL="${MAX_PREFILL:-1024}"
MEMORY_RATIO="${MEMORY_RATIO:-0.85}"

echo "========================================================"
echo "  🚀 Démarrage du serveur FreeToken"
echo "  Modèle   : $MODEL"
echo "  Endpoint : http://$HOST:$PORT"
echo "  VRAM Opt : MaxPrefill=$MAX_PREFILL, MemoryRatio=$MEMORY_RATIO, KV=$NUM_TOKENS (PLE=disk, Embed=host)"
echo "========================================================"

ft serve \
  --model-path "$MODEL" \
  --text-model-only \
  --moe-strategy auto \
  --ple-backend disk \
  --embed-weights host \
  --max-running-requests 1 \
  --cuda-graph-max-bs 1 \
  --num-tokens "$NUM_TOKENS" \
  --max-prefill-length "$MAX_PREFILL" \
  --memory-ratio "$MEMORY_RATIO" \
  --host "$HOST" \
  --port "$PORT"

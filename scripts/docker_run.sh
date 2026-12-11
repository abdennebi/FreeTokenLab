#!/usr/bin/env bash
# ==============================================================================
# docker_run.sh — Lancement direct du conteneur FreeToken GPU avec options optimisées
# ==============================================================================
set -euo pipefail

MODEL="${1:-RadixArk/Qwen4-35B-A3B-NVFP4}"
PORT="${2:-1919}"
CONTAINER_NAME="freetoken-server"
HF_CACHE_DIR="${HF_CACHE_DIR:-$HOME/.cache/huggingface}"
mkdir -p "$HF_CACHE_DIR"

echo "========================================================"
echo "  Démarrage de FreeToken (Docker GPU - Mode Optimisé)"
echo "========================================================"
echo "  • Modèle             : $MODEL"
echo "  • Port               : $PORT"
echo "  • Memory Ratio       : 0.85"
echo "  • Max Prefill Length : 1024"
echo "  • MoE Strategy       : auto (PLE=disk, Embed=host)"
echo "  • KV Cache Tokens    : 32768 (32k context)"
echo "  • ulimits            : memlock=unlimited, stack=64MB"
echo "========================================================"

docker rm -f "$CONTAINER_NAME" 2>/dev/null || true

# Note sur --ulimit memlock=-1:-1 :
# Indispensable pour l'inférence MoE-offload. Permet à PyTorch et FreeToken
# de verrouiller (pin) les tenseurs d'experts en RAM physique hôte via DMA
# (Direct Memory Access / cudaHostRegister). Évite le fallback en mémoire
# paginée (swap) et débloque 100% de la bande passante du bus PCIe (Gen3/4 x16).

docker run -d \
  --gpus all \
  --ipc=host \
  --ulimit memlock=-1:-1 \
  --ulimit stack=67108864 \
  --name "$CONTAINER_NAME" \
  -p "127.0.0.1:${PORT}:1919" \
  -v "${HF_CACHE_DIR}:/mnt/storage/huggingface" \
  -v "${HF_CACHE_DIR}:/root/.cache/huggingface" \
  -e HF_HOME=/mnt/storage/huggingface \
  ghcr.io/abdennebi/freetoken:v0.2.4 \
  --model-path "$MODEL" \
  --text-model-only \
  --moe-strategy auto \
  --ple-backend disk \
  --embed-weights host \
  --max-running-requests 1 \
  --cuda-graph-max-bs 1 \
  --num-tokens 32768 \
  --max-prefill-length 1024 \
  --memory-ratio 0.85 \
  --host 0.0.0.0 \
  --port 1919

echo "✓ Conteneur $CONTAINER_NAME démarré en arrière-plan."
echo "→ Pour suivre les logs : docker logs -f $CONTAINER_NAME"

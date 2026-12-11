#!/usr/bin/env bash
# ==============================================================================
# 01_setup_host.sh — Installation des dépendances système, Node.js, nono et Python
# ==============================================================================
set -euo pipefail

echo "========================================================"
echo "  1. Vérification des dépendances système de base"
echo "========================================================"
mkdir -p "$HOME/.local/bin"
export PATH="$HOME/.local/bin:$PATH"

if command -v apt-get &>/dev/null; then
    echo "→ Installation des paquets système recommandés (build-essential, git, curl, xz, bubblewrap)..."
    sudo apt-get update -y || true
    sudo apt-get install -y build-essential git curl wget xz-utils libopenblas-dev bubblewrap || true
fi

echo "========================================================"
echo "  2. Installation de Node.js LTS (v22.24.0+)"
echo "========================================================"
NODE_VERSION="v22.24.0"
case "$(uname -m)" in
    x86_64|amd64) NODE_ARCH="x64" ;;
    *) echo "Architecture non prise en charge : $(uname -m). Seul x86_64 est pris en charge pour l'instant." >&2; exit 1 ;;
esac
NODE_MIN="v22.19.0"
if ! command -v node &>/dev/null || [ "$(printf '%s\n%s\n' "$NODE_MIN" "$(node -v)" | sort -V | head -n1)" != "$NODE_MIN" ]; then
    echo "→ Téléchargement et extraction de Node.js $NODE_VERSION dans ~/.local/..."
    TMP_NODE_DIR=$(mktemp -d)
    curl -fsSL "https://nodejs.org/dist/${NODE_VERSION}/node-${NODE_VERSION}-linux-${NODE_ARCH}.tar.xz" -o "${TMP_NODE_DIR}/node.tar.xz"
    tar -xJf "${TMP_NODE_DIR}/node.tar.xz" -C "${TMP_NODE_DIR}/"
    cp -Rf "${TMP_NODE_DIR}/node-${NODE_VERSION}-linux-${NODE_ARCH}/"* "$HOME/.local/"
    rm -rf "${TMP_NODE_DIR}"
    echo "Node.js $(node -v) et npm $(npm -v) installés avec succès."
else
    echo "Node.js $(node -v) déjà présent et compatible."
fi

echo "========================================================"
echo "  3. Installation de nono (Sandbox Kernel Landlock)"
echo "========================================================"
NONO_VERSION="${NONO_VERSION:-v0.83.0}"
if ! command -v nono &>/dev/null; then
    echo "→ Installation de nono ${NONO_VERSION} (https://nono.sh)..."
    curl -fsSL https://nono.sh/install.sh | NONO_VERSION="${NONO_VERSION}" sh
    export PATH="$HOME/.local/bin:$PATH"
fi
echo "nono $(nono --version) prêt."

echo "========================================================"
echo "  4. Installation de uv (Gestionnaire d'environnement Python)"
echo "========================================================"
if ! command -v uv &>/dev/null; then
    echo "→ Installation de uv..."
    curl -fsSL https://astral.sh/uv/install.sh | bash
    export PATH="$HOME/.cargo/bin:$HOME/.local/bin:$PATH"
fi
echo "uv $(uv --version) prêt."

echo "========================================================"
echo "  5. Création de l'environnement virtuel Python 3.12"
echo "========================================================"
LAB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
REPO_ROOT="$(cd "${LAB_DIR}/../FreeToken" 2>/dev/null && pwd || pwd)"
cd "$REPO_ROOT"

if [ ! -d ".venv" ]; then
    echo "→ Création du venv Python 3.12..."
    uv venv --python 3.12 .venv
fi

source .venv/bin/activate
echo "venv activé : $(python --version)"

echo "========================================================"
echo "  6. Installation de PyTorch CUDA et dépendances"
echo "========================================================"
echo "→ Installation de PyTorch et des kernels Triton/SGLang..."
uv pip install --upgrade pip "setuptools>=77" wheel ninja cmake
uv pip install torch==2.14.1+cu130 "torchvision>=0.29,<0.30" torchaudio --index-url https://download.pytorch.org/whl/cu130 || \
uv pip install torch torchvision torchaudio --index-url https://download.pytorch.org/whl/cu124

uv pip install "sglang-kernel==0.4.9" || true
if [ -f "${LAB_DIR}/requirements.txt" ]; then
    uv pip install -r "${LAB_DIR}/requirements.txt"
else
    uv pip install transformers accelerate safetensors huggingface_hub fastapi uvicorn pydantic requests rich fire
fi

echo "Étape 1 terminée avec succès."

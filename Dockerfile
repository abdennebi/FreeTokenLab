# ==============================================================================
# FreeToken Multi-Stage / Layer-Cached Optimized Dockerfile
# ==============================================================================
# Image de base CUDA 13, alignée sur torch cu130. Variante "base" : la chaîne de
# compilation CUDA 13 (nvcc, en-têtes) vient des wheels pip de la couche 2 ;
# l'image apporte seulement le runtime et les variables du NVIDIA Container
# Toolkit. NVIDIA_REQUIRE_CUDA=cuda>=13.0 : le conteneur refuse de démarrer avec
# un pilote < 580 sur GeForce (NVIDIA tolère des branches plus anciennes en datacenter).
FROM nvidia/cuda:13.0.2-base-ubuntu22.04

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONUNBUFFERED=1

# ------------------------------------------------------------------------------
# Layer 1: System Packages & Build Toolchain (Cached permanently)
# ------------------------------------------------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    cmake \
    ninja-build \
    git \
    curl \
    wget \
    xz-utils \
    libopenblas-dev \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

# Install pinned uv package manager
COPY --from=ghcr.io/astral-sh/uv:0.13.14 /uv /uvx /bin/

WORKDIR /workspace

# ------------------------------------------------------------------------------
# Layer 2: Python 3.12 Virtual Environment & Core CUDA 13 Wheels (Heavy: ~10 GB, Cached permanently)
# ------------------------------------------------------------------------------
ENV VIRTUAL_ENV=/opt/venv
RUN uv venv --python 3.12 $VIRTUAL_ENV
ENV PATH="$VIRTUAL_ENV/bin:$PATH"

RUN uv pip install --upgrade pip "setuptools>=77" wheel ninja cmake && \
    uv pip install torch==2.14.1+cu130 "torchvision>=0.29,<0.30" torchaudio --index-url https://download.pytorch.org/whl/cu130 && \
    uv pip install cuda-toolkit nvidia-cuda-crt nvidia-cuda-nvcc nvidia-cuda-runtime nvidia-cuda-cccl && \
    uv pip install sglang-kernel==0.4.9

# ------------------------------------------------------------------------------
# Layer 3: Third-Party Dependencies (Heavy: ~2 GB, Cached permanently)
# ------------------------------------------------------------------------------
COPY requirements.txt /tmp/requirements.txt
RUN uv pip install -r /tmp/requirements.txt && rm -f /tmp/requirements.txt

# ------------------------------------------------------------------------------
# Layer 4: CUDA Symlinks & Runtime Environment Variables (Cached permanently)
# ------------------------------------------------------------------------------
RUN python3 -c "import os, glob; [os.symlink(f, f.rsplit('.', 1)[0]) for f in glob.glob('/opt/venv/lib/python3.12/site-packages/nvidia/*/lib/*.so.13') if not os.path.exists(f.rsplit('.', 1)[0])]" && \
    find /opt/venv/lib/python3.12/site-packages/nvidia/ -name "libcudart.so*" -exec ln -sf {} /opt/venv/lib/python3.12/site-packages/nvidia/cu13/lib/libcudart.so \; -quit

ENV CUDA_HOME=/opt/venv/lib/python3.12/site-packages/nvidia/cu13
ENV PATH="$CUDA_HOME/bin:$PATH"
ENV CPATH="$CUDA_HOME/include/cccl:$CUDA_HOME/include"
ENV LIBRARY_PATH="$CUDA_HOME/lib:$CUDA_HOME/lib64:/opt/venv/lib/python3.12/site-packages/nvidia/cuda_runtime/lib:${LIBRARY_PATH}"
ENV LD_LIBRARY_PATH="$CUDA_HOME/lib:$CUDA_HOME/lib64:/opt/venv/lib/python3.12/site-packages/nvidia/cuda_runtime/lib:/usr/local/cuda/lib64"
ENV HF_HOME=/mnt/storage/huggingface

# ------------------------------------------------------------------------------
# Layer 5 (TOP LAYER ONLY): FreeToken Source & Native C++ Compilation (~20 MB, rebuilds in <15s)
# ------------------------------------------------------------------------------
ARG FREETOKEN_REPO=https://github.com/FlashML-org/FreeToken.git
ARG FREETOKEN_REF=v0.2.4

# git fetch accepte un tag, une branche ou un SHA complet. Pas de repli : une
# référence introuvable fait échouer le build au lieu de construire en silence
# la branche par défaut sous le nom demandé.
WORKDIR /workspace/FreeToken
RUN git init -q . && \
    git remote add origin ${FREETOKEN_REPO} && \
    git fetch -q --depth 1 origin ${FREETOKEN_REF} && \
    git checkout -q FETCH_HEAD

# Fast compile: dependencies are already resolved in Layer 2 & 3
RUN uv pip install -e . --no-build-isolation --no-deps

EXPOSE 1919

ENTRYPOINT ["ft", "serve"]
CMD ["--model-path", "RadixArk/Qwen4-35B-A3B-NVFP4", "--text-model-only", "--moe-strategy", "auto", "--ple-backend", "disk", "--embed-weights", "host", "--max-running-requests", "1", "--cuda-graph-max-bs", "1", "--num-tokens", "32768", "--max-prefill-length", "1024", "--memory-ratio", "0.85", "--host", "0.0.0.0", "--port", "1919"]

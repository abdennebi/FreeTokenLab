# FreeTokenLab

[![CI/CD & GHCR Release](https://github.com/abdennebi/FreeTokenLab/actions/workflows/build-publish-ghcr.yml/badge.svg)](https://github.com/abdennebi/FreeTokenLab/actions/workflows/build-publish-ghcr.yml)
[![Lint](https://github.com/abdennebi/FreeTokenLab/actions/workflows/lint.yml/badge.svg)](https://github.com/abdennebi/FreeTokenLab/actions/workflows/lint.yml)
[![Kernel Landlock LSM](https://img.shields.io/badge/nono-Landlock%20Kernel%20Sandbox-success.svg)](https://nono.sh)
[![Docker AMD64](https://img.shields.io/badge/Architecture-AMD64-blue.svg)](https://github.com/abdennebi/FreeTokenLab/pkgs/container/freetoken)
[![CUDA 13.0](https://img.shields.io/badge/NVIDIA-CUDA%2013.0-green.svg)](https://developer.nvidia.com/cuda-toolkit)
[![DeepSeek Harness](https://img.shields.io/badge/DSH-v0.2.2--rc.5-blueviolet.svg)](https://github.com/deepseek-ai/deepseek-harness)
[![Dependabot](https://img.shields.io/badge/Dependabot-Enabled-brightgreen.svg?logo=dependabot)](https://github.com/abdennebi/FreeTokenLab/security/dependabot)
[![License](https://img.shields.io/badge/License-Apache%202.0-orange.svg)](LICENSE)
[![French Documentation](https://img.shields.io/badge/Lang-Français-red.svg)](README_FR.md)

**FreeTokenLab** runs a local AI coding environment on consumer hardware. It serves the 35-billion-parameter Mixture-of-Experts model **`RadixArk/Qwen4-35B-A3B-NVFP4`** on an **8 GB VRAM GPU** with [FreeToken](https://github.com/FlashML-org/FreeToken), and drives it with the [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness) coding agent, confined by the [nono](https://nono.sh) Landlock sandbox and Bubblewrap.

> French documentation: [README_FR.md](README_FR.md).

---

## Overview

- **One command**: `make up` starts the inference server and the DSH web UI from pre-built images.
- **35B MoE on 8 GB of VRAM**: experts are offloaded to host RAM (`--moe-strategy auto`, `--ple-backend disk`, `--embed-weights host`) with a **32,768-token context**. About 27.8 tok/s on an RTX 3070 8 GB.
- **DSH web UI** at `http://127.0.0.1:8080`: chat, file explorer, git diff viewer and session history.
- **Prebuilt images** (`linux/amd64`) published on GHCR, so nothing needs to be compiled locally.
- **Local inference**: prompts and code are sent only to the local FreeToken server. The API keys are local placeholders (`dummy-key`).

---

## Architecture

```mermaid
flowchart LR
    subgraph Host ["Host machine"]
        Browser["Web browser\nhttp://127.0.0.1:8080"]
        ProjectDir["Agent workspace\n(PROJECT_DIR, default: this repository)"]
        HFCache["Model cache\n(HF_CACHE_DIR, default: ~/.cache/huggingface)"]
    end

    subgraph DockerCompose ["Docker Compose stack"]
        direction TB
        subgraph S1 ["Service: freetoken"]
            FT["FreeToken GPU engine\nport 1919 (127.0.0.1)\n32k context"]
            HC["Healthcheck\nGET /health"]
        end

        subgraph S3 ["Service: dsh-proxy"]
            PROXY["socat relay\n127.0.0.1:8080"]
        end

        subgraph S2 ["Service: dsh (internal network only)"]
            DSH["DeepSeek Harness web UI\nport 8080"]
            NONO["nono\n(Landlock filesystem sandbox)"]
            BWRAP["Bubblewrap\n(namespaces for shell commands)"]
        end

        FT --> HC
        HC -->|depends_on: service_healthy| DSH
        DSH -->|"http://freetoken:1919/v1 (network agents, internal)"| FT
        PROXY -->|network agents| DSH
        DSH -.-> NONO
        DSH -.-> BWRAP
    end

    Browser -->|HTTP 8080| PROXY
    ProjectDir -->|volume /workspace/project| DSH
    HFCache -->|volume| FT
```

---

## Security model

The protections below are what the default configuration actually enforces, together with their limits.

| Layer | What it does | Limits |
| :--- | :--- | :--- |
| **1. Local inference** | The model runs on your GPU and RAM. DSH is configured to call only FreeToken (`http://freetoken:1919/v1`), with placeholder keys. | The model weights are downloaded from Hugging Face on first start, by the `freetoken` service only. |
| **2. Landlock (`nono`)** | In the container, `dsh` is started by `nono run`, which grants read/write only to `/workspace/project` and `/home/dsh`, and read-only access to `/usr/local`, on top of the system paths nono allows by default. Anything else is refused by the kernel. | Requires a Linux kernel with Landlock (5.13+). |
| **3. Bubblewrap** | DSH runs each shell command of the agent in unprivileged Linux namespaces (`bwrap`). | Needs `seccomp:unconfined` and `apparmor:unconfined` on the `dsh` container, which widens the container's syscall surface. |
| **4. Container hardening** | `dsh` runs as a non-root user (`dsh`, UID 1000) with `cap_drop: ALL`. FreeToken's port is published on `127.0.0.1` only. | `dsh` needs `seccomp:unconfined` and `apparmor:unconfined` for Landlock and Bubblewrap. |
| **5. Supply chain** | Image tags are pinned in `docker-compose.yml` by CI. Dependabot checks GitHub Actions, base images and Python dependencies weekly. ShellCheck, Hadolint and `docker compose config` run on pull requests and pushes to main. | Tags are pinned, not image digests. |

**Network access.** The `dsh` container is attached only to `agents`, an internal Docker network (`internal: true`) that it shares with `freetoken`. The agent can reach the model by its service name, but has no internet access, no DNS resolution of outside names, and no access to the host's network services. The web UI reaches the host through `dsh-proxy`, a socat relay that runs unprivileged and read-only, and publishes `127.0.0.1:8080` only. The DSH web server listens on its address on the `agents` network and accepts only requests addressed to `127.0.0.1:8080`.

An agent with no internet cannot install packages or fetch documentation. If a project needs it, add `default` to the `networks` of the `dsh` service in a `docker-compose.override.yml`.

**Workspace.** The agent can read and modify everything in its workspace. By default this is the FreeTokenLab repository itself. To work on another project:

```bash
PROJECT_DIR=~/my-project make up
```

The directory must already exist (the stack refuses to start otherwise) and be writable by UID 1000, the `dsh` user in the container. If your own UID is different, grant access, for example with `setfacl -R -m u:1000:rwX ~/my-project`.

---

## Quick start (Docker Compose)

### Prerequisites
- **Linux x86_64**, kernel 5.13+ for Landlock. ARM64 is not supported for now.
- **Docker Engine 25+** and **Docker Compose v2.20+** (the healthcheck uses `start_interval`)
- An NVIDIA GPU, with the [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) and a driver **>= 580** (required by CUDA 13)

### Start
```bash
git clone https://github.com/abdennebi/FreeTokenLab.git
cd FreeTokenLab
make up
```

The first start downloads the model into the Hugging Face cache, which can take a while. Then open [http://127.0.0.1:8080](http://127.0.0.1:8080), or run `make open`.

### Stop
```bash
make down
```

### Configuration
| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (this repository) | Directory mounted as the agent's workspace. Must exist and be writable by UID 1000. Also the workspace of `make dsh-secure` and `make dsh-headless-secure` |
| `HF_CACHE_DIR` | `~/.cache/huggingface` | Model cache shared with the host |

---

## Native host installation

Without Docker, the scripts in `scripts/` install the stack directly on the host. They expect a FreeToken checkout next to this repository (`../FreeToken`).

```bash
make setup                      # system packages, Node.js, nono, uv, Python 3.12 venv, PyTorch
make build                      # compile FreeToken's native extensions
make serve                      # start the FreeToken server on 127.0.0.1:1919
./scripts/03_install_agents.sh  # install OpenCode, Pi, DSH and Hermes
./scripts/04_apply_configs.sh   # copy the agent configurations from configs/
./scripts/test_agents.sh        # smoke-test the four agents
```

`source env.sh` loads the environment variables (PATH, `HF_HOME`, CUDA, local endpoints).

To run DSH on the host under nono, with access limited to `PROJECT_DIR` and `~/.dsh`. As with Docker Compose, `PROJECT_DIR` defaults to this repository and must already exist:

```bash
make dsh-secure
make dsh-headless-secure PROMPT="Audit the security of src/auth"
PROJECT_DIR=~/my-project make dsh-headless-secure PROMPT="Audit the security of src/auth"
```

---

## Make targets

| Command | Description |
| :--- | :--- |
| `make up` | Start the stack (pulls the pinned images from GHCR) |
| `make down` | Stop and remove the containers |
| `make open` | Open the DSH web UI in the browser |
| `make logs` | Follow the logs of both services |
| `make ps` | Show container status |
| `make pull` | Pull the pinned images again |
| `make healthcheck` | Show FreeToken readiness (`/health`: `loading`, then `ok` once the model is loaded) |
| `make dsh-secure` | Run DSH web on the host under nono, in `PROJECT_DIR` |
| `make dsh-headless-secure` | Run a headless DSH task on the host under nono, in `PROJECT_DIR` |
| `make docker-build-all` | Build both images locally |
| `make docker-publish` | Build and push the `linux/amd64` images to GHCR |
| `make setup` / `make build` / `make serve` | Native host installation, build and server |
| `make clean` | Remove Python build caches |

---

## Versions and CI

- `upstream-sync-release.yml` checks every 6 hours for new FreeToken releases and DSH npm versions, then triggers a build with both versions.
- `build-publish-ghcr.yml` builds and pushes the `freetoken` and `freetoken-dsh` images. It then pins the new versions in `docker-compose.yml`, the `Makefile`, both Dockerfiles, `scripts/docker_run.sh` and the README badges.
- `lint.yml` runs ShellCheck, Hadolint and `docker compose config`.

---

## License and acknowledgements

- Licensed under [Apache 2.0](LICENSE).
- Built on [FreeToken](https://github.com/FlashML-org/FreeToken), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) and [nono](https://nono.sh).

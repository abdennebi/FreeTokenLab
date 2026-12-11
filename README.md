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

**FreeTokenLab** runs a local AI coding agent on a consumer GPU. It serves the 35-billion-parameter Mixture-of-Experts model **`RadixArk/Qwen4-35B-A3B-NVFP4`** on an **8 GB VRAM** card with [FreeToken](https://github.com/FlashML-org/FreeToken), and drives it with the [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness) coding agent. The agent runs with no internet access, inside a Landlock sandbox ([nono](https://nono.sh)) and Bubblewrap namespaces.

> French documentation: [README_FR.md](README_FR.md).

## Contents

- [Overview](#overview)
- [Architecture](#architecture)
- [Quick start](#quick-start)
- [Using the agent](#using-the-agent)
- [Security model](#security-model)
- [Running a 35B model on 8 GB of VRAM](#running-a-35b-model-on-8-gb-of-vram)
- [Performance](#performance)
- [Troubleshooting](#troubleshooting)
- [Native host installation](#native-host-installation)
- [Make targets](#make-targets)
- [Versions and CI](#versions-and-ci)
- [License and acknowledgements](#license-and-acknowledgements)

## Overview

- **One command**: `make up` starts the inference server and the DSH web UI from prebuilt images, and `make open` opens the UI.
- **35B MoE on 8 GB of VRAM**: the experts stay off the GPU, which runs the rest, with a 32,768-token context. About 25 tokens/s of generation and 600 tokens/s of prompt processing on an RTX 3070 ([measurements](#performance)).
- **Isolated agent**: the agent can reach the model and its workspace, and nothing else: no internet, no host services, no files outside the project.
- **Local inference**: prompts and code never leave the machine. The API keys are local placeholders (`dummy-key`).
- **Pinned and rebuilt automatically**: CI follows FreeToken and DSH releases, publishes `linux/amd64` images on GHCR and pins their versions.

## Architecture

<p align="center">
  <img src="docs/images/architecture.svg" alt="FreeTokenLab architecture: the host reaches the stack only through 127.0.0.1; dsh is attached only to the internal agents network" width="100%">
</p>

Three services run in Docker Compose. `freetoken` serves the model on the GPU and is the only service with internet access, used to download the weights. `dsh` runs the agent and its web UI on `agents`, an internal network with no route outside. `dsh-proxy` is a minimal relay that publishes the UI on `127.0.0.1:8080`. `dsh` starts only once `freetoken` reports the model as loaded.

## Quick start

### Prerequisites

| Requirement | Version |
| :--- | :--- |
| OS | Linux x86_64, kernel 5.13+ (Landlock). ARM64 is not supported for now. |
| GPU | NVIDIA, 8 GB of VRAM or more, driver 580+ (CUDA 13). Tested on an RTX 3070 8 GB. |
| RAM | 32 GB, the tested configuration. The MoE experts are kept off the GPU. |
| Docker | Docker Engine 25+, Docker Compose v2.20+ (the healthcheck uses `start_interval`), [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) |
| Disk | About 10 GB for the images and 44 GB for the model weights |

### Start

```bash
git clone https://github.com/abdennebi/FreeTokenLab.git
cd FreeTokenLab
make up
make open
```

The first start downloads the model (44 GB) into the Hugging Face cache, which can take a while. `make up` returns once the model is loaded: about 2 minutes on later starts.

`make open` opens the web UI with its access token. Without the token, `http://127.0.0.1:8080` answers 401. The token is also printed in the logs: `docker logs dsh-web 2>&1 | grep 'dsh web: http'`.

### Stop

```bash
make down
```

### Configuration

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (this repository) | The agent's workspace. Must exist and be writable by UID 1000. Also used by `make dsh-secure` and `make dsh-headless-secure`. |
| `DSH_PORT` | `8080` | Port of the web UI on `127.0.0.1` |
| `HF_CACHE_DIR` | `~/.cache/huggingface` | Model cache shared with the host |

Example: `PROJECT_DIR=~/my-project DSH_PORT=9090 make up`.

## Using the agent

**Web UI.** Run `make open`, then give the agent a task in the chat: "List the files of the project and summarize the README". The UI also has a file explorer, a git diff viewer and the session history.

**Headless, in the container.** Same isolation as the UI:

```bash
docker exec -it -w /workspace/project dsh-web \
  node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js \
  --profile headless "List the files and summarize the README"
```

**On the host, under nono.** Uses the `dsh` installed by the [native installation](#native-host-installation) and the server on `127.0.0.1:1919`. The agent is confined to `PROJECT_DIR` and `~/.dsh`, but has network access:

```bash
make dsh-headless-secure PROMPT="Audit the security of src/auth"
PROJECT_DIR=~/my-project make dsh-headless-secure PROMPT="..."
make dsh-secure    # web UI on the host; run make down first, both use port 8080
```

Answers take from a few seconds to a few tens of seconds: the model reasons before answering. Follow the services with `make logs`.

## Security model

<p align="center">
  <img src="docs/images/sandbox-layers.svg" alt="Four nested layers around the agent: Docker container on an internal network, nono Landlock sandbox, the dsh agent, Bubblewrap namespace per shell command" width="100%">
</p>

| Layer | What it enforces | Limits |
| :--- | :--- | :--- |
| **Network** | `dsh` is attached only to the internal `agents` network. It reaches `freetoken:1919`, and nothing else: no internet, no outside DNS, no host services. The UI is published on `127.0.0.1` only, through `dsh-proxy` (unprivileged, read-only). | The agent cannot install packages or fetch documentation (see below). |
| **Container** | `dsh` runs as UID 1000 with `cap_drop: ALL`. FreeToken's port is published on `127.0.0.1` only. | `dsh` needs `seccomp:unconfined` and `apparmor:unconfined` for Landlock and Bubblewrap, which widens its syscall surface. |
| **Landlock (`nono`)** | `dsh` is started by `nono run`: read and write on `/workspace/project` and `/home/dsh`, read on `/usr/local` and the system paths nono allows. The kernel refuses anything else. | Needs Linux 5.13+. |
| **Bubblewrap** | Each shell command of the agent runs in its own unprivileged namespaces (`bwrap`). | Runs inside the limits above, not instead of them. |
| **Local inference** | DSH calls only `http://freetoken:1919/v1`, with placeholder keys. | The weights are downloaded from Hugging Face on first start, by `freetoken` only. |
| **Supply chain** | CI pins image tags. Dependabot checks Actions, base images and Python dependencies weekly. ShellCheck, Hadolint and `docker compose config` run on every pull request. | Tags are pinned, not image digests. |

**Giving the agent internet access.** If a project needs it, add the `default` network to `dsh` in a `docker-compose.override.yml`:

```yaml
services:
  dsh:
    networks:
      - agents
      - default
```

**Workspace.** The agent can read and modify everything in `PROJECT_DIR`, which defaults to this repository. The directory must already exist (the stack refuses to start otherwise) and be writable by UID 1000, the `dsh` user. If your UID is different, grant access, for example with `setfacl -R -m u:1000:rwX ~/my-project`.

## Running a 35B model on 8 GB of VRAM

Qwen4-35B-A3B is a Mixture-of-Experts model: 35 billion parameters in total, but only about 3 billion active per token. FreeToken uses this to keep most of the model off the GPU:

| Flag | Effect |
| :--- | :--- |
| `--moe-strategy auto` | Resolves to `offload` on a discrete GPU: the routed experts stay off the GPU and are brought in as tokens need them, through an expert cache in VRAM. |
| `--embed-weights host` | Keeps the token embedding tables in pinned host RAM and reads their rows over PCIe, so their VRAM goes to the expert cache and the KV cache. |
| `--ple-backend disk` | Reads the per-layer embedding table straight from the checkpoint files instead of preloading it into RAM. |
| `--num-tokens 32768` | Size of the KV cache: the maximum context, prompt plus answer. |
| `--max-running-requests 1`, `--cuda-graph-max-bs 1` | One request at a time, the setting that fits in 8 GB. |
| `--memory-ratio 0.85` | Share of the free VRAM used for weights, expert cache and KV cache; the rest is runtime headroom. |

The `memlock: -1` limit in `docker-compose.yml` lets FreeToken pin memory in host RAM, so data moves to the GPU over PCIe at full speed. The NVFP4 weights are 4-bit floating point.

## Performance

Measured on an RTX 3070 8 GB (driver 580.196, PCIe 3.0 x16), Intel Core i7-10700, 32 GB of RAM, with the CUDA 13 image and [llama-benchy](https://github.com/eugr/llama-benchy) 0.4.0. Each point is the mean of 3 runs, with the prefix cache disabled and 128 tokens generated.

| Context already in the conversation | New prompt | Time to first token | Prompt processing | Generation |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 512 | 1.6 s | 315 tokens/s | 25.8 tokens/s |
| 0 | 2,048 | 3.4 s | 599 tokens/s | 26.0 tokens/s |
| 0 | 8,192 | 13.9 s | 588 tokens/s | 24.9 tokens/s |
| 4,096 | 512 | 8.4 s | 550 tokens/s | 25.2 tokens/s |
| 4,096 | 2,048 | 10.2 s | 601 tokens/s | 25.7 tokens/s |
| 4,096 | 8,192 | 20.3 s | 605 tokens/s | 24.8 tokens/s |
| 16,384 | 512 | 28.8 s | 587 tokens/s | 24.8 tokens/s |
| 16,384 | 2,048 | 30.5 s | 605 tokens/s | 25.3 tokens/s |
| 16,384 | 8,192 | 40.6 s | 605 tokens/s | 24.7 tokens/s |

- **Generation stays at about 25 tokens/s** from an empty context to 24,600 tokens.
- **Prompt processing reaches about 600 tokens/s** from 2,048 tokens on. Short prompts are slower because of a fixed cost of about 0.8 s per request.
- **The time to first token grows with what must be read**: 3.4 s for 2,048 tokens, 41 s for 24,600. These figures are worst cases: in an agent session the prefix cache, on by default, avoids reading the earlier conversation again.

FreeToken sends an empty first message as soon as it receives a request, so llama-benchy's own prompt-processing column is not usable. The table measures up to the first generated token, and computes prompt processing as the tokens read divided by that time. Raw results: [`docs/benchmarks/rtx3070-8gb-cuda13.json`](docs/benchmarks/rtx3070-8gb-cuda13.json). To measure your own machine, with the stack running: `make bench` (needs [uv](https://docs.astral.sh/uv/)).

## Troubleshooting

| Symptom | Cause and fix |
| :--- | :--- |
| `make up` waits for a long time | The model is downloading or loading. `make healthcheck` shows `loading` until it is ready. `make logs` shows the progress. |
| The UI answers 401 | The URL needs the access token. Use `make open`. |
| `bind source path does not exist` | `PROJECT_DIR` does not exist. Create it first. |
| The agent cannot write in the project | The directory is not writable by UID 1000: `setfacl -R -m u:1000:rwX <dir>`. |
| `unsatisfied condition: cuda>=13.0` | The NVIDIA driver is older than 580. Update it. |
| Port 8080 or 1919 already in use | Stop the other service, or start with another port: `DSH_PORT=9090 make up`. |
| The agent cannot reach a website | Expected: the agent has no internet access. See [Security model](#security-model). |
| `unsupported start_interval` | Docker is older than 25. Update Docker Engine and Compose. |

## Native host installation

Without Docker, the scripts in `scripts/` install the stack on the host (x86_64 only). They expect a FreeToken checkout next to this repository (`../FreeToken`).

```bash
make setup                      # system packages, Node.js, nono, uv, Python 3.12 venv, PyTorch
make build                      # compile FreeToken's native extensions
make serve                      # start the FreeToken server on 127.0.0.1:1919
./scripts/03_install_agents.sh  # install OpenCode, Pi, DSH and Hermes
./scripts/04_apply_configs.sh   # copy the agent configurations from configs/
./scripts/test_agents.sh        # smoke-test the four agents
```

`source env.sh` loads the environment variables (PATH, `HF_HOME`, CUDA, local endpoints). To run DSH under nono, see [Using the agent](#using-the-agent).

## Make targets

| Command | Description |
| :--- | :--- |
| `make up` | Start the stack (pulls the pinned images from GHCR) |
| `make open` | Open the DSH web UI with its access token |
| `make down` | Stop and remove the containers |
| `make logs` | Follow the logs of the services |
| `make ps` | Show container status |
| `make healthcheck` | Show FreeToken readiness; fails until the model is loaded |
| `make bench` | Measure performance with llama-benchy (see [Performance](#performance)) |
| `make pull` | Pull the pinned images again |
| `make dsh-secure` | Run DSH web on the host under nono, in `PROJECT_DIR` |
| `make dsh-headless-secure` | Run a headless DSH task on the host under nono, in `PROJECT_DIR` |
| `make docker-build-all` | Build both images locally |
| `make docker-publish` | Build and push the `linux/amd64` images to GHCR |
| `make setup` / `make build` / `make serve` | Native installation, build and server |
| `make clean` | Remove Python build caches |

## Versions and CI

<p align="center">
  <img src="docs/images/ci-pipeline.svg" alt="Version pipeline: upstream sync every 6 hours, build and push to GHCR, pin on main, make up pulls the pinned images" width="100%">
</p>

- `upstream-sync-release.yml` checks every 6 hours for a new FreeToken release or DSH npm version. If one changed, it creates the git tag and starts a build.
- `build-publish-ghcr.yml` builds the `freetoken` and `freetoken-dsh` images for `linux/amd64` and pushes them to GHCR. It then pins the version it built in `docker-compose.yml`, the `Makefile`, both Dockerfiles, `scripts/docker_run.sh` and the README badges. It can also be started by hand, or by pushing a `v*` or `dsh-v*` tag.
- `lint.yml` runs ShellCheck, Hadolint and `docker compose config` on every pull request and push to main.

## License and acknowledgements

- Licensed under [Apache 2.0](LICENSE).
- Built on [FreeToken](https://github.com/FlashML-org/FreeToken), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), [nono](https://nono.sh) and [llama-benchy](https://github.com/eugr/llama-benchy).

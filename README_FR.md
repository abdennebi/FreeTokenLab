# FreeTokenLab

[![CI/CD & GHCR Release](https://github.com/abdennebi/FreeTokenLab/actions/workflows/build-publish-ghcr.yml/badge.svg)](https://github.com/abdennebi/FreeTokenLab/actions/workflows/build-publish-ghcr.yml)
[![Lint](https://github.com/abdennebi/FreeTokenLab/actions/workflows/lint.yml/badge.svg)](https://github.com/abdennebi/FreeTokenLab/actions/workflows/lint.yml)
[![Landlock LSM Noyau](https://img.shields.io/badge/nono-Confinement%20Noyau%20Landlock-success.svg)](https://nono.sh)
[![Docker AMD64](https://img.shields.io/badge/Architecture-AMD64-blue.svg)](https://github.com/abdennebi/FreeTokenLab/pkgs/container/freetoken)
[![CUDA 13.0](https://img.shields.io/badge/NVIDIA-CUDA%2013.0-green.svg)](https://developer.nvidia.com/cuda-toolkit)
[![DeepSeek Harness](https://img.shields.io/badge/DSH-v0.2.2--rc.5-blueviolet.svg)](https://github.com/deepseek-ai/deepseek-harness)
[![Dependabot](https://img.shields.io/badge/Dependabot-Actif-brightgreen.svg?logo=dependabot)](https://github.com/abdennebi/FreeTokenLab/security/dependabot)
[![License](https://img.shields.io/badge/Licence-Apache%202.0-orange.svg)](LICENSE)
[![English Documentation](https://img.shields.io/badge/Lang-English-blue.svg)](README.md)

**FreeTokenLab** fait tourner un environnement de développement IA local sur du matériel grand public. Il sert le modèle Mixture-of-Experts de 35 milliards de paramètres **`RadixArk/Qwen4-35B-A3B-NVFP4`** sur un **GPU de 8 Go de VRAM** avec [FreeToken](https://github.com/FlashML-org/FreeToken), et le pilote avec l'agent de code [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness), confiné par la sandbox Landlock [nono](https://nono.sh) et Bubblewrap.

> English documentation: [README.md](README.md).

---

## Présentation

- **Une seule commande** : `make up` démarre le serveur d'inférence et l'interface web DSH à partir d'images précompilées.
- **MoE 35B sur 8 Go de VRAM** : les experts sont déchargés en RAM hôte (`--moe-strategy auto`, `--ple-backend disk`, `--embed-weights host`), avec un **contexte de 32 768 tokens**. Environ 27,8 tok/s sur une RTX 3070 8 Go.
- **Interface web DSH** sur `http://127.0.0.1:8080` : chat, explorateur de fichiers, visualiseur de diffs git et historique des sessions.
- **Images précompilées** (`linux/amd64`) publiées sur GHCR : rien à compiler localement.
- **Inférence locale** : les prompts et le code ne sont envoyés qu'au serveur FreeToken local. Les clés d'API sont des valeurs factices (`dummy-key`).

---

## Architecture

```mermaid
flowchart LR
    subgraph Hote ["Machine hôte"]
        Navigateur["Navigateur web\nhttp://127.0.0.1:8080"]
        DossierProjet["Espace de travail de l'agent\n(PROJECT_DIR, par défaut : ce dépôt)"]
        CacheHF["Cache des modèles\n(HF_CACHE_DIR, par défaut : ~/.cache/huggingface)"]
    end

    subgraph StackDocker ["Stack Docker Compose"]
        direction TB
        subgraph S1 ["Service : freetoken"]
            FT["Moteur GPU FreeToken\nport 1919 (127.0.0.1)\ncontexte 32k"]
            HC["Healthcheck\nGET /health"]
        end

        subgraph S3 ["Service : dsh-proxy"]
            PROXY["Relais socat\n127.0.0.1:8080"]
        end

        subgraph S2 ["Service : dsh (réseau interne uniquement)"]
            DSH["Interface web DeepSeek Harness\nport 8080"]
            NONO["nono\n(sandbox Landlock du système de fichiers)"]
            BWRAP["Bubblewrap\n(namespaces pour les commandes shell)"]
        end

        FT --> HC
        HC -->|depends_on: service_healthy| DSH
        DSH -->|"http://freetoken:1919/v1 (réseau agents, interne)"| FT
        PROXY -->|réseau agents| DSH
        DSH -.-> NONO
        DSH -.-> BWRAP
    end

    Navigateur -->|HTTP 8080| PROXY
    DossierProjet -->|volume /workspace/project| DSH
    CacheHF -->|volume| FT
```

---

## Modèle de sécurité

Le tableau décrit ce que la configuration par défaut applique réellement, avec ses limites.

| Niveau | Ce qu'il fait | Limites |
| :--- | :--- | :--- |
| **1. Inférence locale** | Le modèle tourne sur votre GPU et votre RAM. DSH est configuré pour n'appeler que FreeToken (`http://freetoken:1919/v1`), avec des clés factices. | Les poids du modèle sont téléchargés depuis Hugging Face au premier démarrage, par le seul service `freetoken`. |
| **2. Landlock (`nono`)** | Dans le conteneur, `dsh` est lancé par `nono run`, qui n'autorise la lecture/écriture que sur `/workspace/project` et `/home/dsh`, et la lecture seule sur `/usr/local`, en plus des chemins système que nono autorise par défaut. Le reste est refusé par le noyau. | Nécessite un noyau Linux avec Landlock (5.13+). |
| **3. Bubblewrap** | DSH exécute chaque commande shell de l'agent dans des namespaces Linux non privilégiés (`bwrap`). | Impose `seccomp:unconfined` et `apparmor:unconfined` sur le conteneur `dsh`, ce qui élargit la surface d'appels système du conteneur. |
| **4. Durcissement du conteneur** | `dsh` tourne sous un utilisateur non-root (`dsh`, UID 1000) avec `cap_drop: ALL`. Le port de FreeToken n'est publié que sur `127.0.0.1`. | `dsh` a besoin de `seccomp:unconfined` et `apparmor:unconfined` pour Landlock et Bubblewrap. |
| **5. Chaîne d'approvisionnement** | Le CI épingle les tags d'images dans `docker-compose.yml`. Dependabot vérifie chaque semaine les GitHub Actions, les images de base et les dépendances Python. ShellCheck, Hadolint et `docker compose config` tournent sur chaque pull request et chaque push sur main. | Ce sont des tags épinglés, pas des digests d'images. |

**Accès réseau.** Le conteneur `dsh` n'est relié qu'à `agents`, un réseau Docker interne (`internal: true`) partagé avec `freetoken`. L'agent joint le modèle par son nom de service, mais n'a ni accès à internet, ni résolution DNS des noms extérieurs, ni accès aux services réseau de l'hôte. L'interface web passe par `dsh-proxy`, un relais socat sans privilège et en lecture seule, qui ne publie que `127.0.0.1:8080`. Le serveur web de DSH écoute sur son adresse dans le réseau `agents` et n'accepte que les requêtes adressées à `127.0.0.1:8080`.

Un agent sans internet ne peut ni installer de paquets ni consulter de documentation en ligne. Si un projet en a besoin, ajoutez `default` aux `networks` du service `dsh` dans un `docker-compose.override.yml`.

**Espace de travail.** L'agent peut lire et modifier tout ce qui se trouve dans son espace de travail. Par défaut, c'est le dépôt FreeTokenLab lui-même. Pour travailler sur un autre projet :

```bash
PROJECT_DIR=~/mon-projet make up
```

Le répertoire doit déjà exister (sinon la stack refuse de démarrer) et être accessible en écriture à l'UID 1000, l'utilisateur `dsh` du conteneur. Si votre UID est différent, donnez-lui l'accès, par exemple avec `setfacl -R -m u:1000:rwX ~/mon-projet`.

---

## Démarrage rapide (Docker Compose)

### Prérequis
- **Linux x86_64**, noyau 5.13+ pour Landlock. ARM64 n'est pas pris en charge pour l'instant.
- **Docker Engine 25+** et **Docker Compose v2.20+** (le healthcheck utilise `start_interval`)
- Un GPU NVIDIA, avec le [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) et un pilote **>= 580** (requis par CUDA 13)

### Démarrer
```bash
git clone https://github.com/abdennebi/FreeTokenLab.git
cd FreeTokenLab
make up
```

Le premier démarrage télécharge le modèle dans le cache Hugging Face, ce qui peut prendre du temps. Ouvrez ensuite [http://127.0.0.1:8080](http://127.0.0.1:8080), ou lancez `make open`.

### Arrêter
```bash
make down
```

### Configuration
| Variable | Défaut | Rôle |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (ce dépôt) | Répertoire monté comme espace de travail de l'agent. Doit exister et être accessible en écriture à l'UID 1000. Sert aussi d'espace de travail à `make dsh-secure` et `make dsh-headless-secure` |
| `HF_CACHE_DIR` | `~/.cache/huggingface` | Cache des modèles partagé avec l'hôte |

---

## Installation native sur l'hôte

Sans Docker, les scripts de `scripts/` installent la stack directement sur l'hôte. Ils attendent un clone de FreeToken à côté de ce dépôt (`../FreeToken`).

```bash
make setup                      # paquets système, Node.js, nono, uv, venv Python 3.12, PyTorch
make build                      # compile les extensions natives de FreeToken
make serve                      # démarre le serveur FreeToken sur 127.0.0.1:1919
./scripts/03_install_agents.sh  # installe OpenCode, Pi, DSH et Hermes
./scripts/04_apply_configs.sh   # copie les configurations des agents depuis configs/
./scripts/test_agents.sh        # test rapide des quatre agents
```

`source env.sh` charge les variables d'environnement (PATH, `HF_HOME`, CUDA, endpoints locaux).

Pour lancer DSH sur l'hôte sous nono, avec un accès limité à `PROJECT_DIR` et à `~/.dsh`. Comme avec Docker Compose, `PROJECT_DIR` vaut par défaut ce dépôt et doit déjà exister :

```bash
make dsh-secure
make dsh-headless-secure PROMPT="Audite la sécurité de src/auth"
PROJECT_DIR=~/mon-projet make dsh-headless-secure PROMPT="Audite la sécurité de src/auth"
```

---

## Commandes make

| Commande | Description |
| :--- | :--- |
| `make up` | Démarre la stack (télécharge les images épinglées depuis GHCR) |
| `make down` | Arrête et supprime les conteneurs |
| `make open` | Ouvre l'interface web DSH dans le navigateur |
| `make logs` | Suit les logs des deux services |
| `make ps` | Affiche l'état des conteneurs |
| `make pull` | Retélécharge les images épinglées |
| `make healthcheck` | Affiche l'état de FreeToken (`/health` : `loading`, puis `ok` une fois le modèle chargé) |
| `make dsh-secure` | Lance DSH web sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make dsh-headless-secure` | Exécute une tâche DSH headless sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make docker-build-all` | Construit les deux images localement |
| `make docker-publish` | Construit et publie les images `linux/amd64` sur GHCR |
| `make setup` / `make build` / `make serve` | Installation native, compilation et serveur sur l'hôte |
| `make clean` | Supprime les caches de build Python |

---

## Versions et CI

- `upstream-sync-release.yml` vérifie toutes les 6 heures s'il existe une nouvelle release de FreeToken ou une nouvelle version npm de DSH, puis lance un build avec les deux versions.
- `build-publish-ghcr.yml` construit et publie les images `freetoken` et `freetoken-dsh`. Il épingle ensuite les nouvelles versions dans `docker-compose.yml`, le `Makefile`, les deux Dockerfiles, `scripts/docker_run.sh` et les badges des README.
- `lint.yml` lance ShellCheck, Hadolint et `docker compose config`.

---

## Licence et remerciements

- Distribué sous licence [Apache 2.0](LICENSE).
- Construit sur [FreeToken](https://github.com/FlashML-org/FreeToken), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness) et [nono](https://nono.sh).

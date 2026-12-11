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

**FreeTokenLab** fait tourner un agent de programmation IA local sur un GPU grand public. Il sert le modèle Mixture-of-Experts de 35 milliards de paramètres **`RadixArk/Qwen4-35B-A3B-NVFP4`** sur une carte de **8 Go de VRAM** avec [FreeToken](https://github.com/FlashML-org/FreeToken), et le pilote avec l'agent [DeepSeek Harness (`dsh`)](https://github.com/deepseek-ai/deepseek-harness). L'agent tourne sans accès à internet, dans un bac à sable Landlock ([nono](https://nono.sh)) et des namespaces Bubblewrap.

> English documentation: [README.md](README.md).

## Sommaire

- [Vue d'ensemble](#vue-densemble)
- [Architecture](#architecture)
- [Démarrage rapide](#démarrage-rapide)
- [Utiliser l'agent](#utiliser-lagent)
- [Modèle de sécurité](#modèle-de-sécurité)
- [Un modèle de 35B sur 8 Go de VRAM](#un-modèle-de-35b-sur-8-go-de-vram)
- [Performances](#performances)
- [Dépannage](#dépannage)
- [Installation native sur l'hôte](#installation-native-sur-lhôte)
- [Commandes make](#commandes-make)
- [Versions et CI](#versions-et-ci)
- [Licence et remerciements](#licence-et-remerciements)

## Vue d'ensemble

- **Une commande** : `make up` démarre le serveur d'inférence et l'interface web de DSH à partir d'images précompilées, et `make open` ouvre l'interface.
- **Un MoE de 35B sur 8 Go de VRAM** : les experts restent hors du GPU, qui exécute le reste, avec un contexte de 32 768 tokens. Environ 25 tokens/s en génération et 600 tokens/s en lecture du prompt sur une RTX 3070 ([mesures](#performances)).
- **Agent isolé** : l'agent atteint le modèle et son espace de travail, et rien d'autre : ni internet, ni les services de l'hôte, ni les fichiers hors du projet.
- **Inférence locale** : les prompts et le code ne quittent jamais la machine. Les clés d'API sont des valeurs factices locales (`dummy-key`).
- **Versions épinglées et reconstruites automatiquement** : le CI suit les versions de FreeToken et de DSH, publie des images `linux/amd64` sur GHCR et épingle leurs versions.

## Architecture

<p align="center">
  <img src="docs/images/architecture.svg" alt="Architecture de FreeTokenLab : l'hôte n'accède à la stack que par 127.0.0.1 ; dsh n'est relié qu'au réseau interne agents" width="100%">
</p>

Trois services tournent dans Docker Compose. `freetoken` sert le modèle sur le GPU ; c'est le seul service qui accède à internet, pour télécharger les poids. `dsh` exécute l'agent et son interface web sur `agents`, un réseau interne sans route vers l'extérieur. `dsh-proxy` est un relais minimal qui publie l'interface sur `127.0.0.1:8080`. `dsh` ne démarre qu'une fois le modèle chargé par `freetoken`.

## Démarrage rapide

### Prérequis

| Élément | Version |
| :--- | :--- |
| Système | Linux x86_64, noyau 5.13+ (Landlock). ARM64 n'est pas pris en charge pour l'instant. |
| GPU | NVIDIA, 8 Go de VRAM ou plus, pilote 580+ (CUDA 13). Testé sur une RTX 3070 8 Go. |
| RAM | 32 Go, la configuration testée. Les experts du MoE restent hors du GPU. |
| Docker | Docker Engine 25+, Docker Compose v2.20+ (le healthcheck utilise `start_interval`), [NVIDIA Container Toolkit](https://docs.nvidia.com/datacenter/cloud-native/container-toolkit/latest/install-guide.html) |
| Disque | Environ 10 Go pour les images et 44 Go pour les poids du modèle |

### Démarrer

```bash
git clone https://github.com/abdennebi/FreeTokenLab.git
cd FreeTokenLab
make up
make open
```

Le premier démarrage télécharge le modèle (44 Go) dans le cache Hugging Face, ce qui peut prendre du temps. `make up` rend la main une fois le modèle chargé : environ 2 minutes aux démarrages suivants.

`make open` ouvre l'interface web avec son token d'accès. Sans le token, `http://127.0.0.1:8080` répond 401. Le token est aussi affiché dans les logs : `docker logs dsh-web 2>&1 | grep 'dsh web: http'`.

### Arrêter

```bash
make down
```

### Configuration

| Variable | Défaut | Rôle |
| :--- | :--- | :--- |
| `PROJECT_DIR` | `.` (ce dépôt) | Espace de travail de l'agent. Doit exister et être accessible en écriture à l'UID 1000. Sert aussi à `make dsh-secure` et `make dsh-headless-secure`. |
| `DSH_PORT` | `8080` | Port de l'interface web sur `127.0.0.1` |
| `HF_CACHE_DIR` | `~/.cache/huggingface` | Cache des modèles partagé avec l'hôte |

Exemple : `PROJECT_DIR=~/mon-projet DSH_PORT=9090 make up`.

## Utiliser l'agent

**Interface web.** Lancez `make open`, puis donnez une tâche à l'agent dans le chat : « Liste les fichiers du projet et résume le README ». L'interface propose aussi un explorateur de fichiers, un visualiseur de diffs git et l'historique des sessions.

**En ligne de commande, dans le conteneur.** Même isolation que l'interface :

```bash
docker exec -it -w /workspace/project dsh-web \
  node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js \
  --profile headless "Liste les fichiers et résume le README"
```

**Sur l'hôte, sous nono.** Utilise le `dsh` installé par l'[installation native](#installation-native-sur-lhôte) et le serveur sur `127.0.0.1:1919`. L'agent est limité à `PROJECT_DIR` et `~/.dsh`, mais garde l'accès au réseau :

```bash
make dsh-headless-secure PROMPT="Audite la sécurité de src/auth"
PROJECT_DIR=~/mon-projet make dsh-headless-secure PROMPT="..."
make dsh-secure    # interface web sur l'hôte ; faites d'abord make down, les deux utilisent le port 8080
```

Une réponse prend de quelques secondes à quelques dizaines de secondes : le modèle raisonne avant de répondre. Suivez les services avec `make logs`.

## Modèle de sécurité

<p align="center">
  <img src="docs/images/sandbox-layers.svg" alt="Quatre couches imbriquées autour de l'agent : conteneur Docker sur un réseau interne, sandbox Landlock nono, l'agent dsh, un namespace Bubblewrap par commande shell" width="100%">
</p>

| Couche | Ce qu'elle impose | Limites |
| :--- | :--- | :--- |
| **Réseau** | `dsh` n'est relié qu'au réseau interne `agents`. Il joint `freetoken:1919`, et rien d'autre : ni internet, ni DNS extérieur, ni services de l'hôte. L'interface n'est publiée que sur `127.0.0.1`, via `dsh-proxy` (sans privilège, en lecture seule). | L'agent ne peut ni installer de paquets ni consulter de documentation en ligne (voir plus bas). |
| **Conteneur** | `dsh` tourne sous l'UID 1000 avec `cap_drop: ALL`. Le port de FreeToken n'est publié que sur `127.0.0.1`. | `dsh` a besoin de `seccomp:unconfined` et `apparmor:unconfined` pour Landlock et Bubblewrap, ce qui élargit sa surface d'appels système. |
| **Landlock (`nono`)** | `dsh` est lancé par `nono run` : lecture et écriture sur `/workspace/project` et `/home/dsh`, lecture sur `/usr/local` et les chemins système autorisés par nono. Le noyau refuse tout le reste. | Nécessite Linux 5.13+. |
| **Bubblewrap** | Chaque commande shell de l'agent tourne dans ses propres namespaces non privilégiés (`bwrap`). | S'ajoute aux limites ci-dessus, sans les remplacer. |
| **Inférence locale** | DSH n'appelle que `http://freetoken:1919/v1`, avec des clés factices. | Les poids sont téléchargés depuis Hugging Face au premier démarrage, par `freetoken` uniquement. |
| **Chaîne d'approvisionnement** | Le CI épingle les tags des images. Dependabot vérifie chaque semaine les Actions, les images de base et les dépendances Python. ShellCheck, Hadolint et `docker compose config` tournent sur chaque pull request. | Ce sont les tags qui sont épinglés, pas les digests des images. |

**Donner l'accès à internet à l'agent.** Si un projet en a besoin, ajoutez le réseau `default` à `dsh` dans un `docker-compose.override.yml` :

```yaml
services:
  dsh:
    networks:
      - agents
      - default
```

**Espace de travail.** L'agent peut lire et modifier tout `PROJECT_DIR`, qui vaut par défaut ce dépôt. Le dossier doit déjà exister (sinon la stack refuse de démarrer) et être accessible en écriture à l'UID 1000, l'utilisateur `dsh`. Si votre UID est différent, donnez-lui accès, par exemple avec `setfacl -R -m u:1000:rwX ~/mon-projet`.

## Un modèle de 35B sur 8 Go de VRAM

Qwen4-35B-A3B est un modèle Mixture-of-Experts : 35 milliards de paramètres au total, mais environ 3 milliards actifs par token. FreeToken en profite pour garder l'essentiel du modèle hors du GPU :

| Option | Effet |
| :--- | :--- |
| `--moe-strategy auto` | Choisit `offload` sur un GPU dédié : les experts restent hors du GPU et y sont amenés au fil des tokens, via un cache d'experts en VRAM. |
| `--embed-weights host` | Garde les tables d'embeddings des tokens en RAM de l'hôte verrouillée et lit leurs lignes via PCIe ; leur VRAM va au cache d'experts et au cache KV. |
| `--ple-backend disk` | Lit la table d'embeddings par couche directement dans les fichiers du checkpoint, sans la précharger en RAM. |
| `--num-tokens 32768` | Taille du cache KV : le contexte maximal, prompt et réponse compris. |
| `--max-running-requests 1`, `--cuda-graph-max-bs 1` | Une requête à la fois, le réglage qui tient dans 8 Go. |
| `--memory-ratio 0.85` | Part de la VRAM libre utilisée pour les poids, le cache d'experts et le cache KV ; le reste sert de marge. |

La limite `memlock: -1` dans `docker-compose.yml` permet à FreeToken de verrouiller de la mémoire en RAM de l'hôte, pour des transferts vers le GPU à pleine vitesse PCIe. Les poids NVFP4 sont des flottants sur 4 bits.

## Performances

Mesures sur une RTX 3070 8 Go (pilote 580.196, PCIe 3.0 x16), Intel Core i7-10700, 32 Go de RAM, avec l'image CUDA 13 et [llama-benchy](https://github.com/eugr/llama-benchy) 0.4.0. Chaque point est la moyenne de 3 essais, cache de préfixe désactivé, 128 tokens générés.

| Contexte déjà présent | Nouveau prompt | Délai avant le premier token | Lecture du prompt | Génération |
| ---: | ---: | ---: | ---: | ---: |
| 0 | 512 | 1,6 s | 315 tokens/s | 25,8 tokens/s |
| 0 | 2 048 | 3,4 s | 599 tokens/s | 26,0 tokens/s |
| 0 | 8 192 | 13,9 s | 588 tokens/s | 24,9 tokens/s |
| 4 096 | 512 | 8,4 s | 550 tokens/s | 25,2 tokens/s |
| 4 096 | 2 048 | 10,2 s | 601 tokens/s | 25,7 tokens/s |
| 4 096 | 8 192 | 20,3 s | 605 tokens/s | 24,8 tokens/s |
| 16 384 | 512 | 28,8 s | 587 tokens/s | 24,8 tokens/s |
| 16 384 | 2 048 | 30,5 s | 605 tokens/s | 25,3 tokens/s |
| 16 384 | 8 192 | 40,6 s | 605 tokens/s | 24,7 tokens/s |

- **La génération reste à environ 25 tokens/s**, d'un contexte vide jusqu'à 24 600 tokens.
- **La lecture du prompt atteint environ 600 tokens/s** à partir de 2 048 tokens. Les prompts courts sont plus lents à cause d'un coût fixe d'environ 0,8 s par requête.
- **Le délai avant le premier token croît avec ce qu'il faut lire** : 3,4 s pour 2 048 tokens, 41 s pour 24 600. Ce sont des pires cas : dans une session d'agent, le cache de préfixe, actif par défaut, évite de relire la conversation précédente.

FreeToken envoie un premier message vide dès réception de la requête, ce qui rend inutilisable la colonne de lecture du prompt de llama-benchy. Le tableau mesure donc jusqu'au premier token généré, et calcule la lecture du prompt comme le nombre de tokens lus divisé par ce délai. Résultats bruts : [`docs/benchmarks/rtx3070-8gb-cuda13.json`](docs/benchmarks/rtx3070-8gb-cuda13.json). Pour mesurer votre machine, stack démarrée : `make bench` (nécessite [uv](https://docs.astral.sh/uv/)).

## Dépannage

| Symptôme | Cause et solution |
| :--- | :--- |
| `make up` attend longtemps | Le modèle se télécharge ou se charge. `make healthcheck` affiche `loading` tant qu'il n'est pas prêt. `make logs` montre la progression. |
| L'interface répond 401 | L'URL doit contenir le token d'accès. Utilisez `make open`. |
| `bind source path does not exist` | `PROJECT_DIR` n'existe pas. Créez-le d'abord. |
| L'agent ne peut pas écrire dans le projet | Le dossier n'est pas accessible en écriture à l'UID 1000 : `setfacl -R -m u:1000:rwX <dossier>`. |
| `unsatisfied condition: cuda>=13.0` | Le pilote NVIDIA est antérieur à 580. Mettez-le à jour. |
| Port 8080 ou 1919 déjà utilisé | Arrêtez l'autre service, ou démarrez sur un autre port : `DSH_PORT=9090 make up`. |
| L'agent n'arrive pas à joindre un site web | Comportement attendu : l'agent n'a pas accès à internet. Voir [Modèle de sécurité](#modèle-de-sécurité). |
| `unsupported start_interval` | Docker est antérieur à la version 25. Mettez à jour Docker Engine et Compose. |

## Installation native sur l'hôte

Sans Docker, les scripts de `scripts/` installent la stack sur l'hôte (x86_64 uniquement). Ils attendent un clone de FreeToken à côté de ce dépôt (`../FreeToken`).

```bash
make setup                      # paquets système, Node.js, nono, uv, venv Python 3.12, PyTorch
make build                      # compile les extensions natives de FreeToken
make serve                      # démarre le serveur FreeToken sur 127.0.0.1:1919
./scripts/03_install_agents.sh  # installe OpenCode, Pi, DSH et Hermes
./scripts/04_apply_configs.sh   # copie les configurations des agents depuis configs/
./scripts/test_agents.sh        # teste rapidement les quatre agents
```

`source env.sh` charge les variables d'environnement (PATH, `HF_HOME`, CUDA, endpoints locaux). Pour lancer DSH sous nono, voir [Utiliser l'agent](#utiliser-lagent).

## Commandes make

| Commande | Description |
| :--- | :--- |
| `make up` | Démarre la stack (télécharge les images épinglées depuis GHCR) |
| `make open` | Ouvre l'interface web de DSH avec son token d'accès |
| `make down` | Arrête et supprime les conteneurs |
| `make logs` | Suit les logs des services |
| `make ps` | Affiche l'état des conteneurs |
| `make healthcheck` | Affiche l'état de FreeToken ; échoue tant que le modèle n'est pas chargé |
| `make bench` | Mesure les performances avec llama-benchy (voir [Performances](#performances)) |
| `make pull` | Retélécharge les images épinglées |
| `make dsh-secure` | Lance DSH web sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make dsh-headless-secure` | Exécute une tâche DSH headless sur l'hôte sous nono, dans `PROJECT_DIR` |
| `make docker-build-all` | Construit les deux images localement |
| `make docker-publish` | Construit et publie les images `linux/amd64` sur GHCR |
| `make setup` / `make build` / `make serve` | Installation native, compilation et serveur |
| `make clean` | Supprime les caches de compilation Python |

## Versions et CI

<p align="center">
  <img src="docs/images/ci-pipeline.svg" alt="Chaîne des versions : synchronisation amont toutes les 6 heures, build et publication sur GHCR, épinglage sur main, make up télécharge les images épinglées" width="100%">
</p>

- `upstream-sync-release.yml` vérifie toutes les 6 heures s'il existe une nouvelle release de FreeToken ou une nouvelle version npm de DSH. Si l'une a changé, il crée le tag git et lance un build.
- `build-publish-ghcr.yml` construit les images `freetoken` et `freetoken-dsh` pour `linux/amd64` et les publie sur GHCR. Il épingle ensuite la version construite dans `docker-compose.yml`, le `Makefile`, les deux Dockerfiles, `scripts/docker_run.sh` et les badges du README. Il peut aussi être lancé à la main, ou par le push d'un tag `v*` ou `dsh-v*`.
- `lint.yml` exécute ShellCheck, Hadolint et `docker compose config` sur chaque pull request et chaque push sur main.

Les diagrammes sont en anglais, communs aux deux versions de la documentation.

## Licence et remerciements

- Sous licence [Apache 2.0](LICENSE).
- Construit sur [FreeToken](https://github.com/FlashML-org/FreeToken), [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness), [nono](https://nono.sh) et [llama-benchy](https://github.com/eugr/llama-benchy).

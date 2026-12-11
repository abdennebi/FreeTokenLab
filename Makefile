# ==============================================================================
# FreeTokenLab — Makefile d'Industrialisation et d'Automatisation
# ==============================================================================

SHELL := /bin/bash
.DEFAULT_GOAL := help

# Variables
MODEL ?= RadixArk/Qwen4-35B-A3B-NVFP4
PORT ?= 1919
DSH_PORT ?= 8080
# Transmis à docker compose (port publié par dsh-proxy et adresse acceptée par dsh).
export DSH_PORT
IMAGE_NAME ?= freetoken
REGISTRY ?= ghcr.io
OWNER ?= abdennebi
TAG ?= v0.2.4
FREETOKEN_REF ?= v0.2.4
DSH_VERSION ?= 0.2.2-rc.5
# ARM64 exclu pour l'instant.
PLATFORMS ?= linux/amd64
# Cache Hugging Face (même défaut que docker-compose.yml), utilisé par make bench.
HF_CACHE ?= $(or $(HF_CACHE_DIR),$(HOME)/.cache/huggingface)
PROMPT ?= Analyse le projet et liste les points clés d'architecture
# Passé par l'environnement, sans expansion par make : guillemets, $ et accents
# graves arrivent tels quels à dsh.
override PROMPT := $(value PROMPT)
export PROMPT
# Répertoire du Makefile (chemin absolu), pour appeler les scripts d'où que l'on lance make.
ROOT_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
# Espace de travail de l'agent, comme dans docker-compose.yml (par défaut : ce dépôt).
PROJECT_DIR ?= $(ROOT_DIR)

# Couleurs pour l'affichage
CYAN  := \033[36m
GREEN := \033[32m
YELLOW:= \033[33m
RED   := \033[31m
RESET := \033[0m

.PHONY: help
help: ## Affiche l'aide et la liste des commandes disponibles
	@echo -e "$(CYAN)══════════════════════════════════════════════════════════════$(RESET)"
	@echo -e "$(GREEN)  FreeTokenLab — Commandes d'automatisation & Déploiement$(RESET)"
	@echo -e "$(CYAN)══════════════════════════════════════════════════════════════$(RESET)"
	@grep -E '^[a-zA-Z0-9_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  $(CYAN)%-25s$(RESET) %s\n", $$1, $$2}'
	@echo ""

# ==============================================================================
# 1. Déploiement "One-Click" Prêt à l'Emploi (Docker Compose)
# ==============================================================================

.PHONY: up
up: ## Lance la stack One-Click (télécharge automatiquement les images précompilées de GHCR)
	@echo -e "$(GREEN)→ Démarrage de la stack Docker Compose (FreeToken GPU + DSH Web UI)...$(RESET)"
	@docker compose up -d
	@echo -e "$(GREEN)══════════════════════════════════════════════════════════════$(RESET)"
	@echo -e "$(GREEN)  Serveur Inférence : http://127.0.0.1:$(PORT)/v1$(RESET)"
	@echo -e "$(GREEN)  DeepSeek Harness  : http://127.0.0.1:$(DSH_PORT)$(RESET)"
	@echo -e "$(GREEN)══════════════════════════════════════════════════════════════$(RESET)"

.PHONY: pull
pull: ## Télécharge les dernières images précompilées officielles depuis GHCR.io
	@echo -e "$(GREEN)→ Téléchargement des dernières images depuis GHCR.io...$(RESET)"
	@docker compose pull

.PHONY: down
down: ## Éteint proprement l'ensemble des conteneurs (docker compose down)
	@echo -e "$(YELLOW)→ Arrêt des services Docker Compose...$(RESET)"
	@docker compose down

.PHONY: open
open: ## Ouvre l'interface Web de DeepSeek Harness avec son token d'accès
	@url=$$(docker logs dsh-web 2>&1 | grep -oE 'http://[^ ]+[?]token=[A-Za-z0-9_-]+' | tail -n1); \
	[ -n "$$url" ] || { echo -e "$(RED)URL d'accès introuvable dans les logs de dsh-web. La stack tourne-t-elle ? (make up)$(RESET)" >&2; exit 1; }; \
	echo -e "$(GREEN)→ Ouverture de $$url$(RESET)"; \
	xdg-open "$$url" 2>/dev/null || sensible-browser "$$url" 2>/dev/null || open "$$url" 2>/dev/null || echo "Ouvrez $$url dans votre navigateur."

.PHONY: ps
ps: ## Affiche l'état des conteneurs Compose
	@docker compose ps

# ==============================================================================
# 2. Sécurité & Sandboxing Natif avec nono (Landlock)
# ==============================================================================

.PHONY: dsh-secure
dsh-secure: ## Lance DSH Web en natif sous nono (Landlock), dans PROJECT_DIR
	@echo -e "$(GREEN)→ Lancement de DeepSeek Harness sous confinement nono (Landlock)...$(RESET)"
	@test -d "$(PROJECT_DIR)" || { echo -e "$(RED)PROJECT_DIR introuvable : $(PROJECT_DIR)$(RESET)" >&2; exit 1; }
	@cd "$(PROJECT_DIR)" && "$(ROOT_DIR)/scripts/dsh_secure.sh" web --port $(DSH_PORT)

.PHONY: dsh-headless-secure
dsh-headless-secure: ## Exécute une tâche DSH headless sous nono dans PROJECT_DIR (ex: make dsh-headless-secure PROMPT="...")
	@echo -e "$(GREEN)→ Exécution headless sécurisée avec nono...$(RESET)"
	@test -d "$(PROJECT_DIR)" || { echo -e "$(RED)PROJECT_DIR introuvable : $(PROJECT_DIR)$(RESET)" >&2; exit 1; }
	@cd "$(PROJECT_DIR)" && "$(ROOT_DIR)/scripts/dsh_secure.sh" --profile headless "$$PROMPT"

# ==============================================================================
# 3. Construction des Images Docker
# ==============================================================================

.PHONY: docker-build-all
docker-build-all: docker-build docker-build-dsh ## Compile localement les deux images Docker (Moteur GPU + DSH Web)

.PHONY: docker-build
docker-build: ## Compile localement l'image Docker FreeToken GPU (ex: make docker-build FREETOKEN_REF=vX.Y.Z)
	@echo -e "$(GREEN)→ Compilation locale de $(REGISTRY)/$(OWNER)/$(IMAGE_NAME) (ref: $(FREETOKEN_REF))...$(RESET)"
	@docker compose build --build-arg FREETOKEN_REF=$(FREETOKEN_REF) freetoken

.PHONY: docker-build-dsh
docker-build-dsh: ## Compile localement l'image Docker DeepSeek Harness Web (ex: make docker-build-dsh DSH_VERSION=X.Y.Z)
	@echo -e "$(GREEN)→ Compilation locale de $(REGISTRY)/$(OWNER)/freetoken-dsh (version: $(DSH_VERSION))...$(RESET)"
	@docker compose build --build-arg DSH_VERSION=$(DSH_VERSION) dsh

.PHONY: docker-publish
docker-publish: ## Construit et publie les images linux/amd64 sur GHCR
	@echo -e "$(GREEN)→ Construction $(PLATFORMS) pour FreeToken et DSH...$(RESET)"
	@docker buildx build --platform $(PLATFORMS) --build-arg FREETOKEN_REF=$(FREETOKEN_REF) -t $(REGISTRY)/$(OWNER)/$(IMAGE_NAME):$(TAG) --push .
	@docker buildx build --platform $(PLATFORMS) --build-arg DSH_VERSION=$(DSH_VERSION) -t $(REGISTRY)/$(OWNER)/freetoken-dsh:$(DSH_VERSION) -f Dockerfile.dsh --push .
	@echo -e "$(GREEN)Publication terminée sur $(REGISTRY)/$(OWNER)/$(RESET)"

# ==============================================================================
# 4. Installation & Environnement Hôte Natif
# ==============================================================================

.PHONY: setup
setup: ## Installe les paquets système, Node.js, nono, uv et initialise le venv Python
	@./scripts/01_setup_host.sh

.PHONY: build
build: ## Compile les extensions C++ natives FreeToken (_pinned_tensor & _cpu_moe) sur l'hôte
	@./scripts/02_build_freetoken.sh

.PHONY: serve
serve: ## Démarre le serveur FreeToken en natif sur l'hôte
	@./scripts/start_server.sh "$(MODEL)" 127.0.0.1 "$(PORT)"

# ==============================================================================
# 5. Diagnostics & Nettoyage
# ==============================================================================

.PHONY: bench
bench: ## Mesure les performances avec llama-benchy (lecture du prompt et génération, contexte 0 à 16k)
	@command -v uvx >/dev/null || { echo -e "$(RED)uvx introuvable : installez uv (https://docs.astral.sh/uv/)$(RESET)" >&2; exit 1; }
	@tok=$$(ls -d "$(HF_CACHE)"/hub/models--RadixArk--Qwen4-35B-A3B-NVFP4/snapshots/*/tokenizer-compat 2>/dev/null | head -n1); \
	[ -n "$$tok" ] || { echo -e "$(RED)Tokenizer du modèle introuvable dans $(HF_CACHE)$(RESET)" >&2; exit 1; }; \
	uvx llama-benchy@0.4.0 --base-url http://127.0.0.1:$(PORT)/v1 --api-key dummy-key \
	  --model RadixArk/Qwen4-35B-A3B-NVFP4 --served-model-name Qwen4-35B-A3B-NVFP4 --tokenizer "$$tok" \
	  --pp 512 2048 8192 --depth 0 4096 16384 --tg 128 --runs 3 \
	  --no-cache --latency-mode none --format json --save-result bench-results.json
	@echo -e "$(GREEN)Résultats dans bench-results.json$(RESET)"

.PHONY: healthcheck
healthcheck: ## Vérifie que le modèle est chargé et que l'API FreeToken répond (échoue sinon)
	@body=$$(curl -sf http://127.0.0.1:$(PORT)/health) || { echo -e "$(RED)Le serveur ne répond pas sur le port $(PORT)$(RESET)" >&2; exit 1; }; \
	echo "$$body" | jq .; \
	echo "$$body" | jq -e '.status == "ok"' >/dev/null || { echo -e "$(YELLOW)Modèle pas encore prêt (status : $$(echo "$$body" | jq -r .status))$(RESET)" >&2; exit 1; }

.PHONY: logs
logs: ## Affiche les logs en direct des conteneurs
	@docker compose logs -f

.PHONY: clean
clean: ## Nettoie les caches de build Python et temporaires
	@echo -e "$(YELLOW)→ Nettoyage des caches...$(RESET)"
	@find . -type d -name "__pycache__" -exec rm -rf {} + 2>/dev/null || true
	@find . -type d -name "*.egg-info" -exec rm -rf {} + 2>/dev/null || true
	@rm -rf build dist .pytest_cache
	@echo -e "$(GREEN)Nettoyage terminé.$(RESET)"

#!/usr/bin/env bash
set -euo pipefail

# Adresse de l'API FreeToken. Par défaut, la boucle locale (image lancée seule
# ou en network_mode: host). docker-compose.yml la remplace par le nom du
# service sur le réseau interne : http://freetoken:1919/v1
FREETOKEN_BASE_URL="${FREETOKEN_BASE_URL:-http://127.0.0.1:1919/v1}"

# Adresse d'écoute de l'interface web. dsh web refuse 0.0.0.0 et exige une
# adresse concrète. "auto" prend l'adresse du conteneur sur son réseau, ce que
# fait docker-compose.yml ; le défaut 127.0.0.1 n'expose rien hors du conteneur.
DSH_BIND_HOST="${DSH_BIND_HOST:-127.0.0.1}"
if [ "$DSH_BIND_HOST" = "auto" ]; then
    DSH_BIND_HOST="$(hostname -i | awk '{print $1}')"
fi
# Adresse publique annoncée et acceptée par le contrôle d'origine de dsh
# (ex : http://127.0.0.1:8080/ quand un relais publie le port sur l'hôte).
DSH_PUBLIC_URL="${DSH_PUBLIC_URL:-}"
web_args=(--host "$DSH_BIND_HOST")
if [ -n "$DSH_PUBLIC_URL" ]; then
    public_authority="${DSH_PUBLIC_URL#*://}"
    public_authority="${public_authority%%/*}"
    web_args+=(--public-url "$DSH_PUBLIC_URL" --trusted-host "$public_authority")
fi

# Ensure nono state directory exists
mkdir -p /var/nono
export HOME="/home/dsh"
export DSH_HOME="/home/dsh/.dsh"
export DEEPSEEK_BASE_URL="$FREETOKEN_BASE_URL"
export DEEPSEEK_API_KEY="dummy-key"
export FREETOKEN_API_KEY="dummy-key"
export OPENAI_API_BASE="$FREETOKEN_BASE_URL"
export OPENAI_API_KEY="dummy-key"
# Les modules natifs de dsh sont chargés directement depuis /usr/local (lecture
# autorisée par nono). Sans cette variable, le chargeur les copie d'abord dans
# /tmp, et nono refuse de charger un fichier .so créé pendant la même session :
# dsh plantait au premier démarrage de chaque conteneur neuf.
export NARB_DISABLE_NATIVE_CACHE=1

# Ensure persistent .dsh directory is initialized with settings and credentials
mkdir -p /home/dsh/.dsh
if [ ! -f /home/dsh/.dsh/settings.yaml ] && [ -f /etc/dsh/settings.yaml ]; then
    cp /etc/dsh/settings.yaml /home/dsh/.dsh/settings.yaml
fi
# Le volume persistant garde settings.yaml d'un démarrage à l'autre : on aligne
# l'adresse FreeToken (port 1919) sur FREETOKEN_BASE_URL à chaque démarrage.
if [ -f /home/dsh/.dsh/settings.yaml ]; then
    sed -i -E "s#(baseURL: )https?://[^/[:space:]]+:1919/v1#\1${FREETOKEN_BASE_URL}#" /home/dsh/.dsh/settings.yaml
fi
if [ ! -f /home/dsh/.dsh/.credentials.yaml ] && [ -f /etc/dsh/.credentials.yaml ]; then
    cp /etc/dsh/.credentials.yaml /home/dsh/.dsh/.credentials.yaml
    chmod 600 /home/dsh/.dsh/.credentials.yaml
fi

# Run nono with Landlock kernel sandboxing and full workspace/home access
HOME=/var/nono exec nono run \
  --allow /workspace/project \
  --allow /home/dsh \
  --read /usr/local \
  --no-rollback-prompt \
  -- \
  env HOME=/home/dsh DSH_HOME=/home/dsh/.dsh \
      DEEPSEEK_BASE_URL="$FREETOKEN_BASE_URL" \
      DEEPSEEK_API_KEY=dummy-key \
      FREETOKEN_API_KEY=dummy-key \
      OPENAI_API_BASE="$FREETOKEN_BASE_URL" \
      OPENAI_API_KEY=dummy-key \
      NARB_DISABLE_NATIVE_CACHE=1 \
      node --expose-internals /usr/local/lib/node_modules/@deepseek-ai/dsh/lib/bin.js web "${web_args[@]}" "$@"

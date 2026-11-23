#!/bin/bash
# generate-env.sh — create .env for each agentic-designers stack (idempotent; secrets only on rig256gb).
#
# Run ON the host that runs the stacks. An existing .env is kept as is (mk()).
# Values come from the environment first, then from the host, so no secret is
# baked into this repo.
set -euo pipefail
D=${1:-$HOME/agentic-designers}
mkdir -p "$D"

# Tailnet IP of this host: the compose files publish on it so the Aside MCP shim
# can reach the farm over the tailnet (loopback-only publishes are not routable).
AD_TAILNET_IP=${AD_TAILNET_IP:-$(ifconfig | awk '/inet 100\./{split($2,a,"%"); print a[1]; exit}')}
: "${AD_TAILNET_IP:?no tailnet IP (100.x) found on this host; set AD_TAILNET_IP}"

# RIG_HOST is the address containers use to reach the LiteLLM router on this host.
RIG_HOST=${RIG_HOST:-$AD_TAILNET_IP}

# Publish address for host ports. On rig256gb, Tailscale Serve already proxies
# 2100/3112/8030/8321 from the tailnet IP to 127.0.0.1, so the VM cannot bind
# those tailnet IPs itself ("port is already allocated (in use by ssh)"). Those
# stacks therefore publish on loopback and Serve does the rest. n8n's 5680 is
# not served, so it binds the tailnet IP directly.
AD_PUBLISH_IP=${AD_PUBLISH_IP:-127.0.0.1}

# Router key for the flowise / langgraph / crewai stacks.
# Sources, in order: env -> router config -> an already-generated .env on this host.
# The real router key lives in ~/.rig/model-router/master.key. config.yaml's
# master_key is often an env reference ("os.environ/...") which is NOT a key.
ROUTER_KEY=${ROUTER_KEY:-$(tr -d '[:space:]' < "$HOME/.rig/model-router/master.key" 2>/dev/null || true)}
if [ -z "${ROUTER_KEY:-}" ]; then
  ROUTER_KEY=$(grep -m1 -E "^[[:space:]]*master_key:" "$HOME/.rig/model-router/config.yaml" 2>/dev/null \
    | sed -E 's/.*master_key:[[:space:]]*"?([^"]*)"?.*/\1/')
fi
if [ -z "${ROUTER_KEY:-}" ]; then
  for f in "$D"/flowise/.env "$D"/langgraph/.env "$D"/crewai/.env; do
    [ -f "$f" ] || continue
    v=$(grep -m1 '^ROUTER_KEY=' "$f" | cut -d= -f2-)
    [ -n "$v" ] && ROUTER_KEY="$v" && break
  done
fi
: "${ROUTER_KEY:?no router key; export ROUTER_KEY or create ~/.rig/model-router/config.yaml with a master_key}"

# Secret source. openssl is SIGKILLed on rig256gb (EDR), so python3 secrets is primary.
rand() {
  python3 -c "import secrets;print(secrets.token_hex(24))" 2>/dev/null || openssl rand -hex 24
}

mk() { # tool, body-lines...
  local tool=$1; shift
  local f="$D/$tool/.env"
  if [ -f "$f" ]; then echo "keep $f"; return; fi
  mkdir -p "$D/$tool"
  { for kv in "$@"; do echo "$kv"; done; } > "$f"
  chmod 600 "$f"
  echo "created $f"
}

# n8n: 5678 on the fleet host is taken by the native GTM n8n, so the farm uses 5680.
N8N_PASSWORD=$(rand | head -c 16)
mk n8n \
  "N8N_VERSION=3.0.1" \
  "N8N_PORT=5680" \
  "AD_TAILNET_IP=$AD_TAILNET_IP" \
  "AD_PUBLISH_IP=${N8N_PUBLISH_IP:-$AD_TAILNET_IP}" \
  "RIG_HOST=$RIG_HOST" \
  "N8N_ENCRYPTION_KEY=$(rand | head -c 16)" \
  "AD_N8N_OWNER_EMAIL=jake@rig.local" \
  "AD_N8N_OWNER_PASSWORD=$N8N_PASSWORD" \
  "AD_N8N_OWNER_FIRST=Jake" \
  "AD_N8N_OWNER_LAST=PAI"

FLOWISE_PASSWORD=$(rand | head -c 16)
mk flowise \
  "FLOWISE_VERSION=3.1.4" \
  "FLOWISE_PORT=3112" \
  "AD_TAILNET_IP=$AD_TAILNET_IP" \
  "AD_PUBLISH_IP=$AD_PUBLISH_IP" \
  "RIG_HOST=$RIG_HOST" \
  "FLOWISE_USERNAME=admin" \
  "FLOWISE_PASSWORD=$FLOWISE_PASSWORD" \
  "FLOWISE_MODE=chatflow" \
  "FLOWISE_ENC_KEY=$(rand | head -c 16)" \
  "ROUTER_KEY=$ROUTER_KEY"

TRIGGER_PG=$(rand | head -c 16)
mk trigger \
  "TRIGGER_IMAGE_TAG=v4.6.3" \
  "WEBAPP_PUBLISH_IP=$AD_PUBLISH_IP" \
  "AD_TAILNET_IP=$AD_TAILNET_IP" \
  "AD_PUBLISH_IP=$AD_PUBLISH_IP" \
  "RIG_HOST=$RIG_HOST" \
  "POSTGRES_PASSWORD=$TRIGGER_PG" \
  "POSTGRES_DB=main" \
  "REALTIME_STREAMS_DEFAULT_VERSION=v1" \
  "SESSION_SECRET=$(rand)" "MAGIC_LINK_SECRET=$(rand)" "ENCRYPTION_KEY=$(rand)" \
  "PROVIDER_SECRET=$(rand)" "COORDINATOR_SECRET=$(rand)" "MANAGED_WORKER_SECRET=$(rand)" \
  "CLICKHOUSE_PASSWORD=$(rand | head -c 12)" \
  "OBJECT_STORE_ACCESS_KEY_ID=agentic" \
  "OBJECT_STORE_SECRET_ACCESS_KEY=$(rand)" \
  "MINIO_ROOT_USER=agentic" \
  "MINIO_ROOT_PASSWORD=$TRIGGER_PG" \
  "WEBAPP_PORT=8030" \
  "NODE_MAX_OLD_SPACE_SIZE=1024" \
  "APP_ORIGIN=http://$AD_TAILNET_IP:8030" "LOGIN_ORIGIN=http://$AD_TAILNET_IP:8030" "API_ORIGIN=http://$AD_TAILNET_IP:8030" \
  "DOCKER_REGISTRY_URL=registry:5000" "DOCKER_REGISTRY_NAMESPACE=trigger" \
  "OBJECT_STORE_BASE_URL=http://minio:9000"

mk langgraph \
  "LANGGRAPH_VERSION=0.7.27" \
  "AD_TAILNET_IP=$AD_TAILNET_IP" \
  "AD_PUBLISH_IP=$AD_PUBLISH_IP" \
  "RIG_HOST=$RIG_HOST" \
  "LG_PORT=2100" \
  "STUDIO_PORT=2101" \
  "LG_PG_PASSWORD=$(rand | head -c 16)" \
  "ROUTER_KEY=$ROUTER_KEY"

mk crewai \
  "AD_TAILNET_IP=$AD_TAILNET_IP" \
  "AD_PUBLISH_IP=$AD_PUBLISH_IP" \
  "RIG_HOST=$RIG_HOST" \
  "CREW_PORT=8321" \
  "AD_CREWAI_TOKEN=$(rand)" \
  "ROUTER_KEY=$ROUTER_KEY"

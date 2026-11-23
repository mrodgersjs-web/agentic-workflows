#!/bin/bash
# deploy.sh — sync the agentic-designers stacks to rig256gb and compose them up.
#
# Engine: the Kiri daemon (docker context "kiri") by default.
#   AD_CONTEXT=kiri          -> Kiri VM (12 CPU / 48 GB). Named volumes only.
#   AD_CONTEXT=colima-offload -> Lima VM on the same host. Host binds allowed.
# Override the target host with AD_HOST (default rig256gb).
#
# Secrets stay on the host: .env files are never rsynced, they are generated on the
# target by scripts/generate-env.sh (idempotent, keeps an existing .env).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
AD_HOST="${AD_HOST:-rig256gb}"
AD_CONTEXT="${AD_CONTEXT:-kiri}"
R="ssh -o BatchMode=yes $AD_HOST"

TOOLS=("$@")
if [ ${#TOOLS[@]} -eq 0 ]; then
  TOOLS=(n8n flowise trigger langgraph crewai)
fi

echo "== sync designers/ -> $AD_HOST:~/agentic-designers/ (context: $AD_CONTEXT)"
rsync -a --exclude '.env' "$ROOT/designers/" "$AD_HOST:./agentic-designers/"

echo "== env on host"
$R "bash -s" < "$ROOT/scripts/generate-env.sh"

echo "== docker config (anonymous pulls over ssh need a no-op creds helper)"
$R 'bash -s' <<'EOS'
set -e
mkdir -p "$HOME/.rig/bin/docker-helper" "$HOME/.docker-nocreds"
HELPER="$HOME/.rig/bin/docker-helper/docker-credential-nopass"
if [ ! -x "$HELPER" ]; then
  cat > "$HELPER" <<'EOF'
#!/bin/sh
case "$1" in
  get) echo '{"ServerURL":"","Username":"","Secret":""}' ;;
  store|erase) exit 0 ;;
  list) echo "{}" ;;
  *) exit 0 ;;
esac
EOF
  chmod +x "$HELPER"
fi
printf '{"auths":{},"credsStore":"nopass"}' > "$HOME/.docker-nocreds/config.json"
ln -sfn "$HOME/.docker/contexts" "$HOME/.docker-nocreds/contexts"
EOS

for tool in "${TOOLS[@]}"; do
  echo "== $tool"
  if ! $R "PATH=\$HOME/.rig/bin/docker-helper:\$PATH DOCKER_CONFIG=\$HOME/.docker-nocreds \
      docker --context $AD_CONTEXT compose -p ad-$tool \
        -f ~/agentic-designers/$tool/docker-compose.yml \
        --env-file ~/agentic-designers/$tool/.env up -d" 2>&1 | tail -6; then
    echo "!! $tool failed to come up"
  fi
done

echo "== state"
$R "PATH=\$HOME/.rig/bin/docker-helper:\$PATH DOCKER_CONFIG=\$HOME/.docker-nocreds \
    docker --context $AD_CONTEXT ps --format '{{.Names}}\t{{.Status}}\t{{.Ports}}'" | grep -E "^ad-" || true

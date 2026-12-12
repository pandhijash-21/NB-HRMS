#!/bin/sh
# Idempotent push secret provisioning for Hostinger.
# - Generates VAPID + ntfy URL defaults once into backend/.env.production
# - NEVER rotates existing non-empty values
# - NEVER prints secret values
#
# Env:
#   ROOT              default /opt/nb-crm
#   ENV_FILE          default $ROOT/backend/.env.production
#   BACKEND_IMAGE     optional (default nb-crm-backend:latest)
#   SKIP_VAPID=1      skip VAPID generation
#   SKIP_NTFY_URLS=1  skip writing NTFY_* URL defaults
set -eu

ROOT="${ROOT:-/opt/nb-crm}"
ENV_FILE="${ENV_FILE:-$ROOT/backend/.env.production}"
BACKEND_IMAGE="${BACKEND_IMAGE:-nb-crm-backend:latest}"
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname "$0")" && pwd)

if [ ! -f "$ENV_FILE" ]; then
  echo "ensure-push-secrets: missing $ENV_FILE" >&2
  exit 1
fi

env_has() {
  key=$1
  grep -qE "^${key}=.+" "$ENV_FILE"
}

# Upsert KEY=VALUE only when missing/empty. Never echoes VALUE.
env_upsert() {
  key=$1
  val=$2
  if env_has "$key"; then
    echo "ensure-push-secrets: $key already set — keeping"
    return 0
  fi
  if grep -qE "^${key}=" "$ENV_FILE"; then
    tmp=$(mktemp)
    grep -vE "^${key}=" "$ENV_FILE" > "$tmp"
    cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
  fi
  printf '%s=%s\n' "$key" "$val" >> "$ENV_FILE"
  echo "ensure-push-secrets: $key provisioned"
}

run_node() {
  # Prefer host node, else dockerized node.
  if command -v node >/dev/null 2>&1; then
    node "$@"
  else
    docker run --rm -i node:20-alpine node "$@"
  fi
}

json_field() {
  field=$1
  # Reads JSON from stdin; writes only the field value to stdout (never logs).
  run_node -e "let d='';process.stdin.on('data',c=>d+=c);process.stdin.on('end',()=>{const j=JSON.parse(d);const v=j['$field'];if(!v)process.exit(2);process.stdout.write(String(v));})"
}

echo "ensure-push-secrets: start"

if [ "${SKIP_VAPID:-0}" != "1" ]; then
  if env_has VAPID_PUBLIC_KEY && env_has VAPID_PRIVATE_KEY; then
    echo "ensure-push-secrets: VAPID keys already set — keeping"
  else
    if [ ! -f "$SCRIPT_DIR/generate-vapid.js" ]; then
      echo "ensure-push-secrets: ERROR missing generate-vapid.js" >&2
      exit 1
    fi

    keys_json=""
    if command -v node >/dev/null 2>&1; then
      keys_json=$(node "$SCRIPT_DIR/generate-vapid.js")
    elif docker image inspect "$BACKEND_IMAGE" >/dev/null 2>&1; then
      keys_json=$(docker run --rm --entrypoint node \
        -v "$SCRIPT_DIR/generate-vapid.js:/tmp/generate-vapid.js:ro" \
        "$BACKEND_IMAGE" /tmp/generate-vapid.js)
    else
      keys_json=$(docker run --rm \
        -v "$SCRIPT_DIR/generate-vapid.js:/tmp/generate-vapid.js:ro" \
        node:20-alpine node /tmp/generate-vapid.js)
    fi

    pub=$(printf '%s' "$keys_json" | json_field publicKey)
    priv=$(printf '%s' "$keys_json" | json_field privateKey)
    if [ -z "$pub" ] || [ -z "$priv" ]; then
      echo "ensure-push-secrets: ERROR failed to parse VAPID keys" >&2
      exit 1
    fi
    env_upsert VAPID_PUBLIC_KEY "$pub"
    env_upsert VAPID_PRIVATE_KEY "$priv"
    unset keys_json pub priv
  fi
  env_upsert VAPID_SUBJECT "mailto:admin@nbsince1946.com"
fi

if [ "${SKIP_NTFY_URLS:-0}" != "1" ]; then
  # Internal docker publish URL (ntfy rejects BASE_URL with a path).
  env_upsert NTFY_BASE_URL "http://ntfy"
  # Clients use authenticated API SSE proxy — not a public ntfy URL.
  env_upsert NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy"

  # Repair: earlier deploy may have written a forbidden host-root /ntfy path
  # (https://host/ntfy). Do NOT match the API proxy URL (.../api/push/ntfy).
  # Never rotate VAPID or NTFY_TOKEN.
  if grep -qE '^NTFY_PUBLIC_URL=https?://[^/]+/ntfy/?$' "$ENV_FILE"; then
    tmp=$(mktemp)
    grep -vE '^NTFY_PUBLIC_URL=' "$ENV_FILE" > "$tmp"
    cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
    printf '%s=%s\n' NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy" >> "$ENV_FILE"
    echo "ensure-push-secrets: repaired NTFY_PUBLIC_URL (removed unsupported /ntfy path)"
  fi
  # Forbidden: URL with a path after the host. Allowed hostname-only: http://ntfy
  if grep -qE '^NTFY_BASE_URL=https?://[^/]+/.+' "$ENV_FILE"; then
    tmp=$(mktemp)
    grep -vE '^NTFY_BASE_URL=' "$ENV_FILE" > "$tmp"
    cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
    printf '%s=%s\n' NTFY_BASE_URL "http://ntfy" >> "$ENV_FILE"
    echo "ensure-push-secrets: repaired NTFY_BASE_URL (removed unsupported path)"
  fi
fi

echo "ensure-push-secrets: done"

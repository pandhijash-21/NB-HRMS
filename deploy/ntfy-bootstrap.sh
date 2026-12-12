#!/bin/sh
# Bootstrap authenticated ntfy on the VPS.
# - Creates admin user nbcrm if missing
# - Creates a long-lived access token once (stored as NTFY_TOKEN)
# - Never rotates an existing NTFY_TOKEN
# - Never prints passwords or tokens
# - Auth default is deny (anonymous publish/subscribe blocked)
#
# Prerequisites: ntfy container running (compose service name: ntfy)
set -eu

ROOT="${ROOT:-/opt/nb-crm}"
ENV_FILE="${ENV_FILE:-$ROOT/backend/.env.production}"
COMPOSE="${COMPOSE:-$ROOT/docker-compose.prod.yml}"
NTFY_USER="${NTFY_USER:-nbcrm}"

if [ ! -f "$ENV_FILE" ]; then
  echo "ntfy-bootstrap: missing $ENV_FILE" >&2
  exit 1
fi

compose() {
  docker compose -f "$COMPOSE" --env-file "$ENV_FILE" "$@"
}

env_has() {
  key=$1
  grep -qE "^${key}=.+" "$ENV_FILE"
}

env_upsert() {
  key=$1
  val=$2
  if env_has "$key"; then
    echo "ntfy-bootstrap: $key already set — keeping"
    return 0
  fi
  if grep -qE "^${key}=" "$ENV_FILE"; then
    tmp=$(mktemp)
    grep -vE "^${key}=" "$ENV_FILE" > "$tmp"
    cat "$tmp" > "$ENV_FILE"
    rm -f "$tmp"
  fi
  printf '%s=%s\n' "$key" "$val" >> "$ENV_FILE"
  echo "ntfy-bootstrap: $key provisioned"
}

env_get() {
  key=$1
  # shellcheck disable=SC2002
  cat "$ENV_FILE" | grep -E "^${key}=" | tail -n1 | cut -d= -f2-
}

echo "ntfy-bootstrap: start"

# Wait for ntfy health (container may restart once while config settles).
i=0
until compose exec -T ntfy ntfy user list >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 45 ]; then
    echo "ntfy-bootstrap: ERROR ntfy not ready" >&2
    compose logs --tail=80 ntfy || true
    exit 1
  fi
  # Surface crash-loop hints without secrets
  if [ $((i % 5)) -eq 0 ]; then
    st=$(docker inspect -f '{{.State.Status}}' nb-crm-ntfy-1 2>/dev/null || echo missing)
    echo "ntfy-bootstrap: waiting (${i}/45) status=$st"
  fi
  sleep 2
done

# Create admin user if needed (password never logged)
if compose exec -T ntfy ntfy user list 2>/dev/null | grep -qE "(^| )${NTFY_USER}( |$)"; then
  echo "ntfy-bootstrap: user present"
else
  pass=$(openssl rand -hex 24)
  if ! compose exec -T ntfy ntfy user add --role=admin --password="$pass" "$NTFY_USER" >/dev/null 2>&1; then
    # Older ntfy builds: password via stdin confirm
    printf '%s\n%s\n' "$pass" "$pass" | compose exec -T ntfy ntfy user add --role=admin "$NTFY_USER" >/dev/null 2>&1 || true
  fi
  unset pass
  echo "ntfy-bootstrap: user ensured"
fi

# Admin already has full access; keep default deny for anonymous.
# Ensure topic pattern ACL for defense in depth (ignore failures on older ntfy).
compose exec -T ntfy ntfy access "$NTFY_USER" 'nb-*' read-write >/dev/null 2>&1 || true
compose exec -T ntfy ntfy access everyone '*' deny >/dev/null 2>&1 || true

if env_has NTFY_TOKEN; then
  echo "ntfy-bootstrap: NTFY_TOKEN already set — keeping"
  # Re-install the same token into ntfy so reinstalls of the DB volume stay in sync when possible.
  existing=$(env_get NTFY_TOKEN)
  if [ -n "$existing" ]; then
    compose exec -T ntfy ntfy token add --token="$existing" "$NTFY_USER" >/dev/null 2>&1 || true
  fi
  unset existing
else
  token="tk_$(openssl rand -hex 24)"
  if ! compose exec -T ntfy ntfy token add --token="$token" "$NTFY_USER" >/dev/null 2>&1; then
    echo "ntfy-bootstrap: ERROR failed to create access token" >&2
    unset token
    exit 1
  fi
  env_upsert NTFY_TOKEN "$token"
  unset token
fi

# Ensure internal + API-proxy URLs exist (never a /ntfy sub-path on ntfy itself).
env_upsert NTFY_BASE_URL "http://ntfy"
env_upsert NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy"

# Repair forbidden sub-path URLs from the failed first attempt (do not touch tokens).
if grep -qE '^NTFY_PUBLIC_URL=.*/ntfy/?$' "$ENV_FILE"; then
  tmp=$(mktemp)
  grep -vE '^NTFY_PUBLIC_URL=' "$ENV_FILE" > "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  printf '%s=%s\n' NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy" >> "$ENV_FILE"
  echo "ntfy-bootstrap: repaired NTFY_PUBLIC_URL"
fi

echo "ntfy-bootstrap: done"

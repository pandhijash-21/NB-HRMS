#!/bin/sh
# Bootstrap authenticated ntfy on the VPS.
# - Creates admin user nbcrm if missing
# - Creates a long-lived access token once (stored as NTFY_TOKEN)
# - Never rotates an existing NTFY_TOKEN
# - Never prints passwords or tokens
# - Auth default is deny-all (anonymous publish/subscribe blocked)
#
# Notes:
# - ntfy has no `user add --password` / `token add --token` flags.
# - Non-interactive user add: NTFY_PASSWORD=... ntfy user add USER
# - Tokens: `ntfy token add USER` then parse tk_* from stdout (never logged).
# - CLI reads NTFY_AUTH_FILE from the container env (same as healthcheck).
#   Do not pass `--auth-file` after the subcommand — urfave/cli rejects it.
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

user_exists() {
  # ntfy 2.x logs to stderr; merge streams. Lines look like:
  # "user nbcrm (role: admin, tier: none)"
  compose exec -T ntfy ntfy user list 2>&1 | tr -d '\r' | grep -qiE "${NTFY_USER}"
}

echo "ntfy-bootstrap: start"

# Wait for ntfy health (same command as compose healthcheck).
i=0
until compose exec -T ntfy ntfy user list >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge 45 ]; then
    echo "ntfy-bootstrap: ERROR ntfy not ready" >&2
    compose logs --tail=80 ntfy || true
    exit 1
  fi
  if [ $((i % 5)) -eq 0 ]; then
    st=$(docker inspect -f '{{.State.Status}}' nb-crm-ntfy-1 2>/dev/null || echo missing)
    echo "ntfy-bootstrap: waiting (${i}/45) status=$st"
  fi
  sleep 2
done

# Create admin user if needed (password never logged). Fail hard if user missing after attempts.
if user_exists; then
  echo "ntfy-bootstrap: user present"
else
  pass=$(openssl rand -hex 24)
  errf=$(mktemp)
  # Preferred: NTFY_PASSWORD (supported since early ntfy 2.x). No --password flag exists.
  if compose exec -T -e NTFY_PASSWORD="$pass" ntfy \
    ntfy user add --role=admin "$NTFY_USER" >"$errf" 2>&1; then
    created=1
  elif grep -qiE 'already exists' "$errf"; then
    # Race / prior deploy left the user in place — treat as success.
    created=1
    echo "ntfy-bootstrap: user already exists"
  else
    created=0
    sed "s/${pass}/*** /g" "$errf" >&2 || true
  fi
  rm -f "$errf"
  unset pass
  if [ "$created" != 1 ]; then
    echo "ntfy-bootstrap: ERROR failed to create user ${NTFY_USER}" >&2
    exit 1
  fi
  # Re-check list; if grep still misses, continue when add reported exists.
  if user_exists; then
    echo "ntfy-bootstrap: user ready"
  else
    echo "ntfy-bootstrap: user provisioned (list parse inconclusive — continuing)"
  fi
fi

# Admin already has full access; keep default deny for anonymous.
compose exec -T ntfy ntfy access "$NTFY_USER" 'nb-*' read-write >/dev/null 2>&1 || true
compose exec -T ntfy ntfy access everyone '*' deny >/dev/null 2>&1 || true

if env_has NTFY_TOKEN; then
  echo "ntfy-bootstrap: NTFY_TOKEN already set — keeping"
  if ! compose exec -T ntfy ntfy token list "$NTFY_USER" 2>&1 | grep -qE 'tk_'; then
    echo "ntfy-bootstrap: WARNING auth DB has no tokens for ${NTFY_USER}; env token kept (no rotate)"
  fi
else
  # ntfy prints the tk_* token on stderr (log); capture both streams.
  errf=$(mktemp)
  if ! compose exec -T ntfy ntfy token add --label=nbcrm-backend "$NTFY_USER" >"$errf" 2>&1; then
    echo "ntfy-bootstrap: ERROR failed to create access token" >&2
    # Redact any tk_* before showing CLI noise.
    sed -E 's/tk_[A-Za-z0-9]+/tk_***/g' "$errf" >&2 || true
    rm -f "$errf"
    exit 1
  fi
  token=$(grep -oE 'tk_[A-Za-z0-9]+' "$errf" | head -n1 || true)
  rm -f "$errf"
  if [ -z "${token:-}" ]; then
    echo "ntfy-bootstrap: ERROR could not parse access token from ntfy output" >&2
    exit 1
  fi
  env_upsert NTFY_TOKEN "$token"
  unset token
fi

env_upsert NTFY_BASE_URL "http://ntfy"
env_upsert NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy"

# Repair only host-root /ntfy paths (not /api/push/ntfy).
if grep -qE '^NTFY_PUBLIC_URL=https?://[^/]+/ntfy/?$' "$ENV_FILE"; then
  tmp=$(mktemp)
  grep -vE '^NTFY_PUBLIC_URL=' "$ENV_FILE" > "$tmp"
  cat "$tmp" > "$ENV_FILE"
  rm -f "$tmp"
  printf '%s=%s\n' NTFY_PUBLIC_URL "https://crm.nbsince1946.com/api/push/ntfy" >> "$ENV_FILE"
  echo "ntfy-bootstrap: repaired NTFY_PUBLIC_URL"
fi

echo "ntfy-bootstrap: done"

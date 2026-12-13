#!/bin/sh
# Run on the Hostinger VPS after CI has rsynced files into /opt/nb-crm.
# Rebuilds API + web only. Never seeds. Never db-push / accept-data-loss.
#
# Env (optional):
#   DEPLOY_SHA          Git commit SHA for this release
#   PUBLIC_HEALTH_URL   default https://crm.nbsince1946.com/health
#   PUBLIC_FRONTEND_URL default https://crm.nbsince1946.com/
set -eu

ROOT=/opt/nb-crm
COMPOSE="$ROOT/docker-compose.prod.yml"
ENV_FILE="$ROOT/backend/.env.production"
SHA="${DEPLOY_SHA:-unknown}"
PUBLIC_HEALTH_URL="${PUBLIC_HEALTH_URL:-https://crm.nbsince1946.com/health}"
PUBLIC_FRONTEND_URL="${PUBLIC_FRONTEND_URL:-https://crm.nbsince1946.com/}"
# Probe path without VPN auth_request (curl from the VPS uses a hosting IP and would get 403→404).
PUBLIC_FRONTEND_HEALTH_URL="${PUBLIC_FRONTEND_HEALTH_URL:-https://crm.nbsince1946.com/frontend-health}"
BACKEND_IMAGE_REPO="nb-crm-backend"
PREV_IMAGE_FILE="$ROOT/.deploy-prev-backend-image"
CURRENT_SHA_FILE="$ROOT/.deploy-current-sha"
PREV_SHA_FILE="$ROOT/.deploy-previous-sha"
FRONTEND_PREV="$ROOT/deploy/frontend.prev"

cd "$ROOT"

if [ ! -f "$ENV_FILE" ]; then
  echo "Missing $ENV_FILE — SMTP/JWT live only on the server. Aborting."
  exit 1
fi

sed -i 's/\r$//' "$ROOT/backend/docker/entrypoint.sh" 2>/dev/null || true
chmod +x "$ROOT/backend/docker/entrypoint.sh" 2>/dev/null || true

# Ensure VPN deny page exists in the nginx docroot (volume bind can also mount it).
if [ -f "$ROOT/deploy/nginx/vpn-blocked.html" ]; then
  cp -f "$ROOT/deploy/nginx/vpn-blocked.html" "$ROOT/deploy/frontend/vpn-blocked.html"
fi

compose() {
  docker compose -f "$COMPOSE" --env-file "$ENV_FILE" "$@"
}

rollback() {
  echo "==> HEALTH FAILED — rolling back app/frontend (DB migrations are NOT reverted)"
  if [ -d "$FRONTEND_PREV" ]; then
    echo "Restoring previous frontend from deploy/frontend.prev"
    rm -rf "$ROOT/deploy/frontend"
    cp -a "$FRONTEND_PREV" "$ROOT/deploy/frontend"
  fi
  if [ -f "$ROOT/deploy/nginx/vpn-blocked.html" ]; then
    mkdir -p "$ROOT/deploy/frontend"
    cp -f "$ROOT/deploy/nginx/vpn-blocked.html" "$ROOT/deploy/frontend/vpn-blocked.html"
  fi

  if [ -f "$PREV_IMAGE_FILE" ]; then
    prev_img=$(cat "$PREV_IMAGE_FILE" 2>/dev/null || true)
    if [ -n "$prev_img" ] && docker image inspect "$prev_img" >/dev/null 2>&1; then
      echo "Restoring previous backend image: $prev_img"
      docker tag "$prev_img" "${BACKEND_IMAGE_REPO}:latest" || true
      compose up -d backend || true
    else
      echo "No usable previous backend image to restore"
    fi
  fi

  # Old backend images may lack /vpn-gate; new nginx auth_request then 500s the whole site.
  # Wait briefly for rolled-back API before deciding — avoid destroying VPN-exempt conf on a cold start.
  gate_code=000
  for _g in 1 2 3 4 5 6; do
    gate_code=$(curl -sS -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:4000/vpn-gate || echo 000)
    case "$gate_code" in
      204|403) break ;;
    esac
    sleep 2
  done
  case "$gate_code" in
    204|403) ;;
    *)
      echo "vpn-gate unavailable (HTTP $gate_code) — keeping shipped frontend.conf (visitor-scanner exemptions)"
      # Do NOT overwrite deploy/nginx/frontend.conf with a stripped server block.
      # The rsynced conf already has public /visitor-scanner + /visitor-pass locations.
      ;;
  esac

  compose up -d --force-recreate frontend || true

  echo "==> Rollback attempted. Inspect logs; DB schema left as migrate deploy applied it."
  compose logs --tail=120 backend || true
  exit 1
}

echo "==> Deploy SHA: $SHA"

# Push secrets (VAPID + ntfy URL defaults): generate once, never rotate, never log values.
sed -i 's/\r$//' "$ROOT/deploy/ensure-push-secrets.sh" 2>/dev/null || true
sed -i 's/\r$//' "$ROOT/deploy/ntfy-bootstrap.sh" 2>/dev/null || true
sed -i 's/\r$//' "$ROOT/deploy/generate-vapid.js" 2>/dev/null || true
chmod +x "$ROOT/deploy/ensure-push-secrets.sh" "$ROOT/deploy/ntfy-bootstrap.sh" 2>/dev/null || true

# Ensure logo assets exist in the Docker build context (never fail COPY / image seed).
mkdir -p "$ROOT/backend/assets" "$ROOT/backend/src/assets"
if [ ! -f "$ROOT/backend/src/assets/nb-logo.png" ]; then
  if [ -f "$ROOT/backend/assets/nb-logo.png" ]; then
    cp -f "$ROOT/backend/assets/nb-logo.png" "$ROOT/backend/src/assets/nb-logo.png"
  elif [ -f "$ROOT/deploy/frontend/nb-logo.png" ]; then
    cp -f "$ROOT/deploy/frontend/nb-logo.png" "$ROOT/backend/src/assets/nb-logo.png"
    cp -f "$ROOT/deploy/frontend/nb-logo.png" "$ROOT/backend/assets/nb-logo.png"
  else
    echo "WARNING: nb-logo.png missing — creating placeholder so Docker build can proceed"
    touch "$ROOT/backend/src/assets/.keep"
    touch "$ROOT/backend/assets/.keep"
  fi
fi
if [ -f "$ROOT/backend/src/assets/nb-logo.png" ] && [ ! -f "$ROOT/backend/assets/nb-logo.png" ]; then
  cp -f "$ROOT/backend/src/assets/nb-logo.png" "$ROOT/backend/assets/nb-logo.png"
fi
ls -la "$ROOT/backend/src/assets" "$ROOT/backend/assets" || true

# Remember currently running backend image for rollback (before rebuild)
if docker inspect --format='{{.Image}}' nb-crm-backend-1 >/dev/null 2>&1; then
  docker inspect --format='{{.Image}}' nb-crm-backend-1 > "$PREV_IMAGE_FILE"
  echo "Previous backend image id saved"
fi

echo "==> Rebuild backend + whisper, recreate frontend (postgres/redis stay up; volumes untouched)"
# Bust cache for entrypoint/migrate fixes (DEPLOY_SHA changes every release).
compose build --build-arg DEPLOY_SHA="$SHA" backend whisper
# Tag release for traceability (and keep :latest for compose)
if docker image inspect "${BACKEND_IMAGE_REPO}:latest" >/dev/null 2>&1; then
  docker tag "${BACKEND_IMAGE_REPO}:latest" "${BACKEND_IMAGE_REPO}:${SHA}" || true
fi

# Provision VAPID after backend image exists (generator can use the image). Never logs secrets.
echo "==> Ensure push secrets (idempotent)"
BACKEND_IMAGE="${BACKEND_IMAGE_REPO}:latest" ROOT="$ROOT" ENV_FILE="$ENV_FILE" \
  sh "$ROOT/deploy/ensure-push-secrets.sh"

compose up -d whisper
# Recreate so compose env (e.g. AUTH_DEFAULT_ACCESS=deny-all) is applied before bootstrap.
compose up -d --force-recreate ntfy
echo "==> Bootstrap ntfy auth (idempotent; no anonymous publish/subscribe)"
ROOT="$ROOT" ENV_FILE="$ENV_FILE" COMPOSE="$COMPOSE" \
  sh "$ROOT/deploy/ntfy-bootstrap.sh"

pg_user="${POSTGRES_USER:-hrms_user}"
pg_db="${POSTGRES_DB:-nb_crm_db}"

# Pre-migrate Postgres dump (best-effort). Kept under /opt/nb-crm/backups; never fails deploy.
echo "==> Postgres backup before migrate (pg_dump, best-effort)"
mkdir -p "$ROOT/backups"
DUMP_FILE="$ROOT/backups/pre-deploy-${SHA}-$(date -u +%Y%m%dT%H%M%SZ).sql.gz"
# Match docker-compose.prod.yml defaults (env_file may override POSTGRES_USER).
if compose exec -T postgres pg_dump -U "$pg_user" -d "$pg_db" 2>/dev/null \
  | gzip -c > "$DUMP_FILE"; then
  if [ -s "$DUMP_FILE" ]; then
    echo "Postgres dump saved: $DUMP_FILE ($(wc -c < "$DUMP_FILE") bytes)"
    # Keep last 10 dumps only
    ls -1t "$ROOT/backups"/pre-deploy-*.sql.gz 2>/dev/null | tail -n +11 | xargs -r rm -f || true
  else
    echo "WARNING: pg_dump produced empty file — removing"
    rm -f "$DUMP_FILE"
  fi
else
  echo "WARNING: pg_dump failed or postgres exec unavailable — continuing without dump"
  rm -f "$DUMP_FILE"
fi

# Clear unfinished Prisma rows that block ALL later migrations (prod P3009 on
# 20261211140000_notification_catalog_and_admin prevented business_diary deploy).
echo "==> Clear unfinished _prisma_migrations rows (P3009 blockers)"
compose exec -T postgres psql -U "$pg_user" -d "$pg_db" -v ON_ERROR_STOP=1 -c \
  "DELETE FROM _prisma_migrations WHERE finished_at IS NULL;" \
  || echo "WARNING: could not clear unfinished migrations (table may be locked)"

# Apply migrations with a one-shot container BEFORE the long-running API starts,
# so a failed migrate cannot soft-start an unhealthy schema behind /health.
echo "==> prisma migrate deploy (one-shot, before API recreate)"
compose run --rm --no-deps backend sh -c '
  set -e
  for mig in 20261211140000_notification_catalog_and_admin \
    20261211130000_device_push_endpoints_and_prefs \
    20261212120000_visitor_redesign_entry_only \
    20261212170000_business_diary; do
    npx prisma migrate resolve --rolled-back "$mig" 2>/dev/null || true
  done
  npx prisma migrate deploy
'

# Force-recreate so Traefik re-reads Host/TLS labels and backend picks up new env secrets.
# Backend entrypoint runs prisma migrate deploy again (idempotent) on start.
compose up -d --force-recreate backend
compose up -d --force-recreate frontend
compose up -d --force-recreate livekit
compose up -d minio livekit-egress
compose up -d ntfy
compose up -d adminer

echo "==> Bounce Traefik so ACME picks up new domain labels (data volumes untouched)"
docker restart traefik-traefik-1 2>/dev/null || docker restart traefik 2>/dev/null || true
sleep 8

echo "==> Wait for local API health"
i=0
max_wait=90
until curl -fsS --max-time 5 http://127.0.0.1:4000/health >/dev/null 2>&1; do
  i=$((i + 1))
  if [ "$i" -ge "$max_wait" ]; then
    echo "Local API health check timed out after $((max_wait * 2))s"
    compose logs --tail=200 backend || true
    rollback
  fi
  if [ $((i % 10)) -eq 0 ]; then
    st=$(docker inspect -f '{{.State.Status}}' nb-crm-backend-1 2>/dev/null || echo missing)
    echo "  still waiting (${i}/${max_wait}) backend status=$st"
    compose logs --tail=40 backend 2>/dev/null || true
  fi
  sleep 2
done

echo "==> Verify containers"
compose ps
for c in nb-crm-backend-1 nb-crm-frontend-1 nb-crm-postgres-1 nb-crm-redis-1; do
  st=$(docker inspect -f '{{.State.Status}}' "$c" 2>/dev/null || echo missing)
  echo "$c status=$st"
  if [ "$st" != "running" ]; then
    echo "Container $c is not running"
    rollback
  fi
done
whisper_st=$(docker inspect -f '{{.State.Status}}' nb-crm-whisper-1 2>/dev/null || echo missing)
echo "nb-crm-whisper-1 status=$whisper_st (first boot may stay starting while the model loads)"

# Health alone is not enough: entrypoint used to continue on P3009 and leave tables missing.
echo "==> Verify Business Diary + visitor redesign schema"
schema_sql="SELECT CASE WHEN to_regclass('public.business_diary_entries') IS NOT NULL
  AND to_regclass('public.business_diary_audits') IS NOT NULL
  AND EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'visitor_logs' AND column_name = 'client_name'
  ) THEN 'ok' ELSE 'missing' END;"
schema_ok=0
attempt=1
while [ "$attempt" -le 5 ]; do
  schema_state=$(compose exec -T postgres psql -U "$pg_user" -d "$pg_db" -tAc "$schema_sql" 2>/dev/null | tr -d '[:space:]' || echo missing)
  echo "  schema check attempt $attempt: $schema_state"
  if [ "$schema_state" = "ok" ]; then
    schema_ok=1
    break
  fi
  echo "  schema still missing — clear unfinished rows and re-run migrate"
  compose exec -T postgres psql -U "$pg_user" -d "$pg_db" -c \
    "DELETE FROM _prisma_migrations WHERE finished_at IS NULL;" || true
  compose exec -T backend sh -c '
    for mig in 20261211140000_notification_catalog_and_admin \
      20261212120000_visitor_redesign_entry_only 20261212170000_business_diary; do
      npx prisma migrate resolve --rolled-back "$mig" 2>/dev/null || true
    done
    npx prisma migrate deploy
  ' || true
  attempt=$((attempt + 1))
  sleep 4
done
if [ "$schema_ok" -ne 1 ]; then
  echo "ERROR: business_diary_entries / visitor redesign columns still missing after migrate"
  compose logs --tail=120 backend || true
  rollback
fi
echo "Schema OK (business_diary_entries + visitor_logs.client_name)"

echo "==> Public health: $PUBLIC_HEALTH_URL"
if ! curl -fsS -k --max-time 25 "$PUBLIC_HEALTH_URL" >/dev/null; then
  echo "Public API health failed"
  rollback
fi

echo "==> Public frontend health: $PUBLIC_FRONTEND_HEALTH_URL"
# Do not curl / — VPS egress is often flagged hosting/proxy and auth_request returns 403.
code=$(curl -sS -k --max-time 25 -o /dev/null -w '%{http_code}' "$PUBLIC_FRONTEND_HEALTH_URL" || echo 000)
case "$code" in
  200|301|302|304) echo "Frontend health HTTP $code OK" ;;
  *)
    echo "Frontend health not reachable (HTTP $code)"
    # Fallback: in-container check (bypasses Traefik; still exercises nginx).
    if compose exec -T frontend wget -q -O - http://127.0.0.1/frontend-health 2>/dev/null | grep -q ok; then
      echo "Frontend health OK via container (public probe failed with HTTP $code)"
    else
      rollback
    fi
    ;;
esac

# Promote SHA markers only after success
if [ -f "$CURRENT_SHA_FILE" ]; then
  cp "$CURRENT_SHA_FILE" "$PREV_SHA_FILE"
fi
echo "$SHA" > "$CURRENT_SHA_FILE"
echo "$SHA" > "$ROOT/deploy/frontend/deploy-sha.txt" 2>/dev/null || true

curl -fsS http://127.0.0.1:4000/health
echo

# Confirm push channels without printing secrets (configured flags only).
echo "==> Push channel status (no secrets)"
push_json=$(curl -fsS --max-time 10 http://127.0.0.1:4000/api/push/vapid-public-key || echo '')
if printf '%s' "$push_json" | grep -q '"configured":true'; then
  echo "Web Push VAPID: configured"
else
  echo "WARNING: Web Push VAPID not configured after provision"
fi
if printf '%s' "$push_json" | grep -q '"ntfy":true'; then
  echo "ntfy sender: configured"
else
  echo "WARNING: ntfy sender not configured after provision"
fi
# Anonymous ntfy publish must be denied (auth required). Probe via backend → internal ntfy.
anon_code=$(compose exec -T backend node -e "fetch('http://ntfy/nb-anon-probe',{method:'POST',headers:{Title:'x'},body:'x'}).then(r=>{console.log(r.status);process.exit(0)}).catch(()=>{console.log('000');process.exit(0)})" 2>/dev/null || echo 000)
echo "ntfy anonymous publish HTTP $anon_code (expect 401/403)"
# Confirm ntfy is NOT publicly exposed on /ntfy (sub-path unsupported; must 404/502 from Traefik/nginx).
pub_ntfy=$(curl -sS -k -o /dev/null -w '%{http_code}' --max-time 10 https://crm.nbsince1946.com/ntfy/ 2>/dev/null || echo 000)
echo "public /ntfy HTTP $pub_ntfy (expect not 200 from ntfy)"

echo "==> Wait for Let's Encrypt cert on crm.nbsince1946.com (not Traefik default)"
# LETSENCRYPT_WAIT
le_ok=0
for n in 1 2 3 4 5 6 7 8 9 10 11 12; do
  subj=$(echo | openssl s_client -connect 127.0.0.1:443 -servername crm.nbsince1946.com 2>/dev/null | openssl x509 -noout -subject 2>/dev/null || true)
  echo "  cert probe $n: $subj"
  case "$subj" in
    *nbsince1946*|*Let*Encrypt*|*R3*|*E1*|*ISRG*) le_ok=1; break ;;
  esac
  sleep 10
done
if [ "$le_ok" != "1" ]; then
  echo "WARNING: still on Traefik default / untrusted cert — check: docker logs traefik-traefik-1 --tail 80"
  docker logs traefik-traefik-1 --tail 80 2>/dev/null || true
fi
echo "==> Hostinger apply done (SHA $SHA). DB data preserved; migrate deploy only."

#!/bin/sh
set -e

echo "==> API entrypoint ($(date -Iseconds 2>/dev/null || date))"

# Client is generated in the Docker build; regenerating on every start can exceed deploy health timeouts.
if [ -f node_modules/.prisma/client/index.js ]; then
  echo "==> Prisma client present, skipping generate"
else
  echo "==> Prisma generate"
  npx prisma generate
fi

unstick_idempotent_migrations() {
  # Migrations below use idempotent SQL — safe to mark rolled-back and re-apply after deploy timeouts/failures.
  for mig in \
    20260827120000_employee_view_scope \
    20260830120000_erp_projects \
    20260831120000_erp_work_orders \
    20260901100000_meeting_chat_dm_participants \
    20260901150000_meeting_bhashini_transcript \
    20260910180000_add_user_deleted_at \
    20260910184000_add_org_deleted_at \
    20261210200000_visitor_qr_scanner_geofence_hub_profiles \
    20261210210000_permission_matrix_v2 \
    20261211130000_device_push_endpoints_and_prefs \
    20261211140000_notification_catalog_and_admin \
    20261212120000_visitor_redesign_entry_only \
    20261212170000_business_diary; do
    npx prisma migrate resolve --rolled-back "$mig" 2>/dev/null || true
  done
}

echo "==> Apply pending migrations only (no data-loss / no db push)"
unstick_idempotent_migrations

set +e
MIG_OUT=$(npx prisma migrate deploy 2>&1)
MIG_EXIT=$?
set -e
printf '%s\n' "$MIG_OUT"

if [ "$MIG_EXIT" -ne 0 ]; then
  # After a failed deploy, rollback restores an older image while newer migrations
  # remain applied in Postgres. Prisma then errors with "missing from the local
  # migrations directory" and would refuse to start — leaving the API 502.
  # ONLY that case is safe to ignore. P3009 (failed migrations) must NOT skip
  # deploy — that left production without business_diary_entries / visitor columns.
  if printf '%s\n' "$MIG_OUT" | grep -qiE 'missing from the local migrations directory'; then
    echo "==> DB migrations are ahead of this image (rollback) — continuing startup"
  else
    echo "==> migrate deploy failed — retrying unstick and deploy"
    unstick_idempotent_migrations
    set +e
    MIG_OUT2=$(npx prisma migrate deploy 2>&1)
    MIG_EXIT2=$?
    set -e
    printf '%s\n' "$MIG_OUT2"
    if [ "$MIG_EXIT2" -ne 0 ]; then
      if printf '%s\n' "$MIG_OUT2" | grep -qiE 'missing from the local migrations directory'; then
        echo "==> DB still ahead of this image — continuing startup"
      else
        echo "==> migrate deploy failed fatally (exit $MIG_EXIT2)"
        exit "$MIG_EXIT2"
      fi
    fi
  fi
fi

echo "==> Starting API ($(date -Iseconds 2>/dev/null || date))"
exec node dist/index.js

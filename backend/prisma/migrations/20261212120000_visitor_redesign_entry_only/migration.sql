-- Additive visitor redesign: entry-only self check-in, schedule codes, client name.
-- Keeps check_out_* / overstay columns for historical readability.

ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "client_name" TEXT,
  ADD COLUMN IF NOT EXISTS "code_used_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "code_sent_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "cancelled_at" TIMESTAMP(3);

CREATE INDEX IF NOT EXISTS "visitor_logs_expected_at_idx" ON "visitor_logs"("expected_at");
CREATE INDEX IF NOT EXISTS "visitor_logs_code_used_at_idx" ON "visitor_logs"("code_used_at");

-- DSA visitor type for desk + public form (lookup-driven UIs).
INSERT INTO "system_lookups" ("id", "category", "code", "label", "is_active", "sort_order", "created_at", "updated_at")
SELECT gen_random_uuid()::text, 'VISITOR_TYPE', 'DSA', 'DSA', true, 3, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
WHERE NOT EXISTS (
  SELECT 1 FROM "system_lookups"
  WHERE "category" = 'VISITOR_TYPE' AND "code" = 'DSA'
);

-- Full visitor data management for receptionists (edit / cancel / reschedule / resend).
-- system_modules has created_at only (no updated_at) — prod P3018/42703.
INSERT INTO "system_modules" (
  "id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at"
)
SELECT
  gen_random_uuid()::text,
  'DESK_MANAGE',
  'Desk › Manage Visitors',
  'Edit any visitor field, cancel/reschedule expected visits, and resend entry codes.',
  'HRMS',
  'VISITOR_DESK',
  true,
  121,
  true,
  CURRENT_TIMESTAMP
WHERE NOT EXISTS (SELECT 1 FROM "system_modules" WHERE "key" = 'DESK_MANAGE');

-- Grant DESK_MANAGE to roles that already have VISITOR_DESK or DESK_CHECKIN write.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  src."role_id",
  'DESK_MANAGE',
  true,
  true,
  COALESCE(src."can_approve", false),
  COALESCE(src."can_delete", false),
  COALESCE(src."can_export", false),
  COALESCE(src."can_assign", false),
  COALESCE(src."can_config", false),
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM (
  SELECT DISTINCT ON (rp."role_id")
    rp."role_id",
    rp."can_approve",
    rp."can_delete",
    rp."can_export",
    rp."can_assign",
    rp."can_config"
  FROM "role_permissions" rp
  WHERE rp."module_key" IN ('VISITOR_DESK', 'DESK_CHECKIN', 'DESK_PREREGISTER')
    AND rp."can_write" = true
  ORDER BY rp."role_id",
    CASE rp."module_key"
      WHEN 'VISITOR_DESK' THEN 0
      WHEN 'DESK_CHECKIN' THEN 1
      ELSE 2
    END
) src
WHERE NOT EXISTS (
  SELECT 1 FROM "role_permissions" existing
  WHERE existing."role_id" = src."role_id"
    AND existing."module_key" = 'DESK_MANAGE'
);

-- Ensure Reception role has visitor desk parent + manage if the role exists.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  m."key",
  true, true, false, false, true, false, false,
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "roles" r
CROSS JOIN (VALUES
  ('VISITOR_DESK'),
  ('DESK_CHECKIN'),
  ('DESK_PREREGISTER'),
  ('DESK_SCANNER'),
  ('DESK_SCANNER_LINK'),
  ('DESK_MANAGE'),
  ('DESK_COURIER'),
  ('DESK_EVACUATION'),
  ('DESK_MEMBERS')
) AS m("key")
WHERE lower(r."name") IN ('reception', 'receptionist')
  AND NOT EXISTS (
    SELECT 1 FROM "role_permissions" rp
    WHERE rp."role_id" = r."id" AND rp."module_key" = m."key"
  );

INSERT INTO "organization_admin_permissions" (
  "id", "organization_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  parent_oap."organization_id",
  'DESK_MANAGE',
  parent_oap."can_read",
  parent_oap."can_write",
  COALESCE(parent_oap."can_approve", false),
  COALESCE(parent_oap."can_delete", false),
  COALESCE(parent_oap."can_export", false),
  COALESCE(parent_oap."can_assign", false),
  COALESCE(parent_oap."can_config", false),
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "organization_admin_permissions" parent_oap
WHERE parent_oap."module_key" = 'VISITOR_DESK'
  AND NOT EXISTS (
    SELECT 1 FROM "organization_admin_permissions" existing
    WHERE existing."organization_id" = parent_oap."organization_id"
      AND existing."module_key" = 'DESK_MANAGE'
  );

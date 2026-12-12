-- Additive Business Diary tables + RBAC modules (CI-safe: no DROP / DELETE / TRUNCATE).

CREATE TABLE IF NOT EXISTS "business_diary_entries" (
  "id" TEXT NOT NULL,
  "serial_no" INTEGER NOT NULL,
  "office_branch" TEXT,
  "department_category" TEXT,
  "assigned_to_employee_id" INTEGER,
  "assigned_to_name" TEXT,
  "liaison_name" TEXT,
  "city" TEXT,
  "year" INTEGER,
  "company_name" TEXT,
  "contact_name" TEXT,
  "mobile_number" TEXT,
  "alternate_number" TEXT,
  "company_email" TEXT,
  "remarks" TEXT,
  "front_image_url" TEXT,
  "back_image_url" TEXT,
  "rating" TEXT,
  "visitor_log_id" TEXT,
  "source" TEXT NOT NULL DEFAULT 'MANUAL',
  "status" TEXT NOT NULL DEFAULT 'OPEN',
  "created_by_user_id" TEXT,
  "created_by_employee_id" INTEGER,
  "updated_by_user_id" TEXT,
  "shared_at" TIMESTAMP(3),
  "shared_by_user_id" TEXT,
  "deleted_at" TIMESTAMP(3),
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "business_diary_entries_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "business_diary_entries_visitor_log_id_key"
  ON "business_diary_entries"("visitor_log_id");
CREATE INDEX IF NOT EXISTS "business_diary_entries_assigned_to_employee_id_idx"
  ON "business_diary_entries"("assigned_to_employee_id");
CREATE INDEX IF NOT EXISTS "business_diary_entries_mobile_number_idx"
  ON "business_diary_entries"("mobile_number");
CREATE INDEX IF NOT EXISTS "business_diary_entries_company_name_idx"
  ON "business_diary_entries"("company_name");
CREATE INDEX IF NOT EXISTS "business_diary_entries_year_idx"
  ON "business_diary_entries"("year");
CREATE INDEX IF NOT EXISTS "business_diary_entries_city_idx"
  ON "business_diary_entries"("city");
CREATE INDEX IF NOT EXISTS "business_diary_entries_rating_idx"
  ON "business_diary_entries"("rating");
CREATE INDEX IF NOT EXISTS "business_diary_entries_office_branch_idx"
  ON "business_diary_entries"("office_branch");
CREATE INDEX IF NOT EXISTS "business_diary_entries_department_category_idx"
  ON "business_diary_entries"("department_category");
CREATE INDEX IF NOT EXISTS "business_diary_entries_deleted_at_idx"
  ON "business_diary_entries"("deleted_at");
CREATE INDEX IF NOT EXISTS "business_diary_entries_serial_no_idx"
  ON "business_diary_entries"("serial_no");

CREATE TABLE IF NOT EXISTS "business_diary_audits" (
  "id" TEXT NOT NULL,
  "entry_id" TEXT NOT NULL,
  "action" TEXT NOT NULL,
  "actor_id" TEXT,
  "actor_name" TEXT,
  "before" JSONB,
  "after" JSONB,
  "note" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "business_diary_audits_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "business_diary_audits_entry_id_idx"
  ON "business_diary_audits"("entry_id");
CREATE INDEX IF NOT EXISTS "business_diary_audits_created_at_idx"
  ON "business_diary_audits"("created_at");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'business_diary_audits_entry_id_fkey'
  ) THEN
    ALTER TABLE "business_diary_audits"
      ADD CONSTRAINT "business_diary_audits_entry_id_fkey"
      FOREIGN KEY ("entry_id") REFERENCES "business_diary_entries"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

-- RBAC modules (system_modules has created_at only — no updated_at).
INSERT INTO "system_modules" (
  "id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at"
)
SELECT gen_random_uuid()::text, v.key, v.name, v.description, 'HRMS', v.parent_key, v.is_feature, v.sort_order, true, CURRENT_TIMESTAMP
FROM (VALUES
  ('BUSINESS_DIARY', 'Business Diary', 'Parent access for Business Diary inbox, records, and Excel import/export.', NULL, false, 125),
  ('BUSINESS_DIARY_VIEW_ALL', 'Business Diary › View All', 'View every Business Diary record (Admin / Reception).', 'BUSINESS_DIARY', true, 126),
  ('BUSINESS_DIARY_MANAGE', 'Business Diary › Manage', 'Create/edit/delete any record, share visitors into the diary, and run Excel import/export.', 'BUSINESS_DIARY', true, 127)
) AS v(key, name, description, parent_key, is_feature, sort_order)
WHERE NOT EXISTS (SELECT 1 FROM "system_modules" sm WHERE sm."key" = v.key);

-- Grant parent + manage + view-all to Admin / Reception roles and roles with VISITOR_DESK write.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  m."key",
  true, true, false, true, true, true, false,
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "roles" r
CROSS JOIN (VALUES
  ('BUSINESS_DIARY'),
  ('BUSINESS_DIARY_VIEW_ALL'),
  ('BUSINESS_DIARY_MANAGE')
) AS m("key")
WHERE (
  lower(r."name") IN ('admin', 'administrator', 'super admin', 'superadmin', 'reception', 'receptionist')
  OR EXISTS (
    SELECT 1 FROM "role_permissions" rp
    WHERE rp."role_id" = r."id"
      AND rp."module_key" IN ('VISITOR_DESK', 'DESK_CHECKIN', 'DESK_MANAGE')
      AND rp."can_write" = true
  )
)
AND NOT EXISTS (
  SELECT 1 FROM "role_permissions" existing
  WHERE existing."role_id" = r."id" AND existing."module_key" = m."key"
);

-- Org-admin grants mirroring VISITOR_DESK orgs
INSERT INTO "organization_admin_permissions" (
  "id", "organization_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  parent_oap."organization_id",
  m."key",
  true, true, false, true, true, true, false,
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM (
  SELECT DISTINCT "organization_id" FROM "organization_admin_permissions"
  WHERE "module_key" IN ('VISITOR_DESK', 'DESK_MANAGE', 'BUSINESS_DIARY')
) parent_oap
CROSS JOIN (VALUES
  ('BUSINESS_DIARY'),
  ('BUSINESS_DIARY_VIEW_ALL'),
  ('BUSINESS_DIARY_MANAGE')
) AS m("key")
WHERE NOT EXISTS (
  SELECT 1 FROM "organization_admin_permissions" existing
  WHERE existing."organization_id" = parent_oap."organization_id"
    AND existing."module_key" = m."key"
);

-- Permission matrix v2: feature hierarchy, ASSIGN/CONFIG actions, user overrides.

CREATE TYPE "PermissionOverrideEffect" AS ENUM ('INHERIT', 'ALLOW', 'DENY');

ALTER TABLE "system_modules"
  ADD COLUMN IF NOT EXISTS "parent_key" TEXT,
  ADD COLUMN IF NOT EXISTS "is_feature" BOOLEAN NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS "system_modules_parent_key_sort_order_idx"
  ON "system_modules"("parent_key", "sort_order");

CREATE INDEX IF NOT EXISTS "system_modules_category_is_active_sort_order_idx"
  ON "system_modules"("category", "is_active", "sort_order");

ALTER TABLE "role_permissions"
  ADD COLUMN IF NOT EXISTS "can_assign" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "can_config" BOOLEAN NOT NULL DEFAULT false;

ALTER TABLE "organization_admin_permissions"
  ADD COLUMN IF NOT EXISTS "can_assign" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "can_config" BOOLEAN NOT NULL DEFAULT false;

CREATE TABLE IF NOT EXISTS "user_permissions" (
  "id" TEXT NOT NULL,
  "user_id" TEXT NOT NULL,
  "module_key" TEXT NOT NULL,
  "read_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "write_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "approve_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "delete_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "export_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "assign_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "config_effect" "PermissionOverrideEffect" NOT NULL DEFAULT 'INHERIT',
  "employee_view_scope" "EmployeeViewScope",
  "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_by" TEXT,

  CONSTRAINT "user_permissions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "user_permissions_user_id_module_key_key"
  ON "user_permissions"("user_id", "module_key");

CREATE INDEX IF NOT EXISTS "user_permissions_user_id_idx"
  ON "user_permissions"("user_id");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'user_permissions_user_id_fkey'
  ) THEN
    ALTER TABLE "user_permissions"
      ADD CONSTRAINT "user_permissions_user_id_fkey"
      FOREIGN KEY ("user_id") REFERENCES "users"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'user_permissions_module_key_fkey'
  ) THEN
    ALTER TABLE "user_permissions"
      ADD CONSTRAINT "user_permissions_module_key_fkey"
      FOREIGN KEY ("module_key") REFERENCES "system_modules"("key")
      ON DELETE RESTRICT ON UPDATE CASCADE;
  END IF;
END $$;

-- Catalog hierarchy + new feature modules (idempotent upsert)
INSERT INTO "system_modules" ("id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at")
VALUES
  (gen_random_uuid()::text, 'PERSONAL_INFO', 'Profile › General & Workforce', NULL, 'HRMS', NULL, false, 10, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_GENERAL', 'Profile › General', NULL, 'HRMS', 'PERSONAL_INFO', true, 11, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_PERSONAL', 'Profile › Personal', NULL, 'HRMS', 'PERSONAL_INFO', true, 12, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_ADDRESS', 'Profile › Address', NULL, 'HRMS', 'PERSONAL_INFO', true, 13, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_OTHER', 'Profile › Other', NULL, 'HRMS', 'PERSONAL_INFO', true, 14, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_FAMILY', 'Profile › Family', NULL, 'HRMS', 'PERSONAL_INFO', true, 15, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'EDUCATION', 'Profile › Academic', NULL, 'HRMS', 'PERSONAL_INFO', true, 16, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'EXPERIENCE', 'Profile › Experience', NULL, 'HRMS', 'PERSONAL_INFO', true, 17, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DOCUMENTS', 'Profile › Documents', NULL, 'HRMS', 'PERSONAL_INFO', true, 18, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'BANK_DETAILS', 'Profile › Bank', NULL, 'HRMS', 'PERSONAL_INFO', true, 19, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'SALARY', 'Profile › Salary', NULL, 'HRMS', 'PERSONAL_INFO', true, 20, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROFILE_ATTENDANCE', 'Profile › Attendance', NULL, 'HRMS', 'PERSONAL_INFO', true, 21, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'LEAVE', 'Leave Management', NULL, 'HRMS', NULL, false, 30, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'LEAVE_APPLY', 'Leave › Apply', NULL, 'HRMS', 'LEAVE', true, 31, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'LEAVE_APPROVE', 'Leave › Approve', NULL, 'HRMS', 'LEAVE', true, 32, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'LEAVE_SETTINGS', 'Leave › Settings', NULL, 'HRMS', 'LEAVE', true, 33, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'LEAVE_BALANCE_ADJUST', 'Leave › Balance Adjust', NULL, 'HRMS', 'LEAVE', true, 34, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ATTENDANCE', 'Attendance Management', NULL, 'HRMS', NULL, false, 40, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ATTENDANCE_PUNCH', 'Attendance › Punch', NULL, 'HRMS', 'ATTENDANCE', true, 41, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ATTENDANCE_ADMIN', 'Attendance › Admin', NULL, 'HRMS', 'ATTENDANCE', true, 42, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ATTENDANCE_LOCATIONS', 'Attendance › Locations', NULL, 'HRMS', 'ATTENDANCE', true, 43, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ATTENDANCE_REPORTS', 'Attendance › Reports', NULL, 'HRMS', 'ATTENDANCE', true, 44, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PAYROLL', 'Payroll Processing', NULL, 'HRMS', NULL, false, 50, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'REIMBURSEMENTS', 'Reimbursements', NULL, 'HRMS', NULL, false, 55, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'RECRUITMENT', 'Recruitment & ATS', NULL, 'HRMS', NULL, false, 60, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'REPORTS', 'Reports & Analytics', NULL, 'HRMS', NULL, false, 65, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'USER_MGMT', 'User Management', NULL, 'HRMS', NULL, false, 70, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ROLE_MGMT', 'Roles & Permission Matrix', NULL, 'HRMS', NULL, false, 75, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIELD_MGMT', 'Configurations & Lookups', NULL, 'HRMS', NULL, false, 80, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'REPOSITORY', 'Company Repository', NULL, 'HRMS', NULL, false, 85, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'GOOGLE_EARTH', 'NB Earth', NULL, 'HRMS', NULL, false, 90, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TRACKING', 'Live Tracking & Trips', NULL, 'HRMS', NULL, false, 95, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ADMIN_STORAGE', 'Storage & Document Quotas', NULL, 'HRMS', NULL, false, 100, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'AUDIT', 'Audit Logs', NULL, 'HRMS', NULL, false, 105, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'VISITOR_DESK', 'Front Desk · Visitors & Couriers', NULL, 'HRMS', NULL, false, 110, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_CHECKIN', 'Desk › Check-In', NULL, 'HRMS', 'VISITOR_DESK', true, 111, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_CHECKOUT', 'Desk › Check-Out', NULL, 'HRMS', 'VISITOR_DESK', true, 112, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_PREREGISTER', 'Desk › Pre-Register', NULL, 'HRMS', 'VISITOR_DESK', true, 113, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_SCANNER', 'Desk › Scanner', NULL, 'HRMS', 'VISITOR_DESK', true, 114, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_SCANNER_LINK', 'Desk › Scanner Link', NULL, 'HRMS', 'VISITOR_DESK', true, 115, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_BUILDINGS', 'Desk › Buildings', NULL, 'HRMS', 'VISITOR_DESK', true, 116, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_CP_TRANSFER', 'Desk › CP Transfer', NULL, 'HRMS', 'VISITOR_DESK', true, 117, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_COURIER', 'Desk › Courier', NULL, 'HRMS', 'VISITOR_DESK', true, 118, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_EVACUATION', 'Desk › Evacuation', NULL, 'HRMS', 'VISITOR_DESK', true, 119, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DESK_MEMBERS', 'Desk › Members', NULL, 'HRMS', 'VISITOR_DESK', true, 120, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROJECTS', 'Projects & Sites', NULL, 'ERP', NULL, false, 10, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROJECTS_TEAM', 'Projects › Team', NULL, 'ERP', 'PROJECTS', true, 11, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PROJECTS_SITES', 'Projects › Sites', NULL, 'ERP', 'PROJECTS', true, 12, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'WORK_ORDERS', 'Work Orders', NULL, 'ERP', NULL, false, 20, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'WORK_ORDERS_APPROVE', 'Work Orders › Approve', NULL, 'ERP', 'WORK_ORDERS', true, 21, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DPR', 'Daily Progress Reports (DPR)', NULL, 'ERP', NULL, false, 30, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DPR_SUBMIT', 'DPR › Submit', NULL, 'ERP', 'DPR', true, 31, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'DPR_APPROVE', 'DPR › Approve', NULL, 'ERP', 'DPR', true, 32, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'STORE', 'Store & Inventory', NULL, 'ERP', NULL, false, 40, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'STORE_ISSUES', 'Store › Issues', NULL, 'ERP', 'STORE', true, 41, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'STORE_RECEIPTS', 'Store › Receipts', NULL, 'ERP', 'STORE', true, 42, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'BOQ', 'Bill of Quantities (BOQ)', NULL, 'ERP', NULL, false, 50, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TENDERS', 'Tenders & Bidding', NULL, 'ERP', NULL, false, 60, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TENDERS_BID', 'Tenders › Bid', NULL, 'ERP', 'TENDERS', true, 61, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TENDER_APPLICATIONS', 'Tender Applications', NULL, 'ERP', NULL, false, 65, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CONTRACTORS', 'Vendors', NULL, 'ERP', NULL, false, 70, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PURCHASE', 'Purchase', NULL, 'ERP', NULL, false, 80, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PURCHASE_PR', 'Purchase › PR', NULL, 'ERP', 'PURCHASE', true, 81, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PURCHASE_PO', 'Purchase › PO', NULL, 'ERP', 'PURCHASE', true, 82, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PURCHASE_QUOTATION', 'Purchase › Quotation', NULL, 'ERP', 'PURCHASE', true, 83, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'PURCHASE_CONFIG', 'Purchase › Config', NULL, 'ERP', 'PURCHASE', true, 84, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ERP_CONFIGURATIONS', 'ERP Configurations', NULL, 'ERP', NULL, false, 90, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ERP_MASTER_DATA', 'ERP › Master Data', NULL, 'ERP', 'ERP_CONFIGURATIONS', true, 91, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ERP_LOOKUPS', 'ERP › Lookups', NULL, 'ERP', 'ERP_CONFIGURATIONS', true, 92, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TASKS', 'Tasks & Projects Hub', NULL, 'COLLABORATION', NULL, false, 10, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TASKS_ASSIGN', 'Tasks › Assign', NULL, 'COLLABORATION', 'TASKS', true, 11, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'TASKS_ADMIN', 'Tasks › Admin', NULL, 'COLLABORATION', 'TASKS', true, 12, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CHAT', 'Chat & Collaboration', NULL, 'COLLABORATION', NULL, false, 20, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CHAT_GROUPS', 'Chat › Groups', NULL, 'COLLABORATION', 'CHAT', true, 21, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CHAT_DIRECT', 'Chat › Direct', NULL, 'COLLABORATION', 'CHAT', true, 22, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'MEETINGS', 'Meetings & Video Calls', NULL, 'COLLABORATION', NULL, false, 30, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'MEETINGS_HOST', 'Meetings › Host', NULL, 'COLLABORATION', 'MEETINGS', true, 31, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'MEETINGS_SCHEDULE', 'Meetings › Schedule', NULL, 'COLLABORATION', 'MEETINGS', true, 32, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'ORG_TREE', 'Org Chart & Tree', NULL, 'COLLABORATION', NULL, false, 40, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'SUPPORT', 'IT Support Tickets', NULL, 'COLLABORATION', NULL, false, 50, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'SUPPORT_ASSIGN', 'Support › Assign', NULL, 'COLLABORATION', 'SUPPORT', true, 51, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'SUPPORT_ADMIN', 'Support › Admin', NULL, 'COLLABORATION', 'SUPPORT', true, 52, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM', 'Pre-Sales & Leads', NULL, 'CRM', NULL, false, 10, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_PRE_SALES', 'Pre-Sales (Nav)', NULL, 'CRM', 'CRM', true, 11, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_DASHBOARD', 'Analytics Dashboard', NULL, 'CRM', 'CRM', true, 12, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_HEADERS', 'Pipeline Stages & Headers', NULL, 'CRM', 'CRM', true, 13, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_SALES', 'Sales Management', NULL, 'CRM', 'CRM', true, 14, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_VISITOR_DESK', 'Visitor Check-In Desk', NULL, 'CRM', 'CRM', true, 15, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_POST_SALES', 'Post-Sales & Bookings', NULL, 'CRM', 'CRM', true, 16, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_SETTINGS', 'Settings & Integrations', NULL, 'CRM', 'CRM', true, 17, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_BIN', 'Recycle Bin', NULL, 'CRM', 'CRM', true, 18, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_LEAD_TRANSFER', 'Allow Transfer Leads', NULL, 'CRM', 'CRM', true, 19, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_VIEW_PHONE_NUMBERS', 'Allow See Full Phone Numbers', NULL, 'CRM', 'CRM', true, 20, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'CRM_PARTNERS', 'NB Hub Partners', NULL, 'CRM', 'CRM', true, 21, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_PRE_SALES', 'NB Capital · Pre-Sales', NULL, 'CRM', NULL, false, 30, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_DASHBOARD', 'NB Capital · Dashboard', NULL, 'CRM', NULL, false, 31, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_HEADERS', 'NB Capital · Headers', NULL, 'CRM', NULL, false, 32, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_SALES', 'NB Capital · Sales', NULL, 'CRM', NULL, false, 33, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_POST_SALES', 'NB Capital · Post-Sales', NULL, 'CRM', NULL, false, 34, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_SETTINGS', 'NB Capital · Settings', NULL, 'CRM', NULL, false, 35, true, CURRENT_TIMESTAMP),
  (gen_random_uuid()::text, 'FIN_CRM_BIN', 'NB Capital · Recycle Bin', NULL, 'CRM', NULL, false, 36, true, CURRENT_TIMESTAMP)
ON CONFLICT ("key") DO UPDATE SET
  "name" = EXCLUDED."name",
  "description" = COALESCE(EXCLUDED."description", "system_modules"."description"),
  "category" = EXCLUDED."category",
  "parent_key" = EXCLUDED."parent_key",
  "is_feature" = EXCLUDED."is_feature",
  "sort_order" = EXCLUDED."sort_order",
  "is_active" = true;

-- Backfill ASSIGN/CONFIG on existing FULL role rows (all classic flags already true).
UPDATE "role_permissions"
SET "can_assign" = true, "can_config" = true
WHERE "can_read" = true
  AND "can_write" = true
  AND "can_approve" = true
  AND "can_delete" = true
  AND "can_export" = true;

UPDATE "organization_admin_permissions"
SET "can_assign" = true, "can_config" = true
WHERE "can_read" = true
  AND "can_write" = true
  AND "can_approve" = true
  AND "can_delete" = true
  AND "can_export" = true;

-- Grant ADMIN (+ SUPERADMIN if present) full access to any missing catalog modules.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r."id",
  m."key",
  true, true, true, true, true, true, true,
  CASE WHEN m."key" = 'PERSONAL_INFO' THEN 'UNIVERSITY'::"EmployeeViewScope" ELSE 'NONE'::"EmployeeViewScope" END,
  CURRENT_TIMESTAMP
FROM "roles" r
CROSS JOIN "system_modules" m
WHERE r."name" IN ('ADMIN', 'SUPERADMIN')
  AND m."is_active" = true
  AND NOT EXISTS (
    SELECT 1 FROM "role_permissions" rp
    WHERE rp."role_id" = r."id" AND rp."module_key" = m."key"
  );

-- Seamlessly keep existing access: copy each parent module's flags onto feature
-- children that do not yet have a role_permissions row.
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  parent_rp."role_id",
  child."key",
  parent_rp."can_read",
  parent_rp."can_write",
  parent_rp."can_approve",
  parent_rp."can_delete",
  parent_rp."can_export",
  COALESCE(parent_rp."can_assign", false),
  COALESCE(parent_rp."can_config", false),
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "role_permissions" parent_rp
INNER JOIN "system_modules" child
  ON child."parent_key" = parent_rp."module_key"
 AND child."is_active" = true
WHERE NOT EXISTS (
  SELECT 1 FROM "role_permissions" existing
  WHERE existing."role_id" = parent_rp."role_id"
    AND existing."module_key" = child."key"
);

-- Same backfill for company System Admin matrices.
INSERT INTO "organization_admin_permissions" (
  "id", "organization_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  parent_op."organization_id",
  child."key",
  parent_op."can_read",
  parent_op."can_write",
  parent_op."can_approve",
  parent_op."can_delete",
  parent_op."can_export",
  COALESCE(parent_op."can_assign", false),
  COALESCE(parent_op."can_config", false),
  'NONE'::"EmployeeViewScope",
  CURRENT_TIMESTAMP
FROM "organization_admin_permissions" parent_op
INNER JOIN "system_modules" child
  ON child."parent_key" = parent_op."module_key"
 AND child."is_active" = true
WHERE NOT EXISTS (
  SELECT 1 FROM "organization_admin_permissions" existing
  WHERE existing."organization_id" = parent_op."organization_id"
    AND existing."module_key" = child."key"
);

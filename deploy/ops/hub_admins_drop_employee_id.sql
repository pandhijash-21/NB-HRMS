-- MANUAL OPS ONLY — not a Prisma migration (CI blocks DROP COLUMN / DELETE FROM).
-- Run after 20261209120000_hub_admins_employee_code when employee_code is populated
-- and the app no longer references employee_id on app2_hub_admins.
--
-- Example:
--   psql "$DATABASE_URL" -f deploy/ops/hub_admins_drop_employee_id.sql

-- Optional: remove legacy Hub admin setting keys (app2_hub_admins is source of truth).
DELETE FROM "crm_settings"
WHERE "key" IN ('hub_admin_employee_ids', 'hub_admin_employee_codes');

-- Drop legacy column once employee_code is authoritative.
ALTER TABLE "app2_hub_admins" DROP COLUMN IF EXISTS "employee_id";

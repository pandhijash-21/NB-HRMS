-- NB Hub admins: authorize by employee_code (preserve leading zeros, e.g. "035"),
-- not by employees.id (e.g. Rudra Patel id=26 vs code=035).

ALTER TABLE "app2_hub_admins" ADD COLUMN IF NOT EXISTS "employee_code" TEXT;

UPDATE "app2_hub_admins" h
SET "employee_code" = g."employee_code"
FROM "employee_general_info" g
WHERE g."employee_id" = h."employee_id"
  AND g."employee_code" IS NOT NULL
  AND TRIM(g."employee_code") <> '';

-- Rows that cannot be mapped to a code cannot authorize Hub correctly.
DELETE FROM "app2_hub_admins"
WHERE "employee_code" IS NULL OR TRIM("employee_code") = '';

ALTER TABLE "app2_hub_admins" ALTER COLUMN "employee_code" SET NOT NULL;

DROP INDEX IF EXISTS "app2_hub_admins_employee_id_key";
ALTER TABLE "app2_hub_admins" DROP COLUMN IF EXISTS "employee_id";

CREATE UNIQUE INDEX IF NOT EXISTS "app2_hub_admins_employee_code_key"
  ON "app2_hub_admins"("employee_code");

-- Mirror setting key rename; app2_hub_admins remains source of truth.
DELETE FROM "crm_settings" WHERE "key" IN ('hub_admin_employee_ids', 'hub_admin_employee_codes');

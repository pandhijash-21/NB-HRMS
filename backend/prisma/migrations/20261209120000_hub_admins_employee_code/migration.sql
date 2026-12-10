-- Additive upgrade for environments that created app2_hub_admins with employee_id
-- (pre-employee_code). No DELETE / DROP COLUMN — those are blocked by CI migration safety.
-- Optional cleanup after deploy: deploy/ops/hub_admins_drop_employee_id.sql

ALTER TABLE "app2_hub_admins" ADD COLUMN IF NOT EXISTS "employee_code" TEXT;

DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'app2_hub_admins'
      AND column_name = 'employee_id'
  ) THEN
    UPDATE "app2_hub_admins" h
    SET "employee_code" = g."employee_code"
    FROM "employee_general_info" g
    WHERE g."employee_id" = h."employee_id"
      AND (h."employee_code" IS NULL OR TRIM(h."employee_code") = '')
      AND g."employee_code" IS NOT NULL
      AND TRIM(g."employee_code") <> '';

    -- Keep unmapped rows usable without DELETE FROM (CI-safe).
    UPDATE "app2_hub_admins"
    SET "employee_code" = 'LEGACY-' || "employee_id"::text
    WHERE "employee_code" IS NULL OR TRIM("employee_code") = '';
  END IF;
END $$;

-- Only enforce NOT NULL when every row is mapped (fresh employee_code table already is).
DO $$
BEGIN
  IF EXISTS (
    SELECT 1
    FROM information_schema.columns
    WHERE table_schema = 'public'
      AND table_name = 'app2_hub_admins'
      AND column_name = 'employee_code'
  ) AND NOT EXISTS (
    SELECT 1 FROM "app2_hub_admins"
    WHERE "employee_code" IS NULL OR TRIM("employee_code") = ''
  ) THEN
    ALTER TABLE "app2_hub_admins" ALTER COLUMN "employee_code" SET NOT NULL;
  END IF;
END $$;

DROP INDEX IF EXISTS "app2_hub_admins_employee_id_key";

CREATE UNIQUE INDEX IF NOT EXISTS "app2_hub_admins_employee_code_key"
  ON "app2_hub_admins"("employee_code");

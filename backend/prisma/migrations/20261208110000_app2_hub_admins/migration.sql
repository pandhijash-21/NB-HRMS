-- Shared table: CRM selects which employees are NB Hub admins.
-- Historical: originally keyed by employees.id. Later migration switches to employee_code.
-- Do NOT use this table's UUID "id" for login / isHubAdmin checks.
CREATE TABLE IF NOT EXISTS "app2_hub_admins" (
  "id"            TEXT PRIMARY KEY,
  "employee_id"   INTEGER NOT NULL,
  "user_id"       TEXT,
  "email"         TEXT NOT NULL,
  "full_name"     TEXT,
  "username"      TEXT,
  "is_active"     BOOLEAN NOT NULL DEFAULT TRUE,
  "granted_by"    TEXT,
  "created_at"    TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at"    TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE UNIQUE INDEX IF NOT EXISTS "app2_hub_admins_employee_id_key"
  ON "app2_hub_admins"("employee_id");

CREATE INDEX IF NOT EXISTS "app2_hub_admins_email_idx"
  ON "app2_hub_admins"(lower("email"));

CREATE INDEX IF NOT EXISTS "app2_hub_admins_is_active_idx"
  ON "app2_hub_admins"("is_active");

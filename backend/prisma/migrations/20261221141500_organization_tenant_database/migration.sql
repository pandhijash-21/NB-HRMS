-- Additive migration: per-tenant isolated PostgreSQL database metadata on organizations.
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "database_name" TEXT;
ALTER TABLE "organizations" ADD COLUMN IF NOT EXISTS "database_url" TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS "organizations_database_name_key" ON "organizations"("database_name");

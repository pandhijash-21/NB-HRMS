-- MANUAL OPS ONLY — not a Prisma migration (CI blocks DROP TABLE in prisma/migrations).
-- Safe to run on nb_crm_db: NB Hub and NB-HRMS use core `users` / `employees`,
-- `app2_onboarding`, and `app2_hub_admins`; `app2_users` is unused.
--
-- Example:
--   psql "$DATABASE_URL" -f deploy/ops/drop_app2_users.sql

DROP TABLE IF EXISTS "app2_users";

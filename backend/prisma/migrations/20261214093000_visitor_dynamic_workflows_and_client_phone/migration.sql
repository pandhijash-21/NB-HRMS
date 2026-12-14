-- Dynamic visitor type workflows & optional client phone for CP+customer check-ins

ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "client_phone" TEXT;

ALTER TABLE "visitor_desk_configs"
  ADD COLUMN IF NOT EXISTS "visitor_workflows" JSONB;

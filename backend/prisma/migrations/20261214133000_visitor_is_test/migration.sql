-- Mark visitor entries as test so they remain readable but are excluded from exports & stats
ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "is_test" BOOLEAN NOT NULL DEFAULT false;

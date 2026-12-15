ALTER TABLE "crm_follow_ups"
  ADD COLUMN IF NOT EXISTS "remind_before_minutes" INTEGER DEFAULT 10,
  ADD COLUMN IF NOT EXISTS "reminded_at" TIMESTAMP(3);

CREATE INDEX IF NOT EXISTS "crm_follow_ups_status_reminded_at_idx"
  ON "crm_follow_ups"("status", "reminded_at");

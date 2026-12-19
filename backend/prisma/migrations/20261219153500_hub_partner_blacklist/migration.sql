ALTER TABLE "hub_partner_assignments"
  ADD COLUMN IF NOT EXISTS "is_blacklisted" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "blacklist_reason" TEXT,
  ADD COLUMN IF NOT EXISTS "blacklisted_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "blacklisted_by" TEXT;

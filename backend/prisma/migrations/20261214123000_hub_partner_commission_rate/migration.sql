-- Per-partner fixed commission rate & notes on hub_partner_assignments
ALTER TABLE "hub_partner_assignments"
  ADD COLUMN IF NOT EXISTS "commission_rate" DECIMAL(6, 2),
  ADD COLUMN IF NOT EXISTS "commission_notes" TEXT;

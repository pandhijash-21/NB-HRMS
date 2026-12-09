-- Warranty period on vendor quotations (months). Additive only.
ALTER TABLE "erp_purchase_quotations"
  ADD COLUMN IF NOT EXISTS "warranty_months" INTEGER;

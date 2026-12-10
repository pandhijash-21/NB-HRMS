-- Global default for first PR/PO sequence per project+FY (1 = 0001 on renewal if unchanged).
ALTER TABLE "erp_purchase_settings"
  ADD COLUMN IF NOT EXISTS "doc_sequence_start" INTEGER NOT NULL DEFAULT 1;

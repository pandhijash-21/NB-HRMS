-- Per-project PR/PO sequence start (independent of global purchase settings default).
ALTER TABLE "erp_projects"
  ADD COLUMN IF NOT EXISTS "doc_sequence_start" INTEGER NOT NULL DEFAULT 1;

-- One-time seed from global default so existing projects keep current numbering behaviour.
UPDATE "erp_projects" p
SET "doc_sequence_start" = COALESCE(
  (SELECT s."doc_sequence_start" FROM "erp_purchase_settings" s ORDER BY s."created_at" ASC LIMIT 1),
  1
);

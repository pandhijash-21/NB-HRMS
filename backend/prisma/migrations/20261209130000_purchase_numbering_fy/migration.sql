-- Project short code for PR/PO numbers (e.g. NBLT)
ALTER TABLE "erp_projects" ADD COLUMN IF NOT EXISTS "purchase_code" TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS "erp_projects_purchase_code_key"
  ON "erp_projects"("purchase_code")
  WHERE "purchase_code" IS NOT NULL;

-- Purchase FY / document number reset (default Indian FY: 1 April)
ALTER TABLE "erp_purchase_settings"
  ADD COLUMN IF NOT EXISTS "fy_start_month" INTEGER NOT NULL DEFAULT 4;
ALTER TABLE "erp_purchase_settings"
  ADD COLUMN IF NOT EXISTS "fy_start_day" INTEGER NOT NULL DEFAULT 1;

-- Per-project / per-FY sequence for PR numbers (PO inherits PR number with /PO/)
CREATE TABLE IF NOT EXISTS "erp_purchase_doc_sequences" (
  "id"              TEXT PRIMARY KEY,
  "project_id"      TEXT NOT NULL,
  "fy_start_year"   INTEGER NOT NULL,
  "last_sequence"   INTEGER NOT NULL DEFAULT 0,
  "updated_at"      TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "erp_purchase_doc_sequences_project_id_fkey"
    FOREIGN KEY ("project_id") REFERENCES "erp_projects"("id") ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE UNIQUE INDEX IF NOT EXISTS "erp_purchase_doc_sequences_project_fy_key"
  ON "erp_purchase_doc_sequences"("project_id", "fy_start_year");

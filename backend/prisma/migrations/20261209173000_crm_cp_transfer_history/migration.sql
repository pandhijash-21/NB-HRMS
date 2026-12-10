-- AlterTable
ALTER TABLE "crm_leads"
  ADD COLUMN IF NOT EXISTS "hub_partner_id" TEXT;

CREATE INDEX IF NOT EXISTS "crm_leads_hub_partner_id_idx" ON "crm_leads"("hub_partner_id");

-- CreateTable
CREATE TABLE IF NOT EXISTS "crm_cp_transfer_histories" (
  "id" TEXT NOT NULL,
  "lead_id" TEXT NOT NULL,
  "from_cp_id" TEXT,
  "from_cp_name" TEXT,
  "to_cp_id" TEXT NOT NULL,
  "to_cp_name" TEXT NOT NULL,
  "transferred_by_id" TEXT,
  "transferred_by_name" TEXT,
  "source" TEXT NOT NULL DEFAULT 'VISITOR_DESK',
  "remarks" TEXT,
  "transferred_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "crm_cp_transfer_histories_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "crm_cp_transfer_histories_lead_id_idx" ON "crm_cp_transfer_histories"("lead_id");
CREATE INDEX IF NOT EXISTS "crm_cp_transfer_histories_from_cp_id_idx" ON "crm_cp_transfer_histories"("from_cp_id");
CREATE INDEX IF NOT EXISTS "crm_cp_transfer_histories_to_cp_id_idx" ON "crm_cp_transfer_histories"("to_cp_id");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'crm_cp_transfer_histories_lead_id_fkey'
  ) THEN
    ALTER TABLE "crm_cp_transfer_histories"
      ADD CONSTRAINT "crm_cp_transfer_histories_lead_id_fkey"
      FOREIGN KEY ("lead_id") REFERENCES "crm_leads"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

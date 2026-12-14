-- Employee fixed sales commission rates + Deal Commission approval workflow

CREATE TABLE IF NOT EXISTS "employee_sales_commissions" (
  "id" TEXT NOT NULL,
  "employee_id" INTEGER NOT NULL,
  "commission_rate" DECIMAL(6, 2) NOT NULL,
  "notes" TEXT,
  "updated_by_id" TEXT,
  "updated_by_name" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "employee_sales_commissions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "employee_sales_commissions_employee_id_key" ON "employee_sales_commissions"("employee_id");

CREATE TABLE IF NOT EXISTS "deal_commissions" (
  "id" TEXT NOT NULL,
  "lead_id" TEXT NOT NULL,
  "lead_name" TEXT,
  "lead_phone" TEXT,
  "beneficiary_type" TEXT NOT NULL,
  "hub_partner_id" TEXT,
  "partner_name" TEXT,
  "employee_id" INTEGER,
  "employee_name" TEXT,
  "deal_amount" DECIMAL(14, 2) NOT NULL DEFAULT 0,
  "commission_rate" DECIMAL(6, 2) NOT NULL DEFAULT 0,
  "commission_amount" DECIMAL(14, 2) NOT NULL DEFAULT 0,
  "status" TEXT NOT NULL DEFAULT 'PENDING',
  "approved_by_id" TEXT,
  "approved_by_name" TEXT,
  "approved_at" TIMESTAMP(3),
  "rejection_reason" TEXT,
  "remarks" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "deal_commissions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "deal_commissions_lead_id_beneficiary_type_key" ON "deal_commissions"("lead_id", "beneficiary_type");
CREATE INDEX IF NOT EXISTS "deal_commissions_beneficiary_type_status_idx" ON "deal_commissions"("beneficiary_type", "status");
CREATE INDEX IF NOT EXISTS "deal_commissions_employee_id_idx" ON "deal_commissions"("employee_id");
CREATE INDEX IF NOT EXISTS "deal_commissions_hub_partner_id_idx" ON "deal_commissions"("hub_partner_id");

-- Permission Matrix feature for approving salesperson/other commissions (disabled by default for non-HR/SystemAdmin)
INSERT INTO "system_modules" (
  "id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at"
)
SELECT
  gen_random_uuid()::text,
  'CRM_COMMISSION_APPROVE',
  'Approve Sales Commissions',
  'Optional override allowing non-HR/non-SystemAdmin roles to approve assigned salesperson deal commissions (disabled by default).',
  'CRM',
  'CRM',
  true,
  22,
  true,
  CURRENT_TIMESTAMP
WHERE NOT EXISTS (SELECT 1 FROM "system_modules" WHERE "key" = 'CRM_COMMISSION_APPROVE');

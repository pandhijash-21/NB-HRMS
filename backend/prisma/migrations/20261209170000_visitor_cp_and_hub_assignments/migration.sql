-- AlterTable
ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "assigned_to_employee_id" INTEGER,
  ADD COLUMN IF NOT EXISTS "assigned_to_name" TEXT,
  ADD COLUMN IF NOT EXISTS "currently_handled_by_id" INTEGER,
  ADD COLUMN IF NOT EXISTS "currently_handled_by_name" TEXT,
  ADD COLUMN IF NOT EXISTS "hub_partner_id" TEXT,
  ADD COLUMN IF NOT EXISTS "is_new_cp" BOOLEAN NOT NULL DEFAULT false;

-- CreateTable
CREATE TABLE IF NOT EXISTS "hub_partner_assignments" (
  "id" TEXT NOT NULL,
  "hub_partner_id" TEXT,
  "email" TEXT,
  "phone" TEXT,
  "company_or_firm_name" TEXT,
  "contact_person_name" TEXT,
  "assigned_to_employee_id" INTEGER,
  "assigned_to_name" TEXT,
  "onboarded_by_employee_id" INTEGER,
  "onboarded_by_name" TEXT,
  "is_new_cp" BOOLEAN NOT NULL DEFAULT false,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "hub_partner_assignments_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "hub_partner_assignments_hub_partner_id_key" ON "hub_partner_assignments"("hub_partner_id");
CREATE INDEX IF NOT EXISTS "hub_partner_assignments_phone_idx" ON "hub_partner_assignments"("phone");
CREATE INDEX IF NOT EXISTS "hub_partner_assignments_email_idx" ON "hub_partner_assignments"("email");
CREATE INDEX IF NOT EXISTS "hub_partner_assignments_assigned_to_employee_id_idx" ON "hub_partner_assignments"("assigned_to_employee_id");

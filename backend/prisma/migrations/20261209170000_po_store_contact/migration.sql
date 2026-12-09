-- Store / site contact person printed on Purchase Orders (set when selecting CS winner).
ALTER TABLE "erp_purchase_orders"
  ADD COLUMN IF NOT EXISTS "store_contact_name" TEXT;
ALTER TABLE "erp_purchase_orders"
  ADD COLUMN IF NOT EXISTS "store_contact_phone" TEXT;
ALTER TABLE "erp_purchase_orders"
  ADD COLUMN IF NOT EXISTS "store_contact_employee_id" INTEGER;

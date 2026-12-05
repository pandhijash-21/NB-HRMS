-- Per-PO Delivery/Shipping and Billing addresses (editable before print)
ALTER TABLE "erp_purchase_orders"
  ADD COLUMN IF NOT EXISTS "shipping_address" TEXT,
  ADD COLUMN IF NOT EXISTS "billing_address" TEXT;

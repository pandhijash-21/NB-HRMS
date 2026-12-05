-- Freight may be included in GST taxable base when exclusive freight is charged.
ALTER TABLE "erp_purchase_quotations"
ADD COLUMN IF NOT EXISTS "freight_gst_applicable" BOOLEAN NOT NULL DEFAULT false;

-- Keep the original uploaded PO file bytes so download returns the same file.
ALTER TABLE "erp_uploaded_purchase_orders"
  ADD COLUMN IF NOT EXISTS "file_bytes" BYTEA;

-- Post-approval remarks shown to vendors (separate from PR/internal line remark).
ALTER TABLE "erp_purchase_request_lines"
ADD COLUMN IF NOT EXISTS "vendor_remark" TEXT;

-- Historical Excel/PDF purchase orders uploaded into the PO register.
CREATE TABLE IF NOT EXISTS "erp_uploaded_purchase_orders" (
    "id" TEXT NOT NULL,
    "po_number" TEXT,
    "vendor_name" TEXT,
    "order_date" DATE,
    "file_name" TEXT NOT NULL,
    "file_url" TEXT NOT NULL,
    "mime_type" TEXT,
    "remarks" TEXT,
    "uploaded_by" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "erp_uploaded_purchase_orders_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "erp_uploaded_purchase_orders_order_date_idx"
  ON "erp_uploaded_purchase_orders"("order_date");

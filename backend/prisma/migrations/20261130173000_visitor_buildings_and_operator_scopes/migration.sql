-- Additive migration: Visitor buildings & operator desk scopes

CREATE TABLE IF NOT EXISTS "visitor_buildings" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "code" TEXT,
    "address" TEXT,
    "gate_name" TEXT,
    "operator_employee_id" INTEGER,
    "operator_user_id" TEXT,
    "operator_name" TEXT,
    "sub_organization" TEXT,
    "is_active" BOOLEAN NOT NULL DEFAULT true,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "visitor_buildings_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "visitor_buildings_operator_employee_id_idx" ON "visitor_buildings"("operator_employee_id");
CREATE INDEX IF NOT EXISTS "visitor_buildings_operator_user_id_idx" ON "visitor_buildings"("operator_user_id");
CREATE INDEX IF NOT EXISTS "visitor_buildings_sub_organization_idx" ON "visitor_buildings"("sub_organization");

ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "building_id" TEXT;
ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "building_name" TEXT;
CREATE INDEX IF NOT EXISTS "visitor_logs_building_id_idx" ON "visitor_logs"("building_id");

ALTER TABLE "courier_logs" ADD COLUMN IF NOT EXISTS "building_id" TEXT;
CREATE INDEX IF NOT EXISTS "courier_logs_building_id_idx" ON "courier_logs"("building_id");

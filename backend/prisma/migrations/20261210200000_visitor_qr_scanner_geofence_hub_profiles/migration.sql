-- Visitor QR passes, members, CP customer attribution
ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "qr_token" TEXT,
  ADD COLUMN IF NOT EXISTS "entry_code" TEXT,
  ADD COLUMN IF NOT EXISTS "members_count" INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS "member_names" TEXT,
  ADD COLUMN IF NOT EXISTS "expected_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "referred_by_cp_id" TEXT,
  ADD COLUMN IF NOT EXISTS "referred_by_cp_name" TEXT,
  ADD COLUMN IF NOT EXISTS "crm_lead_id" TEXT,
  ADD COLUMN IF NOT EXISTS "cp_match_score" INTEGER,
  ADD COLUMN IF NOT EXISTS "check_in_via" TEXT,
  ADD COLUMN IF NOT EXISTS "check_out_via" TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS "visitor_logs_qr_token_key" ON "visitor_logs"("qr_token");
CREATE UNIQUE INDEX IF NOT EXISTS "visitor_logs_entry_code_key" ON "visitor_logs"("entry_code");
CREATE INDEX IF NOT EXISTS "visitor_logs_referred_by_cp_id_idx" ON "visitor_logs"("referred_by_cp_id");

-- Desks belong to a geofenced location (many desks per location)
ALTER TABLE "visitor_buildings"
  ADD COLUMN IF NOT EXISTS "attendance_location_id" TEXT;

CREATE INDEX IF NOT EXISTS "visitor_buildings_attendance_location_id_idx" ON "visitor_buildings"("attendance_location_id");

-- Geofenced locations are archived, never removed
ALTER TABLE "attendance_locations"
  ADD COLUMN IF NOT EXISTS "deleted_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "deleted_by" TEXT;

-- Secure open scanner links
CREATE TABLE IF NOT EXISTS "visitor_scanner_links" (
  "id" TEXT NOT NULL,
  "token" TEXT NOT NULL,
  "pin_hash" TEXT NOT NULL,
  "label" TEXT,
  "building_id" TEXT,
  "is_active" BOOLEAN NOT NULL DEFAULT true,
  "created_by" TEXT,
  "last_used_at" TIMESTAMP(3),
  "revoked_at" TIMESTAMP(3),
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "visitor_scanner_links_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "visitor_scanner_links_token_key" ON "visitor_scanner_links"("token");
CREATE INDEX IF NOT EXISTS "visitor_scanner_links_building_id_idx" ON "visitor_scanner_links"("building_id");

CREATE TABLE IF NOT EXISTS "visitor_scanner_sessions" (
  "id" TEXT NOT NULL,
  "link_id" TEXT NOT NULL,
  "token" TEXT NOT NULL,
  "expires_at" TIMESTAMP(3) NOT NULL,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "visitor_scanner_sessions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "visitor_scanner_sessions_token_key" ON "visitor_scanner_sessions"("token");
CREATE INDEX IF NOT EXISTS "visitor_scanner_sessions_link_id_idx" ON "visitor_scanner_sessions"("link_id");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'visitor_scanner_sessions_link_id_fkey'
  ) THEN
    ALTER TABLE "visitor_scanner_sessions"
      ADD CONSTRAINT "visitor_scanner_sessions_link_id_fkey"
      FOREIGN KEY ("link_id") REFERENCES "visitor_scanner_links"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

-- NB Hub admin profiles
ALTER TABLE "app2_hub_admins"
  ADD COLUMN IF NOT EXISTS "profiles" TEXT[] NOT NULL DEFAULT ARRAY['CP', 'CA', 'MEMBER']::TEXT[];

-- Visitor types for CP customers and unregistered CPs (only when the desk uses DB-managed types)
INSERT INTO "system_lookups" ("id", "category", "code", "label", "is_active", "sort_order", "created_at", "updated_at")
SELECT gen_random_uuid()::text, 'VISITOR_TYPE', v.code, v.label, true, v.sort_order, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP
FROM (VALUES ('CP_CUSTOMER', 'CP Customer', 3), ('VISITOR_CP', 'Visitor CP (Unregistered)', 4)) AS v(code, label, sort_order)
WHERE EXISTS (SELECT 1 FROM "system_lookups" WHERE "category" = 'VISITOR_TYPE')
ON CONFLICT ("category", "code") DO NOTHING;

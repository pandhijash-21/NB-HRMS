-- Additive migration for Visitor Plan fields and Admin Audience Lists

ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "custom_visitor_type_text" TEXT;
ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "partner_role" TEXT;
ALTER TABLE "visitor_logs" ADD COLUMN IF NOT EXISTS "referred_by_partner_phone" TEXT;

CREATE TABLE IF NOT EXISTS "notification_audience_lists" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "description" TEXT,
    "sub_organization" TEXT,
    "created_by" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "notification_audience_lists_pkey" PRIMARY KEY ("id")
);

CREATE TABLE IF NOT EXISTS "notification_audience_members" (
    "id" TEXT NOT NULL,
    "list_id" TEXT NOT NULL,
    "name" TEXT,
    "email" TEXT,
    "phone" TEXT,
    "user_id" TEXT,
    "partner_role" TEXT,
    "source_type" TEXT NOT NULL DEFAULT 'MANUAL',
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "notification_audience_members_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "notification_audience_lists_sub_organization_idx" ON "notification_audience_lists"("sub_organization");
CREATE INDEX IF NOT EXISTS "notification_audience_members_list_id_idx" ON "notification_audience_members"("list_id");
CREATE UNIQUE INDEX IF NOT EXISTS "notification_audience_members_list_id_email_key" ON "notification_audience_members"("list_id", "email");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'notification_audience_members_list_id_fkey'
  ) THEN
    ALTER TABLE "notification_audience_members"
      ADD CONSTRAINT "notification_audience_members_list_id_fkey"
      FOREIGN KEY ("list_id") REFERENCES "notification_audience_lists"("id") ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;

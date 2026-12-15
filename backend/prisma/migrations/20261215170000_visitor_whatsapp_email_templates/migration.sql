-- Additive migration for configurable per-building & global Visitor WhatsApp/Email templates
ALTER TABLE "visitor_desk_configs"
  ADD COLUMN IF NOT EXISTS "message_templates" JSONB;

ALTER TABLE "visitor_buildings"
  ADD COLUMN IF NOT EXISTS "whatsapp_enabled" BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS "check_in_whatsapp_template" TEXT,
  ADD COLUMN IF NOT EXISTS "schedule_whatsapp_template" TEXT,
  ADD COLUMN IF NOT EXISTS "email_enabled" BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS "check_in_email_subject" TEXT,
  ADD COLUMN IF NOT EXISTS "check_in_email_body" TEXT,
  ADD COLUMN IF NOT EXISTS "schedule_email_subject" TEXT,
  ADD COLUMN IF NOT EXISTS "schedule_email_body" TEXT;

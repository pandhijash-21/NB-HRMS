-- Business Diary Save vs Submit to Admin + Owner-only delete preserving Admin copy
ALTER TABLE "business_diary_entries"
  ADD COLUMN IF NOT EXISTS "is_submitted" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "submitted_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "deleted_by_owner_at" TIMESTAMP(3);

-- Preserve visibility of existing historical entries in Admin/HR
UPDATE "business_diary_entries"
SET "is_submitted" = true,
    "submitted_at" = COALESCE("submitted_at", "created_at")
WHERE "is_submitted" = false AND "deleted_at" IS NULL;

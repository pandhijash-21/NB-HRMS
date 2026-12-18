ALTER TABLE "institutes"
  ADD COLUMN IF NOT EXISTS "is_branch_company" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "parent_institute_id" TEXT;

CREATE INDEX IF NOT EXISTS "institutes_parent_institute_id_idx"
  ON "institutes"("parent_institute_id");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'institutes_parent_institute_id_fkey'
  ) THEN
    ALTER TABLE "institutes"
      ADD CONSTRAINT "institutes_parent_institute_id_fkey"
      FOREIGN KEY ("parent_institute_id") REFERENCES "institutes"("id")
      ON DELETE SET NULL ON UPDATE CASCADE;
  END IF;
END $$;

-- Additive column for VisitorLog comments (each entry: { id, text, by, at })
ALTER TABLE "visitor_logs"
  ADD COLUMN IF NOT EXISTS "comments" JSONB NOT NULL DEFAULT '[]'::jsonb;

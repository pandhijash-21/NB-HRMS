-- Backfill purchase_code for existing projects so PR/PO numbering works.
-- Generates an uppercase initials-style code from the project name, then
-- de-duplicates with a numeric suffix when needed.

WITH base AS (
  SELECT
    id,
    UPPER(
      REGEXP_REPLACE(
        COALESCE(
          NULLIF(
            (
              SELECT string_agg(
                CASE
                  WHEN length(w) <= 2 THEN w
                  ELSE left(w, 1)
                END,
                ''
              )
              FROM (
                SELECT regexp_split_to_table(
                  regexp_replace(trim(name), '[^A-Za-z0-9 ]', ' ', 'g'),
                  '\s+'
                ) AS w
              ) words
              WHERE w <> ''
            ),
            ''
          ),
          'P' || project_no::text
        ),
        '[^A-Z0-9]',
        '',
        'g'
      )
    ) AS raw_code
  FROM erp_projects
  WHERE purchase_code IS NULL OR trim(purchase_code) = ''
),
trimmed AS (
  SELECT id, left(raw_code, 12) AS code
  FROM base
),
ranked AS (
  SELECT
    id,
    code,
    row_number() OVER (PARTITION BY code ORDER BY id) AS rn
  FROM trimmed
)
UPDATE erp_projects p
SET purchase_code = CASE
  WHEN r.rn = 1 THEN r.code
  ELSE left(r.code, 10) || r.rn::text
END
FROM ranked r
WHERE p.id = r.id
  AND (p.purchase_code IS NULL OR trim(p.purchase_code) = '');

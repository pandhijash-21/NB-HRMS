-- Retire the Teaching / Non Teaching employee categories.
UPDATE "employee_general_info"
SET "employee_category" = 'PERMANENT'
WHERE "employee_category" IN ('TEACHING', 'NON_TEACHING');

INSERT INTO "system_lookups" ("id", "category", "code", "label", "is_active", "sort_order", "created_at", "updated_at")
VALUES (gen_random_uuid()::text, 'EMPLOYEE_CATEGORY', 'PERMANENT', 'Permanent', true, 1, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP)
ON CONFLICT ("category", "code") DO UPDATE SET "is_active" = true, "updated_at" = CURRENT_TIMESTAMP;

UPDATE "system_lookups"
SET "is_active" = false, "updated_at" = CURRENT_TIMESTAMP
WHERE "category" = 'EMPLOYEE_CATEGORY' AND "code" IN ('TEACHING', 'NON_TEACHING');

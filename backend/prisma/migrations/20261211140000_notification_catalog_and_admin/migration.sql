-- Notification catalog (admin console) + NOTIFICATION_ADMIN permission module

CREATE TABLE IF NOT EXISTS "notification_type_settings" (
    "id" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "label" TEXT NOT NULL,
    "category" TEXT NOT NULL,
    "description" TEXT,
    "enabled_inbox" BOOLEAN NOT NULL DEFAULT true,
    "enabled_push" BOOLEAN NOT NULL DEFAULT true,
    "enabled_email" BOOLEAN NOT NULL DEFAULT true,
    "required_module" TEXT,
    "sort_order" INTEGER NOT NULL DEFAULT 0,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "notification_type_settings_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "notification_type_settings_key_key"
  ON "notification_type_settings"("key");
CREATE INDEX IF NOT EXISTS "notification_type_settings_category_sort_order_idx"
  ON "notification_type_settings"("category", "sort_order");

CREATE TABLE IF NOT EXISTS "notification_type_recipients" (
    "id" TEXT NOT NULL,
    "setting_id" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "value" TEXT NOT NULL,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "created_by" TEXT,
    CONSTRAINT "notification_type_recipients_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "notification_type_recipients_setting_id_kind_value_key"
  ON "notification_type_recipients"("setting_id", "kind", "value");
CREATE INDEX IF NOT EXISTS "notification_type_recipients_setting_id_idx"
  ON "notification_type_recipients"("setting_id");

ALTER TABLE "notification_type_recipients"
  DROP CONSTRAINT IF EXISTS "notification_type_recipients_setting_id_fkey";
ALTER TABLE "notification_type_recipients"
  ADD CONSTRAINT "notification_type_recipients_setting_id_fkey"
  FOREIGN KEY ("setting_id") REFERENCES "notification_type_settings"("id")
  ON DELETE CASCADE ON UPDATE CASCADE;

CREATE TABLE IF NOT EXISTS "notification_settings_audits" (
    "id" TEXT NOT NULL,
    "setting_id" TEXT,
    "setting_key" TEXT NOT NULL,
    "actor_user_id" TEXT NOT NULL,
    "action" TEXT NOT NULL,
    "before_json" JSONB,
    "after_json" JSONB,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "notification_settings_audits_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "notification_settings_audits_setting_key_created_at_idx"
  ON "notification_settings_audits"("setting_key", "created_at");
CREATE INDEX IF NOT EXISTS "notification_settings_audits_actor_user_id_created_at_idx"
  ON "notification_settings_audits"("actor_user_id", "created_at");

ALTER TABLE "notification_settings_audits"
  DROP CONSTRAINT IF EXISTS "notification_settings_audits_setting_id_fkey";
ALTER TABLE "notification_settings_audits"
  ADD CONSTRAINT "notification_settings_audits_setting_id_fkey"
  FOREIGN KEY ("setting_id") REFERENCES "notification_type_settings"("id")
  ON DELETE SET NULL ON UPDATE CASCADE;

-- Permission module
INSERT INTO "system_modules" ("id", "key", "name", "description", "category", "parent_key", "is_feature", "sort_order", "is_active", "created_at")
VALUES
  (gen_random_uuid()::text, 'NOTIFICATION_ADMIN', 'Notifications & Email Catalog',
   'Manage global notification/email toggles and alert recipients',
   'HRMS', 'FIELD_MGMT', true, 81, true, CURRENT_TIMESTAMP)
ON CONFLICT ("key") DO UPDATE SET
  "name" = EXCLUDED."name",
  "description" = EXCLUDED."description",
  "is_active" = true;

-- Grant to elevated system roles (EMPLOYEE stays denied by default).
-- Must set updated_at / can_assign / can_config — role_permissions.updated_at is NOT NULL
-- (prod P3018/23502 when this INSERT omitted them).
INSERT INTO "role_permissions" (
  "id", "role_id", "module_key",
  "can_read", "can_write", "can_approve", "can_delete", "can_export",
  "can_assign", "can_config", "employee_view_scope", "updated_at"
)
SELECT
  gen_random_uuid()::text,
  r.id,
  'NOTIFICATION_ADMIN',
  true, true, false, true, false,
  false, false, 'NONE'::"EmployeeViewScope", CURRENT_TIMESTAMP
FROM "roles" r
WHERE UPPER(r.name) IN ('SUPERADMIN', 'SUPER_ADMIN', 'ADMIN', 'SYSTEMADMIN', 'SYSTEM_ADMIN', 'SYSTEM_ADMINISTRATOR', 'HR', 'HR_MANAGER')
ON CONFLICT ("role_id", "module_key") DO UPDATE SET
  "can_read" = true,
  "can_write" = true,
  "can_delete" = true,
  "can_assign" = COALESCE("role_permissions"."can_assign", false),
  "can_config" = COALESCE("role_permissions"."can_config", false),
  "updated_at" = CURRENT_TIMESTAMP;

-- Seed catalog (location unavailable email OFF)
INSERT INTO "notification_type_settings"
  ("id","key","label","category","description","enabled_inbox","enabled_push","enabled_email","required_module","sort_order","created_at","updated_at")
VALUES
  (gen_random_uuid()::text,'leave_approval','Leave / WFH approval required','leave','Approver notified when a leave or WFH request needs action',true,true,true,'LEAVE',10,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'leave_decision','Leave / WFH decision','leave','Applicant notified of approval or rejection',true,true,true,'LEAVE',20,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'leave_absence','Absence / LWP alerts','leave','Absence window and LWP conversion notices',true,true,true,'LEAVE',30,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'support_lifecycle','Support ticket updates','support','Support ticket assignment and status changes',true,true,false,'SUPPORT',40,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'reimbursement_approval','Reimbursement approval','reimbursement','Approver notified of new reimbursement claims',true,true,false,'REIMBURSEMENTS',50,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'crm_lead','CRM lead allocated / new','crm','Lead allocation notices (OS push uses generic lock-screen text)',true,true,false,'CRM',60,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'announce','Admin announcements','announce','Company-wide admin broadcasts',true,true,false,NULL,70,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'profile_change','Profile change (admins)','profile','Admins notified when employee profiles change',true,true,false,'USER_MGMT',80,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'visitor_host','Visitor host alerts','visitor','Host notified when a visitor is expected or checks in',true,true,false,NULL,90,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'task_assigned','Task assigned / updates','task','Assignee and extra-approver task notices',true,true,false,'TASKS',100,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'purchase_request','Purchase request workflow','purchase','PR submit / approve / reject notices',true,true,false,'PURCHASE',110,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'punch_reminder','Punch reminders','punch','Punch-in / punch-out reminders',true,true,false,'ATTENDANCE',120,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'payment_due','CRM payment due','payment','Installment due reminders (generic OS body)',true,true,false,'CRM',130,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'meet_invite','Meet / call invites','meet','Meeting invites and call rings',true,true,false,'MEETINGS',140,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP),
  (gen_random_uuid()::text,'tracking_location_unavailable','Location unavailable (tracking)','tracking','Admin alert when on-duty GPS stops reporting. Email disabled by default.',true,true,false,'TRACKING',150,CURRENT_TIMESTAMP,CURRENT_TIMESTAMP)
ON CONFLICT ("key") DO NOTHING;

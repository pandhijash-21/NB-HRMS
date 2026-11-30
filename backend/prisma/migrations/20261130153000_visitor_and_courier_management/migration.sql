-- Additive migration: Visitor Management, Courier Desk, and Front Desk Configurations

CREATE TABLE IF NOT EXISTS "visitor_logs" (
    "id" TEXT NOT NULL,
    "pass_number" TEXT,
    "visitor_name" TEXT NOT NULL,
    "phone_number" TEXT NOT NULL,
    "email" TEXT,
    "company_name" TEXT,
    "photo_url" TEXT,
    "gov_id_type" TEXT,
    "gov_id_number" TEXT,
    "visitor_type" TEXT NOT NULL DEFAULT 'CLIENT',
    "purpose" TEXT NOT NULL,
    "meeting_location" TEXT,
    "host_employee_id" INTEGER NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'CHECKED_IN',
    "check_in_time" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "check_out_time" TIMESTAMP(3),
    "duration_minutes" INTEGER,
    "assets_declared" TEXT,
    "vehicle_number" TEXT,
    "remarks" TEXT,
    "receptionist_id" TEXT,
    "sub_organization" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "visitor_logs_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "visitor_logs_pass_number_key" ON "visitor_logs"("pass_number");
CREATE INDEX IF NOT EXISTS "visitor_logs_phone_number_idx" ON "visitor_logs"("phone_number");
CREATE INDEX IF NOT EXISTS "visitor_logs_status_idx" ON "visitor_logs"("status");
CREATE INDEX IF NOT EXISTS "visitor_logs_host_employee_id_idx" ON "visitor_logs"("host_employee_id");
CREATE INDEX IF NOT EXISTS "visitor_logs_check_in_time_idx" ON "visitor_logs"("check_in_time");

CREATE TABLE IF NOT EXISTS "courier_logs" (
    "id" TEXT NOT NULL,
    "courier_company" TEXT NOT NULL,
    "tracking_number" TEXT,
    "sender_name" TEXT,
    "recipient_id" INTEGER NOT NULL,
    "received_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "collected_at" TIMESTAMP(3),
    "status" TEXT NOT NULL DEFAULT 'PENDING',
    "remarks" TEXT,
    "received_by_id" TEXT,
    "sub_organization" TEXT,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "courier_logs_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "courier_logs_recipient_id_idx" ON "courier_logs"("recipient_id");
CREATE INDEX IF NOT EXISTS "courier_logs_status_idx" ON "courier_logs"("status");

CREATE TABLE IF NOT EXISTS "visitor_desk_configs" (
    "id" TEXT NOT NULL,
    "sub_organization" TEXT,
    "require_photo" BOOLEAN NOT NULL DEFAULT false,
    "require_govt_id" BOOLEAN NOT NULL DEFAULT false,
    "require_vehicle" BOOLEAN NOT NULL DEFAULT false,
    "overstay_threshold_hours" INTEGER NOT NULL DEFAULT 4,
    "pass_number_prefix" TEXT NOT NULL DEFAULT 'NB-VIS-',
    "auto_notify_host" BOOLEAN NOT NULL DEFAULT true,
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updated_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "visitor_desk_configs_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "visitor_desk_configs_sub_organization_key" ON "visitor_desk_configs"("sub_organization");

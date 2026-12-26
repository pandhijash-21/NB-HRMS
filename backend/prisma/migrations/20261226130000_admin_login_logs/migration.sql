-- Separate admin login trail and the device registry used to match employee devices.

CREATE TABLE IF NOT EXISTS "known_login_devices" (
  "id" TEXT NOT NULL,
  "device_id" TEXT NOT NULL,
  "hardware_device_id" TEXT,
  "user_id" TEXT NOT NULL,
  "employee_id" INTEGER,
  "platform" TEXT,
  "user_agent" TEXT,
  "last_ip" TEXT,
  "last_seen_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "known_login_devices_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "known_login_devices_device_id_user_id_key"
  ON "known_login_devices"("device_id", "user_id");
CREATE INDEX IF NOT EXISTS "known_login_devices_device_id_idx"
  ON "known_login_devices"("device_id");
CREATE INDEX IF NOT EXISTS "known_login_devices_hardware_device_id_idx"
  ON "known_login_devices"("hardware_device_id");
CREATE INDEX IF NOT EXISTS "known_login_devices_employee_id_idx"
  ON "known_login_devices"("employee_id");

CREATE TABLE IF NOT EXISTS "admin_login_logs" (
  "id" TEXT NOT NULL,
  "user_id" TEXT NOT NULL,
  "username" TEXT,
  "display_name" TEXT NOT NULL,
  "role_name" TEXT NOT NULL,
  "employee_id" INTEGER,
  "ip_address" TEXT,
  "location" TEXT,
  "device_id" TEXT,
  "hardware_device_id" TEXT,
  "platform" TEXT,
  "user_agent" TEXT,
  "matched_employee_id" INTEGER,
  "matched_employee_name" TEXT,
  "matched_employee_code" TEXT,
  "matched_employees" JSONB,
  "logged_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT "admin_login_logs_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "admin_login_logs_logged_at_idx"
  ON "admin_login_logs"("logged_at");
CREATE INDEX IF NOT EXISTS "admin_login_logs_user_id_idx"
  ON "admin_login_logs"("user_id");
CREATE INDEX IF NOT EXISTS "admin_login_logs_device_id_idx"
  ON "admin_login_logs"("device_id");

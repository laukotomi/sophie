CREATE TYPE "public"."alert_type" AS ENUM('alarm', 'gentle', 'silent');--> statement-breakpoint
ALTER TABLE "task_alert" ADD COLUMN "type" "alert_type" DEFAULT 'alarm' NOT NULL;--> statement-breakpoint
ALTER TABLE "task_alert" DROP COLUMN "silent";
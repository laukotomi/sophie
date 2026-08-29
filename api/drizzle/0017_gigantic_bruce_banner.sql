ALTER TABLE "task" ADD COLUMN "manual_repeat" boolean DEFAULT false NOT NULL;--> statement-breakpoint
ALTER TABLE "task" DROP COLUMN "use_done_at_for_recurring";
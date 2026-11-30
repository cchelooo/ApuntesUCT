-- S3-04: ampliar el contrato de decisiones más allá de APPROVE/REJECT.
ALTER TABLE "moderation_operations" DROP CONSTRAINT "moderation_action";
ALTER TABLE "moderation_operations" ADD CONSTRAINT "moderation_action"
  CHECK ("action" IN ('APPROVE','REJECT','RETIRE','REOPEN','VERIFY','REVOKE_VERIFICATION'));

ALTER TABLE "moderation_operations" DROP CONSTRAINT "moderation_reason";
ALTER TABLE "moderation_operations" ADD CONSTRAINT "moderation_reason"
  CHECK (
    ("reason" IS NULL OR (length(btrim("reason")) BETWEEN 1 AND 2000)) AND
    ("action" NOT IN ('REJECT','RETIRE','REOPEN','REVOKE_VERIFICATION') OR "reason" IS NOT NULL)
  );

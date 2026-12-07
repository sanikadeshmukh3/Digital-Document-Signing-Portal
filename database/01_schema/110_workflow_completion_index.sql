-- ============================================================
-- File:
-- database/01_schema/110_workflow_completion_index.sql
--
-- Project: Document Workflow and E-signing Portal
--
-- Purpose:
--   Index for the "Completed Today" dashboard tile and its grid
--   drill-down:
--
--     WorkflowStatusID = <COMPLETED>
--     AND CompletionDateTime >= CURRENT_DATE
--     AND CompletionDateTime <  CURRENT_DATE + INTERVAL 1 DAY
--
-- Evidence (Phase 7, 10,005 workflows, see
-- docs/demo_evidence/performance/): without this index the
-- drill-down read every Workflow row ("Table scan on w") because
-- no index covered CompletionDateTime.
--
-- Equality column first (status), range column second
-- (completion time), so MySQL can seek straight to today's
-- completed workflows.
-- ============================================================

CREATE INDEX idx_Workflow_Status_Completion
ON Workflow (
    WorkflowStatusID,
    CompletionDateTime
);

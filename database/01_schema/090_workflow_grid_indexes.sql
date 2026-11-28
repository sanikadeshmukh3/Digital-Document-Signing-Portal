-- ============================================================
-- File:
-- database/01_schema/090_workflow_grid_indexes.sql
--
-- Purpose:
--   Add indexes supporting the server-side workflow grid.
--
-- Grid default order:
--   StartDateTime DESC, WorkflowID DESC
--
-- Common drill-down:
--   WorkflowStatusID + StartDateTime + WorkflowID
-- ============================================================


-- ------------------------------------------------------------
-- 1. General workflow scrolling.
-- ------------------------------------------------------------

CREATE INDEX idx_Workflow_StartDate_ID
ON Workflow (
    StartDateTime DESC,
    WorkflowID DESC
);


-- ------------------------------------------------------------
-- 2. Status-filtered workflow scrolling.
--
-- Used by:
--   - status filter in operational grid
--   - dashboard -> workflow drill-down
-- ------------------------------------------------------------

CREATE INDEX idx_Workflow_Status_StartDate_ID
ON Workflow (
    WorkflowStatusID,
    StartDateTime DESC,
    WorkflowID DESC
);
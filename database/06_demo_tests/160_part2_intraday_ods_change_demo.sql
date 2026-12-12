-- ============================================================
-- File:
--   database/06_demo_tests/160_part2_intraday_ods_change_demo.sql
--
-- Demo:
--   DEMO-P2-01
--   Controlled ODS Change Before Intraday ETL
--
-- Purpose:
--   Select one generated ACTIVE workflow, display the baseline,
--   cancel it through the real stored procedure, and display the
--   new ODS state.
--
-- WARNING:
--   THIS SCRIPT CHANGES DATA.
--   Run once on the presentation/demo database.
-- ============================================================


SELECT
    '============================================================' AS '';
SELECT
    'DEMO-P2-01: CONTROLLED ODS CHANGE FOR INTRADAY ETL' AS '';
SELECT
    '============================================================' AS '';


-- ============================================================
-- 1. Pick one generated ACTIVE workflow.
-- Restrict to SCALE-DOC so curated seed scenarios are untouched.
-- ============================================================

SET @demo_workflow_id = (
    SELECT w.WorkflowID
    FROM Workflow w
    JOIN Document d
      ON d.DocumentID = w.DocumentID
    JOIN ReferenceData ws
      ON ws.ReferenceDataID = w.WorkflowStatusID
     AND ws.DomainName = 'WORKFLOW_STATUS'
    WHERE d.Title LIKE 'SCALE-DOC-%'
      AND ws.Code = 'ACTIVE'
    ORDER BY w.WorkflowID
    LIMIT 1
);


-- Owner is the valid actor for cancellation.
SET @demo_owner_id = (
    SELECT d.OwnerUserID
    FROM Workflow w
    JOIN Document d
      ON d.DocumentID = w.DocumentID
    WHERE w.WorkflowID = @demo_workflow_id
);


SELECT
    'STEP 1 - Selected workflow and actor' AS '';

SELECT
    @demo_workflow_id AS DemoWorkflowID,
    @demo_owner_id AS DemoOwnerUserID;


-- Fail visibly if no ACTIVE scale workflow remains.
SELECT
    CASE
        WHEN @demo_workflow_id IS NULL
            THEN 'ERROR: No ACTIVE SCALE workflow available.'
        ELSE 'PASS: ACTIVE SCALE workflow selected.'
    END AS FixtureStatus;


-- ============================================================
-- 2. ODS status distribution BEFORE cancellation
-- ============================================================

SELECT
    'STEP 2 - ODS status distribution BEFORE change' AS '';

SELECT
    rd.Code AS WorkflowStatus,
    COUNT(*) AS WorkflowCount
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
 AND rd.DomainName = 'WORKFLOW_STATUS'
WHERE d.Title LIKE 'SCALE-DOC-%'
GROUP BY rd.Code
ORDER BY rd.Code;


-- ============================================================
-- 3. Selected workflow BEFORE cancellation
-- ============================================================

SELECT
    'STEP 3 - Selected workflow BEFORE cancellation' AS '';

SELECT
    w.WorkflowID,
    d.Title AS DocumentTitle,
    rd.Code AS WorkflowStatus,
    w.StartDateTime,
    w.CompletionDateTime,
    w.CancellationDateTime,
    w.CancellationReason
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
 AND rd.DomainName = 'WORKFLOW_STATUS'
WHERE w.WorkflowID = @demo_workflow_id;


-- ============================================================
-- 4. Controlled business action
-- Uses the actual project stored procedure.
-- ============================================================

SELECT
    'STEP 4 - Cancelling workflow through sp_cancel_workflow' AS '';

CALL sp_cancel_workflow(
    @demo_workflow_id,
    @demo_owner_id,
    'Final project intraday ETL demonstration'
);


-- ============================================================
-- 5. Selected workflow AFTER cancellation
-- ============================================================

SELECT
    'STEP 5 - Selected workflow AFTER cancellation' AS '';

SELECT
    w.WorkflowID,
    d.Title AS DocumentTitle,
    rd.Code AS WorkflowStatus,
    w.StartDateTime,
    w.CompletionDateTime,
    w.CancellationDateTime,
    w.CancellationReason
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
 AND rd.DomainName = 'WORKFLOW_STATUS'
WHERE w.WorkflowID = @demo_workflow_id;


-- ============================================================
-- 6. ODS distribution AFTER cancellation
-- ============================================================

SELECT
    'STEP 6 - ODS status distribution AFTER change' AS '';

SELECT
    rd.Code AS WorkflowStatus,
    COUNT(*) AS WorkflowCount
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
 AND rd.DomainName = 'WORKFLOW_STATUS'
WHERE d.Title LIKE 'SCALE-DOC-%'
GROUP BY rd.Code
ORDER BY rd.Code;


-- ============================================================
-- 7. Audit evidence
-- ============================================================

SELECT
    'STEP 7 - Audit/history evidence for the changed workflow' AS '';

SELECT
    EventDateTime,
    EntityName,
    EntityID,
    WorkflowID,
    AttributeName,
    OldValue,
    NewValue,
    ChangeType,
    ChangedByUserID,
    ChangedByName
FROM vw_AuditGrid
WHERE WorkflowID = @demo_workflow_id
ORDER BY EventDateTime DESC, HistoryID DESC, AttributeName
LIMIT 25;


SELECT
    '============================================================' AS '';
SELECT
    'ODS CHANGE COMPLETE' AS '';
SELECT
    'Next: run the incremental warehouse/reporting load.' AS '';
SELECT
    '============================================================' AS '';
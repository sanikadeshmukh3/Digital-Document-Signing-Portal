-- ============================================================
-- File:
--   database/06_demo_tests/150_part1_dashboard_drilldown_demo.sql
--
-- Demo:
--   DEMO-P1-01
--   Operational Dashboard -> Drill-Down -> Paged Grid
--
-- Purpose:
--   Demonstrate that dashboard metrics and workflow drill-down
--   are backed by the live operational ODS.
--
-- Safety:
--   READ ONLY.
--   This script does not modify data.
-- ============================================================


SELECT
    '============================================================' AS '';
SELECT
    'DEMO-P1-01: DASHBOARD -> DRILL-DOWN -> ODS GRID' AS '';
SELECT
    '============================================================' AS '';


-- ============================================================
-- 1. Dashboard source
-- ============================================================

SELECT
    'STEP 1 - Dashboard metrics from vw_WorkflowDashboardMetrics' AS '';

SELECT
    MetricCode,
    MetricLabel,
    MetricValue,
    DrilldownStatusCode,
    DrilldownDateField,
    DrilldownDateMode
FROM vw_WorkflowDashboardMetrics
ORDER BY MetricCode;


-- ============================================================
-- 2. Demonstrate ACTIVE workflow drill-down
-- ============================================================

SELECT
    'STEP 2 - ACTIVE workflow count from the ODS' AS '';

SELECT
    COUNT(*) AS ActiveWorkflowCount
FROM vw_WorkflowGrid
WHERE WorkflowStatusCode = 'ACTIVE';


-- ============================================================
-- 3. First bounded grid page
-- Mirrors the API's keyset-paged grid ordering.
-- ============================================================

SELECT
    'STEP 3 - First workflow grid page (25 rows maximum)' AS '';

SELECT
    WorkflowID,
    DocumentID,
    DocumentTitle,
    OwnerUserID,
    OwnerName,
    WorkflowPurposeCode,
    WorkflowPurposeName,
    WorkflowStatusCode,
    WorkflowStatusName,
    StartDateTime,
    ExpirationDateTime
FROM vw_WorkflowGrid
WHERE WorkflowStatusCode = 'ACTIVE'
ORDER BY StartDateTime DESC, WorkflowID DESC
LIMIT 25;


-- ============================================================
-- 4. Show the last row of the first page.
-- This pair is the logical keyset cursor boundary.
-- ============================================================

SELECT
    'STEP 4 - Keyset boundary for the next page' AS '';

SELECT
    StartDateTime AS CursorStartDateTime,
    WorkflowID AS CursorWorkflowID
FROM vw_WorkflowGrid
WHERE WorkflowStatusCode = 'ACTIVE'
ORDER BY StartDateTime DESC, WorkflowID DESC
LIMIT 24, 1;


-- ============================================================
-- 5. Workflow detail example
-- Select the newest ACTIVE workflow so the professor can
-- compare it with the GUI detail drawer.
-- ============================================================

SET @demo_workflow_id = (
    SELECT WorkflowID
    FROM vw_WorkflowGrid
    WHERE WorkflowStatusCode = 'ACTIVE'
    ORDER BY StartDateTime DESC, WorkflowID DESC
    LIMIT 1
);

SELECT
    'STEP 5 - Selected workflow for GUI detail comparison' AS '';

SELECT
    @demo_workflow_id AS DemoWorkflowID;

SELECT
    WorkflowID,
    DocumentID,
    Title,
    DocumentVersionID,
    VersionNumber,
    WorkflowStatus,
    SequenceNumber,
    StepType,
    StepStatus,
    WorkflowParticipantID,
    UserID,
    ParticipantName,
    RoleName,
    AssignedAction,
    AssignmentStatus,
    RequiredFlag,
    ApprovalDecision,
    SigningDateTime,
    SignatureStatus
FROM vw_WorkflowDetail
WHERE WorkflowID = @demo_workflow_id
ORDER BY SequenceNumber, WorkflowParticipantID;


SELECT
    '============================================================' AS '';
SELECT
    'DEMO-P1-01 COMPLETE' AS '';
SELECT
    'Dashboard metric -> filtered ODS rows -> bounded page -> detail' AS '';
SELECT
    '============================================================' AS '';
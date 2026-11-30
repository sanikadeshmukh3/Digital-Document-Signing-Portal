-- ============================================================
-- File:
-- database/02_programability/150_workflow_dashboard_view.sql
--
-- Project:
-- Document Workflow and E-signing Portal
--
-- Schema Version:
--   1.5.0
--
-- Purpose:
--   Provide operational dashboard metrics from the ODS.
--
--   One row = one dashboard metric.
--
--   The view also exposes enough drill-down context for the
--   application to route a dashboard card into the existing
--   server-side workflow grid.
--
-- Drill-down design:
--
--   Dashboard metric
--       -> filter context
--       -> vw_WorkflowGrid
--       -> keyset-paged detail rows
--
-- No business state is modified by this view.
-- ============================================================


CREATE OR REPLACE VIEW vw_WorkflowDashboardMetrics AS


-- ============================================================
-- 1. ACTIVE WORKFLOWS
--
-- Drill-down:
--   WorkflowStatusCode = ACTIVE
-- ============================================================

SELECT
    'ACTIVE_WORKFLOWS'
        AS MetricCode,

    'Active Workflows'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    'ACTIVE'
        AS DrilldownStatusCode,

    NULL
        AS DrilldownDateField,

    NULL
        AS DrilldownDateMode

FROM Workflow w

JOIN ReferenceData status_rd
    ON status_rd.ReferenceDataID = w.WorkflowStatusID
   AND status_rd.DomainName = 'WORKFLOW_STATUS'

WHERE status_rd.Code = 'ACTIVE'


UNION ALL


-- ============================================================
-- 2. WORKFLOWS STARTED TODAY
--
-- Drill-down:
--   StartDateTime = today
-- ============================================================

SELECT
    'STARTED_TODAY'
        AS MetricCode,

    'Started Today'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    NULL
        AS DrilldownStatusCode,

    'StartDateTime'
        AS DrilldownDateField,

    'TODAY'
        AS DrilldownDateMode

FROM Workflow w

WHERE w.StartDateTime >= CURRENT_DATE
  AND w.StartDateTime < CURRENT_DATE + INTERVAL 1 DAY


UNION ALL


-- ============================================================
-- 3. WORKFLOWS COMPLETED TODAY
--
-- Drill-down:
--   status = COMPLETED
--   CompletionDateTime = today
-- ============================================================

SELECT
    'COMPLETED_TODAY'
        AS MetricCode,

    'Completed Today'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    'COMPLETED'
        AS DrilldownStatusCode,

    'CompletionDateTime'
        AS DrilldownDateField,

    'TODAY'
        AS DrilldownDateMode

FROM Workflow w

JOIN ReferenceData status_rd
    ON status_rd.ReferenceDataID = w.WorkflowStatusID
   AND status_rd.DomainName = 'WORKFLOW_STATUS'

WHERE status_rd.Code = 'COMPLETED'

  AND w.CompletionDateTime >= CURRENT_DATE
  AND w.CompletionDateTime < CURRENT_DATE + INTERVAL 1 DAY


UNION ALL


-- ============================================================
-- 4. OVERDUE ACTIVE WORKFLOWS
--
-- An ACTIVE workflow is overdue when it has an expiration
-- timestamp earlier than the current timestamp.
--
-- Drill-down:
--   status = ACTIVE
--   ExpirationDateTime < NOW
-- ============================================================

SELECT
    'OVERDUE_ACTIVE'
        AS MetricCode,

    'Overdue Active Workflows'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    'ACTIVE'
        AS DrilldownStatusCode,

    'ExpirationDateTime'
        AS DrilldownDateField,

    'BEFORE_NOW'
        AS DrilldownDateMode

FROM Workflow w

JOIN ReferenceData status_rd
    ON status_rd.ReferenceDataID = w.WorkflowStatusID
   AND status_rd.DomainName = 'WORKFLOW_STATUS'

WHERE status_rd.Code = 'ACTIVE'

  AND w.ExpirationDateTime IS NOT NULL

  AND w.ExpirationDateTime < CURRENT_TIMESTAMP


UNION ALL


-- ============================================================
-- 5. COMPLETED WORKFLOWS
--
-- Useful as a general operational lifecycle metric.
--
-- Drill-down:
--   status = COMPLETED
-- ============================================================

SELECT
    'COMPLETED_WORKFLOWS'
        AS MetricCode,

    'Completed Workflows'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    'COMPLETED'
        AS DrilldownStatusCode,

    NULL
        AS DrilldownDateField,

    NULL
        AS DrilldownDateMode

FROM Workflow w

JOIN ReferenceData status_rd
    ON status_rd.ReferenceDataID = w.WorkflowStatusID
   AND status_rd.DomainName = 'WORKFLOW_STATUS'

WHERE status_rd.Code = 'COMPLETED'


UNION ALL


-- ============================================================
-- 6. REJECTED WORKFLOWS
--
-- Drill-down:
--   status = REJECTED
-- ============================================================

SELECT
    'REJECTED_WORKFLOWS'
        AS MetricCode,

    'Rejected Workflows'
        AS MetricLabel,

    COUNT(*)
        AS MetricValue,

    'REJECTED'
        AS DrilldownStatusCode,

    NULL
        AS DrilldownDateField,

    NULL
        AS DrilldownDateMode

FROM Workflow w

JOIN ReferenceData status_rd
    ON status_rd.ReferenceDataID = w.WorkflowStatusID
   AND status_rd.DomainName = 'WORKFLOW_STATUS'

WHERE status_rd.Code = 'REJECTED';
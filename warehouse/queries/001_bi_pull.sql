USE document_portal_reporting;


-- ============================================================
-- BI Pull 1
-- Quarterly workflow performance by organization/purpose.
-- ============================================================

SELECT
    ReportYear,
    ReportQuarter,
    Organization,
    WorkflowPurpose,

    WorkflowsStarted,
    WorkflowsCompleted,
    WorkflowsRejected,
    WorkflowsCancelled,
    WorkflowsExpired,

    CompletionRate,
    AverageHoursToComplete,
    OverdueWorkflowCount,

    DataAsOf

FROM rpt_quarterly_workflow_performance

ORDER BY
    ReportYear,
    ReportQuarter,
    Organization,
    WorkflowPurpose;


-- ============================================================
-- BI Pull 2
-- Monthly lifecycle-status totals.
-- ============================================================

SELECT
    ReportYear,
    ReportMonth,
    Organization,
    WorkflowStatus,
    WorkflowCount,
    DataAsOf

FROM rpt_monthly_workflow_status

ORDER BY
    ReportYear,
    ReportMonth,
    Organization,
    WorkflowStatus;


-- ============================================================
-- BI Pull 3
-- Monthly business-event volume.
-- ============================================================

SELECT
    ReportYear,
    ReportMonth,
    Organization,
    EventType,
    EventCount,
    DataAsOf

FROM rpt_monthly_event_volume

ORDER BY
    ReportYear,
    ReportMonth,
    Organization,
    EventType;
CREATE DATABASE IF NOT EXISTS document_portal_reporting;

USE document_portal_reporting;


-- ============================================================
-- Quarterly BI-ready workflow report.
-- Analogous to quarterly revenue/profit by region.
-- ============================================================

CREATE TABLE IF NOT EXISTS rpt_quarterly_workflow_performance (
    ReportYear SMALLINT NOT NULL,
    ReportQuarter TINYINT NOT NULL,

    Organization VARCHAR(255) NOT NULL,
    WorkflowPurpose VARCHAR(255) NOT NULL,

    WorkflowsStarted INT NOT NULL,
    WorkflowsCompleted INT NOT NULL,
    WorkflowsRejected INT NOT NULL,
    WorkflowsCancelled INT NOT NULL,
    WorkflowsExpired INT NOT NULL,

    CompletionRate DECIMAL(9,4) NULL,
    AverageHoursToComplete DECIMAL(12,2) NULL,
    OverdueWorkflowCount INT NOT NULL,

    DataAsOf DATETIME NOT NULL,

    PRIMARY KEY (
        ReportYear,
        ReportQuarter,
        Organization,
        WorkflowPurpose
    )
);


-- ============================================================
-- Monthly status report.
-- ============================================================

CREATE TABLE IF NOT EXISTS rpt_monthly_workflow_status (
    ReportYear SMALLINT NOT NULL,
    ReportMonth TINYINT NOT NULL,

    Organization VARCHAR(255) NOT NULL,
    WorkflowStatus VARCHAR(100) NOT NULL,

    WorkflowCount INT NOT NULL,

    DataAsOf DATETIME NOT NULL,

    PRIMARY KEY (
        ReportYear,
        ReportMonth,
        Organization,
        WorkflowStatus
    )
);


-- ============================================================
-- Event-volume BI report.
-- ============================================================

CREATE TABLE IF NOT EXISTS rpt_monthly_event_volume (
    ReportYear SMALLINT NOT NULL,
    ReportMonth TINYINT NOT NULL,

    Organization VARCHAR(255) NOT NULL,
    EventType VARCHAR(100) NOT NULL,

    EventCount INT NOT NULL,

    DataAsOf DATETIME NOT NULL,

    PRIMARY KEY (
        ReportYear,
        ReportMonth,
        Organization,
        EventType
    )
);
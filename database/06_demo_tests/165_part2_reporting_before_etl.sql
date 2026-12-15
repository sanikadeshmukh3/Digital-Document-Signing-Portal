-- ============================================================
-- File:
--   database/06_demo_tests/165_part2_reporting_before_etl.sql
--
-- Demo:
--   DEMO-P2-01
--   Reporting Snapshot BEFORE Intraday Incremental ETL
--
-- Purpose:
--   Show that the separate reporting database still reflects
--   the previous ETL state immediately after the ODS has changed.
--
-- Expected demonstration:
--
--   ODS:
--       ACTIVE      = N - 1
--       CANCELLED   = M + 1
--
--   Reporting DB:
--       ACTIVE      = N
--       CANCELLED   = M
--       DataAsOf    = previous ETL timestamp
--
-- Safety:
--   READ ONLY.
--
-- IMPORTANT:
--   Run this against the REPORTING DATABASE, not the ODS.
-- ============================================================
USE document_portal_reporting;

SELECT
    '============================================================' AS '';

SELECT
    'DEMO-P2-01: REPORTING SNAPSHOT BEFORE INCREMENTAL ETL' AS '';

SELECT
    '============================================================' AS '';


-- ============================================================
-- 1. Prove which database is being queried
-- ============================================================

SELECT
    'STEP 1 - Confirm separate reporting database' AS '';

SELECT
    DATABASE() AS ReportingDatabase;


-- ============================================================
-- 2. Show current reporting freshness
-- ============================================================

SELECT
    'STEP 2 - Current reporting DataAsOf BEFORE ETL' AS '';

SELECT
    MAX(DataAsOf) AS ReportingDataAsOf
FROM rpt_monthly_workflow_status;


-- ============================================================
-- 3. Show the current lifecycle aggregate
--
-- This should still contain the PREVIOUS reporting values,
-- even though 160_part2_intraday_ods_change_demo.sql already
-- changed one ACTIVE ODS workflow to CANCELLED.
--
-- Replace <YOUR_WORKFLOW_STATUS_REPORTING_OBJECT> with the
-- actual reporting aggregate table/view.
-- ============================================================

SELECT
    'STEP 3A - Detailed monthly/org reporting grain' AS '';

SELECT
    ReportYear,
    ReportMonth,
    Organization,
    WorkflowStatus,
    WorkflowCount
FROM rpt_monthly_workflow_status
ORDER BY ReportYear, ReportMonth, Organization, WorkflowStatus;

SELECT
    'STEP 3B - Rolled-up lifecycle totals for ODS comparison' AS '';

SELECT
    WorkflowStatus,
    SUM(WorkflowCount) AS WorkflowCount
FROM rpt_monthly_workflow_status
GROUP BY WorkflowStatus
ORDER BY WorkflowStatus;


-- ============================================================
-- 4. Optional management-reporting snapshot
--
-- This demonstrates that BI-style reporting is reading the
-- reporting database rather than the normalized ODS.
--
-- Replace <YOUR_WORKFLOW_PERFORMANCE_REPORTING_OBJECT> with
-- the actual reporting table/view.
-- ============================================================

SELECT
    'STEP 4 - Management aggregate BEFORE ETL' AS '';

SELECT *
FROM rpt_quarterly_workflow_performance
ORDER BY 1
LIMIT 25;


-- ============================================================
-- 5. Demo conclusion
-- ============================================================

SELECT
    '============================================================' AS '';

SELECT
    'PRE-ETL REPORTING SNAPSHOT COMPLETE' AS '';

SELECT
    'The ODS has changed, but reporting still reflects the prior ETL state.' AS '';

SELECT
    'Next: run the intraday incremental ETL, then execute 170.' AS '';

SELECT
    '============================================================' AS '';
-- ============================================================
-- File:
--   database/06_demo_tests/170_part2_reporting_pull_demo.sql
--
-- Demo:
--   DEMO-P2-01
--   Post-ETL Reporting / Power BI Simulation
--
-- Database:
--   REPORTING DATABASE, NOT ODS
-- ============================================================
USE document_portal_reporting;

SELECT
    '============================================================' AS '';
SELECT
    'DEMO-P2-01: REPORTING DATABASE / POWER BI SIMULATION' AS '';
SELECT
    '============================================================' AS '';


-- ============================================================
-- 1. Prove this is the separate reporting database
-- ============================================================

SELECT
    'STEP 1 - Current reporting database' AS '';

SELECT DATABASE() AS ReportingDatabase;


-- ============================================================
-- 2. Show current reporting freshness
-- ============================================================

SELECT
    'STEP 2 - Current reporting DataAsOf BEFORE ETL' AS '';

SELECT
    MAX(DataAsOf) AS ReportingDataAsOf
FROM rpt_monthly_workflow_status;


-- ============================================================
-- 3. Power BI-style lifecycle aggregate
-- Replace with your actual reporting aggregate.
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
-- 4. Example management aggregate
-- ============================================================

SELECT
    'STEP 4 - Management reporting aggregate' AS '';

SELECT *
FROM rpt_quarterly_workflow_performance
ORDER BY 1
LIMIT 25;


-- ============================================================
-- 5. Final proof
-- ============================================================

SELECT
    '============================================================' AS '';
SELECT
    'REPORTING PULL COMPLETE' AS '';
SELECT
    'The reporting DB now reflects the latest incremental ETL.' AS '';
SELECT
    '============================================================' AS '';
-- ============================================================
-- File:
-- database/03_security/070_workflow_dashboard_grants.sql
--
-- Project:
-- Document Workflow and E-signing Portal
--
-- Purpose:
--   Grant read access to the operational workflow dashboard
--   metrics view.
--
--   This introduces no direct modification privileges.
-- ============================================================


-- ============================================================
-- Application service
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowDashboardMetrics
TO 'document_portal_app';


-- ============================================================
-- Reporting role
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowDashboardMetrics
TO 'document_portal_reporter';


-- ============================================================
-- Administrative role
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowDashboardMetrics
TO 'document_portal_admin';


-- ============================================================
-- Auditor
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowDashboardMetrics
TO 'document_portal_auditor';
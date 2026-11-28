-- ============================================================
-- File:
-- database/03_security/050_workflow_grid_grants.sql
--
-- Project:
-- Document Workflow and E-signing Portal
--
-- Purpose:
--   Grant read access to the workflow grid view used by the
--   application service and reporting layer.
--
-- Security:
--   The view is read-only. No underlying table UPDATE/DELETE
--   privileges are introduced.
-- ============================================================


-- ============================================================
-- 1. APPLICATION ROLE
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowGrid
TO 'document_portal_app';


-- ============================================================
-- 2. REPORTING ROLE
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowGrid
TO 'document_portal_reporter';


-- ============================================================
-- 3. ADMINISTRATIVE ROLE
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowGrid
TO 'document_portal_admin';


-- ============================================================
-- 4. AUDITOR ROLE
-- ============================================================
-- Auditor access is optional for the operational grid.
-- Since auditors already have historical read access, allowing
-- read-only workflow-grid visibility is reasonable and keeps
-- the read model consistent.
-- ============================================================

GRANT SELECT
ON `{{TARGET_DB}}`.vw_WorkflowGrid
TO 'document_portal_auditor';
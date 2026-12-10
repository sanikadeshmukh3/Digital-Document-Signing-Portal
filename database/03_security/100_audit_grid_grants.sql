-- ============================================================
-- File: database/03_security/100_audit_grid_grants.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Read access to the unified audit grid view.
--   No direct modification privileges are introduced.
-- ============================================================


GRANT SELECT ON `{{TARGET_DB}}`.vw_AuditGrid
TO 'document_portal_app';

GRANT SELECT ON `{{TARGET_DB}}`.vw_AuditGrid
TO 'document_portal_auditor';

GRANT SELECT ON `{{TARGET_DB}}`.vw_AuditGrid
TO 'document_portal_admin';

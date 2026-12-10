-- ============================================================
-- File: database/03_security/090_audit_history_grants.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Read access to the temporal history tables.
--
--   SELECT only. No role is granted INSERT, UPDATE or DELETE:
--   history rows are written only by the capture triggers, so
--   the audit trail cannot be edited through any role.
-- ============================================================


-- ============================================================
-- Application service (audit screen: snapshot / as-of query)
-- ============================================================

GRANT SELECT ON `{{TARGET_DB}}`.DocumentHistory
TO 'document_portal_app';

GRANT SELECT ON `{{TARGET_DB}}`.DocumentVersionHistory
TO 'document_portal_app';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowHistory
TO 'document_portal_app';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowStepHistory
TO 'document_portal_app';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowParticipantHistory
TO 'document_portal_app';


-- ============================================================
-- Auditor
-- ============================================================

GRANT SELECT ON `{{TARGET_DB}}`.DocumentHistory
TO 'document_portal_auditor';

GRANT SELECT ON `{{TARGET_DB}}`.DocumentVersionHistory
TO 'document_portal_auditor';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowHistory
TO 'document_portal_auditor';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowStepHistory
TO 'document_portal_auditor';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowParticipantHistory
TO 'document_portal_auditor';


-- ============================================================
-- Administrative role (read only, like everyone else)
-- ============================================================

GRANT SELECT ON `{{TARGET_DB}}`.DocumentHistory
TO 'document_portal_admin';

GRANT SELECT ON `{{TARGET_DB}}`.DocumentVersionHistory
TO 'document_portal_admin';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowHistory
TO 'document_portal_admin';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowStepHistory
TO 'document_portal_admin';

GRANT SELECT ON `{{TARGET_DB}}`.WorkflowParticipantHistory
TO 'document_portal_admin';

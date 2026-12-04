-- ============================================================
-- File:
-- database/03_security/080_allowed_transitions_ui_metadata_grants.sql
--
-- Project: Document Workflow and E-signing Portal
--
-- Purpose:
--   02_programability/160_allowed_transitions_ui_metadata.sql
--   drops and re-creates sp_get_allowed_workflow_transitions, which
--   removes its routine-level privileges. Restore them exactly as
--   granted in 030_workflow_metadata_grants.sql.
--
--   sp_transition_workflow is still NOT granted to the
--   application role: it remains an internal choke point.
-- ============================================================

GRANT EXECUTE ON PROCEDURE
    `{{TARGET_DB}}`.sp_get_allowed_workflow_transitions
TO 'document_portal_app';

GRANT EXECUTE ON PROCEDURE
    `{{TARGET_DB}}`.sp_get_allowed_workflow_transitions
TO 'document_portal_admin';

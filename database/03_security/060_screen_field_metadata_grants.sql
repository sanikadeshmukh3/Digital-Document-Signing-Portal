-- ============================================================
-- File: database/03_security/060_screen_field_metadata_grants.sql
-- Project: Document Workflow and E-signing Portal
--
-- Migration: 036
-- Schema Version: 1.5.0 - Metadata-driven forms
--
-- Purpose:
--   The application reads screen metadata only through the
--   form service and validation function. The administrator
--   maintains the metadata (adding a field is an INSERT).
--
--   sp_assert_screen_field_rules is NOT granted: only the
--   ScreenFieldMetadata triggers call it, with definer rights.
-- ============================================================


-- ------------------------------------------------------------
-- Application: build forms + validate submitted values
-- ------------------------------------------------------------

GRANT EXECUTE ON PROCEDURE `{{TARGET_DB}}`.sp_get_screen_fields
TO 'document_portal_app';

GRANT EXECUTE ON FUNCTION `{{TARGET_DB}}`.fn_validate_screen_field
TO 'document_portal_app';


-- ------------------------------------------------------------
-- Administrator: maintains screen metadata
-- ------------------------------------------------------------

GRANT SELECT, INSERT, UPDATE
ON `{{TARGET_DB}}`.ScreenFieldMetadata
TO 'document_portal_admin';

GRANT EXECUTE ON PROCEDURE `{{TARGET_DB}}`.sp_get_screen_fields
TO 'document_portal_admin';

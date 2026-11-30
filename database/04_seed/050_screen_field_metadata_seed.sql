-- ============================================================
-- File: database/04_seed/050_screen_field_metadata_seed.sql
-- Project: Document Workflow and E-signing Portal
--
-- Migration: 034
-- Schema Version: 1.5.0 - Metadata-driven forms
--
-- Purpose:
--   1. Two new indicator domains in ReferenceData:
--        SCREEN      the data-entry screens the GUI can build
--        INPUT_TYPE  the kinds of form control
--   2. The field metadata for three screens. Each screen maps
--      onto an existing stored procedure, and each FieldCode
--      onto one of that procedure's parameters:
--
--        CREATE_DOCUMENT   -> Document insert
--        RECORD_APPROVAL   -> sp_record_approval_decision
--        RECORD_SIGNATURE  -> sp_record_signature
--
-- Adding a screen or a field later is an INSERT here, with no
-- GUI, service or schema change.
--
-- Re-run safe: ON DUPLICATE KEY UPDATE no-ops against
-- UNIQUE (DomainName, Code) and UNIQUE (ScreenCode, FieldCode).
-- ============================================================

START TRANSACTION;

-- ------------------------------------------------------------
-- 1. Indicator domains
-- ------------------------------------------------------------

INSERT INTO ReferenceData
    (DomainName, Code, DisplayName, Description, DisplayOrder)
VALUES
    -- SCREEN  (ScreenFieldMetadata.ScreenCode)
    -- DisplayName is the screen title shown by the GUI.
    ('SCREEN', 'CREATE_DOCUMENT',
     'Create Document', 'Register a new business document.', 10),
    ('SCREEN', 'RECORD_APPROVAL',
     'Record Approval Decision', 'Approve or reject an assigned approval step.', 20),
    ('SCREEN', 'RECORD_SIGNATURE',
     'Sign Document', 'Execute an assigned signature.', 30),

    -- INPUT_TYPE  (ScreenFieldMetadata.InputType)
    -- The GUI maps each code to one kind of HTML control.
    -- SELECT is the only type that draws its options from an
    -- indicator.
    ('INPUT_TYPE', 'TEXT',
     'Text Box', 'Single-line text input.', 10),
    ('INPUT_TYPE', 'TEXTAREA',
     'Text Area', 'Multi-line text input.', 20),
    ('INPUT_TYPE', 'SELECT',
     'Drop-down List', 'Options come from sp_get_indicator_values(IndicatorName).', 30),
    ('INPUT_TYPE', 'DATE',
     'Date Picker', 'Calendar date input.', 40)

ON DUPLICATE KEY UPDATE
    -- No-op on re-run: keep any later admin changes.
    ReferenceDataID = ReferenceDataID;


-- ------------------------------------------------------------
-- 2. Screen field metadata
-- ------------------------------------------------------------

INSERT INTO ScreenFieldMetadata
    (ScreenCode, FieldCode, FieldLabel, InputType, IndicatorName,
     RequiredFlag, ReadOnlyFlag, MinLength, MaxLength, HelpText,
     DisplayOrder)
VALUES
    -- --------------------------------------------------------
    -- CREATE_DOCUMENT
    -- --------------------------------------------------------
    ('CREATE_DOCUMENT', 'title', 'Document Title', 'TEXT', NULL,
     TRUE, FALSE, 1, 255,
     'A short name people will recognise.', 10),

    ('CREATE_DOCUMENT', 'businessDescription', 'Business Description', 'TEXTAREA', NULL,
     FALSE, FALSE, NULL, 2000,
     'What the document is for.', 20),

    ('CREATE_DOCUMENT', 'classification', 'Classification', 'SELECT', 'DOCUMENT_CLASSIFICATION',
     TRUE, FALSE, NULL, NULL,
     'Who may see this document.', 30),

    -- --------------------------------------------------------
    -- RECORD_APPROVAL  (sp_record_approval_decision)
    -- --------------------------------------------------------
    ('RECORD_APPROVAL', 'decision', 'Decision', 'SELECT', 'APPROVAL_DECISION',
     TRUE, FALSE, NULL, NULL,
     'Approve or reject this step.', 10),

    ('RECORD_APPROVAL', 'comments', 'Comments', 'TEXTAREA', NULL,
     FALSE, FALSE, NULL, 2000,
     NULL, 20),

    ('RECORD_APPROVAL', 'rejectionReason', 'Rejection Reason', 'TEXTAREA', NULL,
     FALSE, FALSE, NULL, 500,
     'Required by the approval procedure when rejecting.', 30),

    -- --------------------------------------------------------
    -- RECORD_SIGNATURE  (sp_record_signature)
    -- --------------------------------------------------------
    ('RECORD_SIGNATURE', 'signatureMethod', 'Signature Method', 'SELECT', 'SIGNATURE_METHOD',
     TRUE, FALSE, NULL, NULL,
     NULL, 10),

    ('RECORD_SIGNATURE', 'signatureReference', 'Type Your Full Legal Name', 'TEXT', NULL,
     TRUE, FALSE, 2, 255,
     'Your typed name is your simulated electronic signature.', 20)

ON DUPLICATE KEY UPDATE
    ScreenFieldMetadataID = ScreenFieldMetadataID;

COMMIT;

-- ============================================================
-- File: database/01_schema/100_screen_field_metadata_schema.sql
-- Project: Document Workflow and E-signing Portal
--
-- Migration: 033
-- Schema Version: 1.5.0 - Metadata-driven forms
--
-- Purpose:
--   Describe each data-entry screen's fields as DATA, so the
--   GUI builds its forms (and the service validates submitted
--   values) from this table instead of hard-coding them
--   screen-by-screen.
--
--   One row = one field on one screen:
--     ScreenCode     which screen    (indicator SCREEN)
--     FieldCode      stable field key the GUI submits
--     FieldLabel     label shown to the user (free to change)
--     InputType      kind of control (indicator INPUT_TYPE)
--     IndicatorName  for SELECT fields: the ReferenceData
--                    domain whose values fill the drop-down
--     RequiredFlag / ReadOnlyFlag / MinLength / MaxLength
--                    validation rules
--     DisplayOrder   field order on the screen
--     IsActive       FALSE hides the field without deleting it
--
-- Domains are NOT hard-coded here:
--   ScreenCode and InputType are validated against ReferenceData
--   (SCREEN, INPUT_TYPE) and IndicatorName against existing
--   ReferenceData domains, by the triggers in
--   02_programability/140_screen_field_metadata_programmability.sql.
--   The CHECK constraints below only test shape (not blank,
--   min <= max), never a list of allowed values.
--
-- Re-run safe: CREATE TABLE IF NOT EXISTS.
-- ============================================================

CREATE TABLE IF NOT EXISTS ScreenFieldMetadata (
    ScreenFieldMetadataID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Indicator SCREEN (ReferenceData.Code).
    ScreenCode VARCHAR(50) NOT NULL,

    -- Stable key the GUI submits back (e.g. signatureMethod).
    FieldCode VARCHAR(64) NOT NULL,

    FieldLabel VARCHAR(100) NOT NULL,

    -- Indicator INPUT_TYPE (ReferenceData.Code).
    InputType VARCHAR(50) NOT NULL,

    -- A ReferenceData.DomainName. Required for SELECT fields,
    -- NULL for every other input type.
    IndicatorName VARCHAR(50) NULL,

    RequiredFlag BOOLEAN NOT NULL DEFAULT FALSE,

    ReadOnlyFlag BOOLEAN NOT NULL DEFAULT FALSE,

    MinLength INT UNSIGNED NULL,

    MaxLength INT UNSIGNED NULL,

    HelpText VARCHAR(255) NULL,

    DisplayOrder INT UNSIGNED NOT NULL DEFAULT 0,

    IsActive BOOLEAN NOT NULL DEFAULT TRUE,

    CreatedDateTime DATETIME NOT NULL
        DEFAULT CURRENT_TIMESTAMP,

    UpdatedDateTime DATETIME NOT NULL
        DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,

    CONSTRAINT pk_ScreenFieldMetadata
        PRIMARY KEY (ScreenFieldMetadataID),

    -- A field appears once per screen.
    CONSTRAINT uq_ScreenFieldMetadata_ScreenField
        UNIQUE (ScreenCode, FieldCode),

    CONSTRAINT chk_ScreenFieldMetadata_FieldCode_NotBlank
        CHECK (TRIM(FieldCode) <> ''),

    CONSTRAINT chk_ScreenFieldMetadata_FieldLabel_NotBlank
        CHECK (TRIM(FieldLabel) <> ''),

    CONSTRAINT chk_ScreenFieldMetadata_LengthRange
        CHECK (MinLength IS NULL
               OR MaxLength IS NULL
               OR MinLength <= MaxLength),

    -- Serves sp_get_screen_fields: one screen's active fields
    -- in display order.
    INDEX idx_ScreenFieldMetadata_Screen_Active_Order
        (ScreenCode, IsActive, DisplayOrder)
);

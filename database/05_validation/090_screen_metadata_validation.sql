-- ============================================================
-- File: database/05_validation/090_screen_metadata_validation.sql
-- Project: Document Workflow and E-signing Portal
--
-- Purpose:
--   Build-time checks for schema 1.5.0 (metadata-driven forms).
--   Fails the build (SIGNAL 45000) if:
--     - ScreenFieldMetadata or its routines/triggers are missing
--     - any metadata row points at an unknown or retired SCREEN
--       or INPUT_TYPE, or at an indicator with no active values
--     - a SELECT field has no indicator, or another field has one
--     - an active screen has no active fields
--     - the form service / validation function misbehave
--
-- Seeded rows are inserted before the triggers exist (seed runs
-- before programmability), so this script is what proves the
-- seed itself is valid.
-- ============================================================

DELIMITER $$

DROP PROCEDURE IF EXISTS sp__validate_screen_metadata $$

CREATE PROCEDURE sp__validate_screen_metadata()
BEGIN
    DECLARE v_count INT;

    -- ----- 1. Objects -----
    SELECT COUNT(*) INTO v_count
    FROM information_schema.TABLES
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_TYPE = 'BASE TABLE'
      AND TABLE_NAME = 'ScreenFieldMetadata';
    IF v_count <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: table ScreenFieldMetadata is missing.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM information_schema.ROUTINES
    WHERE ROUTINE_SCHEMA = DATABASE()
      AND ROUTINE_NAME IN (
          'sp_get_screen_fields',
          'fn_validate_screen_field',
          'sp_assert_screen_field_rules');
    IF v_count <> 3 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: not all 3 screen metadata routines are present.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM information_schema.TRIGGERS
    WHERE TRIGGER_SCHEMA = DATABASE()
      AND TRIGGER_NAME IN (
          'trg_ScreenFieldMetadata_ValidateInsert',
          'trg_ScreenFieldMetadata_ValidateUpdate');
    IF v_count <> 2 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: ScreenFieldMetadata triggers are missing.';
    END IF;

    -- ----- 2. Every row uses an active SCREEN and INPUT_TYPE -----
    SELECT COUNT(*) INTO v_count
    FROM ScreenFieldMetadata
    WHERE IsActive = TRUE
      AND (NOT fn_is_indicator_member('SCREEN', ScreenCode)
           OR NOT fn_is_indicator_member('INPUT_TYPE', InputType));
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: an active field uses an unknown or retired SCREEN or INPUT_TYPE.';
    END IF;

    -- ----- 3. SELECT <-> IndicatorName rule -----
    SELECT COUNT(*) INTO v_count
    FROM ScreenFieldMetadata
    WHERE (InputType = 'SELECT' AND IndicatorName IS NULL)
       OR (InputType <> 'SELECT' AND IndicatorName IS NOT NULL);
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: SELECT fields need an IndicatorName and other fields must not have one.';
    END IF;

    -- ----- 4. Every drop-down has at least one active option -----
    SELECT COUNT(*) INTO v_count
    FROM ScreenFieldMetadata sf
    WHERE sf.IsActive = TRUE
      AND sf.IndicatorName IS NOT NULL
      AND NOT EXISTS (
          SELECT 1
          FROM ReferenceData rd
          WHERE rd.DomainName = sf.IndicatorName
            AND rd.IsActive = TRUE);
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: a drop-down field has no active indicator values.';
    END IF;

    -- ----- 5. Every active screen has at least one active field -----
    SELECT COUNT(*) INTO v_count
    FROM ReferenceData scr
    WHERE scr.DomainName = 'SCREEN'
      AND scr.IsActive = TRUE
      AND NOT EXISTS (
          SELECT 1
          FROM ScreenFieldMetadata sf
          WHERE sf.ScreenCode = scr.Code
            AND sf.IsActive = TRUE);
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: an active SCREEN has no active fields.';
    END IF;

    -- ----- 6. Validation function smoke checks -----
    IF fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'TYPED_NAME') IS NOT NULL
       OR fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'NOT_A_METHOD') IS NULL
       OR fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', NULL) IS NULL
       OR fn_validate_screen_field('RECORD_SIGNATURE', 'noSuchField', 'x') IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen metadata validation failed: fn_validate_screen_field returned an unexpected result.';
    END IF;

    SELECT 'SCREEN METADATA VALIDATION PASSED: form metadata is complete and consistent.' AS Result;
END $$

DELIMITER ;

CALL sp__validate_screen_metadata();

DROP PROCEDURE sp__validate_screen_metadata;


-- Smoke test: the form service returns the signature screen.
CALL sp_get_screen_fields('RECORD_SIGNATURE');

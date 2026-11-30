-- ============================================================
-- File: database/02_programability/140_screen_field_metadata_programmability.sql
-- Project: Document Workflow and E-signing Portal
--
-- Migration: 035
-- Schema Version: 1.5.0 - Metadata-driven forms
--
-- Purpose:
--   FORM SERVICE (one generic call for every screen)
--     sp_get_screen_fields(screen)
--       The active fields of one screen, in DisplayOrder, plus
--       the screen title. For SELECT fields the GUI then calls
--       sp_get_indicator_values(IndicatorName) for the options.
--
--   VALIDATION FROM METADATA (no per-screen rules in code)
--     fn_validate_screen_field(screen, field, value)
--       NULL when the value is acceptable, otherwise a message
--       built from the field's metadata (required, read-only,
--       min/max length, drop-down membership).
--
--   METADATA INTEGRITY
--     sp_assert_screen_field_rules    shared cross-column rules
--     trg_ScreenFieldMetadata_ValidateInsert / _ValidateUpdate
--       ScreenCode must be a SCREEN value, InputType an
--       INPUT_TYPE value, IndicatorName an existing domain.
--       SELECT fields must name an indicator, other fields
--       must not.
--
-- Note on the literal 'SELECT':
--   Codes are the stable part of an indicator value (see
--   01_schema/080_indicator_value_schema.sql), so behaviour may
--   key off a code. The list of input types still lives only in
--   ReferenceData.
--
-- Not stamped in DatabaseObjectVersion: new objects only.
-- ============================================================

DELIMITER //

-- ============================================================
-- 1. Form service
-- ============================================================

DROP PROCEDURE IF EXISTS sp_get_screen_fields//

CREATE PROCEDURE sp_get_screen_fields (
    IN p_screen_code VARCHAR(50)
)
READS SQL DATA
BEGIN
    DECLARE v_msg VARCHAR(255);

    IF NOT fn_is_indicator_member('SCREEN', p_screen_code) THEN
        SET v_msg = LEFT(CONCAT(
            'Unknown screen: ', COALESCE(p_screen_code, 'NULL')
        ), 128);
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = v_msg;
    END IF;

    SELECT
        sf.ScreenCode,
        scr.DisplayName AS ScreenTitle,
        sf.FieldCode,
        sf.FieldLabel,
        sf.InputType,
        sf.IndicatorName,
        sf.RequiredFlag,
        sf.ReadOnlyFlag,
        sf.MinLength,
        sf.MaxLength,
        sf.HelpText,
        sf.DisplayOrder
    FROM ScreenFieldMetadata sf
    JOIN ReferenceData scr
        ON scr.DomainName = 'SCREEN'
       AND scr.Code = sf.ScreenCode
    WHERE sf.ScreenCode = p_screen_code
      AND sf.IsActive = TRUE
    ORDER BY sf.DisplayOrder, sf.FieldCode;
END//


-- ============================================================
-- 2. Validation from metadata
-- ============================================================

DROP FUNCTION IF EXISTS fn_validate_screen_field//

CREATE FUNCTION fn_validate_screen_field (
    p_screen_code VARCHAR(50),
    p_field_code VARCHAR(64),
    p_value TEXT
)
RETURNS VARCHAR(255)
READS SQL DATA
BEGIN
    DECLARE v_found BOOLEAN DEFAULT FALSE;
    DECLARE v_label VARCHAR(100);
    DECLARE v_indicator VARCHAR(50);
    DECLARE v_required BOOLEAN;
    DECLARE v_read_only BOOLEAN;
    DECLARE v_min INT UNSIGNED;
    DECLARE v_max INT UNSIGNED;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_found = FALSE;

    SELECT TRUE, FieldLabel, IndicatorName, RequiredFlag,
           ReadOnlyFlag, MinLength, MaxLength
    INTO v_found, v_label, v_indicator, v_required,
         v_read_only, v_min, v_max
    FROM ScreenFieldMetadata
    WHERE ScreenCode = p_screen_code
      AND FieldCode = p_field_code
      AND IsActive = TRUE
    LIMIT 1;

    IF NOT v_found THEN
        RETURN LEFT(CONCAT('Unknown field: ',
            COALESCE(p_screen_code, 'NULL'), '.',
            COALESCE(p_field_code, 'NULL')), 255);
    END IF;

    -- Empty input
    IF p_value IS NULL OR TRIM(p_value) = '' THEN
        IF v_required THEN
            RETURN CONCAT(v_label, ' is required.');
        END IF;
        RETURN NULL;
    END IF;

    IF v_read_only THEN
        RETURN CONCAT(v_label, ' is read-only.');
    END IF;

    -- Drop-down: the value must be an active indicator value
    IF v_indicator IS NOT NULL
       AND NOT fn_is_indicator_member(v_indicator, p_value) THEN
        RETURN LEFT(CONCAT(v_label, ': ''', p_value,
            ''' is not a valid choice.'), 255);
    END IF;

    IF v_min IS NOT NULL AND CHAR_LENGTH(p_value) < v_min THEN
        RETURN CONCAT(v_label, ' must be at least ', v_min, ' characters.');
    END IF;

    IF v_max IS NOT NULL AND CHAR_LENGTH(p_value) > v_max THEN
        RETURN CONCAT(v_label, ' must be at most ', v_max, ' characters.');
    END IF;

    RETURN NULL;
END//


-- ============================================================
-- 3. Metadata integrity
-- ============================================================

DROP PROCEDURE IF EXISTS sp_assert_screen_field_rules//

CREATE PROCEDURE sp_assert_screen_field_rules (
    IN p_input_type VARCHAR(50),
    IN p_indicator_name VARCHAR(50)
)
READS SQL DATA
BEGIN
    DECLARE v_msg VARCHAR(255);

    IF p_input_type = 'SELECT' AND p_indicator_name IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen field violation: a SELECT field must name an IndicatorName.';
    END IF;

    IF p_input_type <> 'SELECT' AND p_indicator_name IS NOT NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Screen field violation: only SELECT fields may name an IndicatorName.';
    END IF;

    IF p_indicator_name IS NOT NULL AND NOT EXISTS (
        SELECT 1
        FROM ReferenceData
        WHERE DomainName = p_indicator_name
    ) THEN
        SET v_msg = LEFT(CONCAT(
            'Screen field violation: unknown indicator ', p_indicator_name
        ), 128);
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = v_msg;
    END IF;
END//


DROP TRIGGER IF EXISTS trg_ScreenFieldMetadata_ValidateInsert//

CREATE TRIGGER trg_ScreenFieldMetadata_ValidateInsert
BEFORE INSERT ON ScreenFieldMetadata
FOR EACH ROW
BEGIN
    CALL sp_assert_indicator_code(NEW.ScreenCode, 'SCREEN',
        'ScreenFieldMetadata.ScreenCode');

    CALL sp_assert_indicator_code(NEW.InputType, 'INPUT_TYPE',
        'ScreenFieldMetadata.InputType');

    CALL sp_assert_screen_field_rules(NEW.InputType, NEW.IndicatorName);
END//


-- UPDATE re-checks membership only for changed columns, so a
-- label can still be edited after a screen or input type is
-- retired. The cross-column rules are always checked.
DROP TRIGGER IF EXISTS trg_ScreenFieldMetadata_ValidateUpdate//

CREATE TRIGGER trg_ScreenFieldMetadata_ValidateUpdate
BEFORE UPDATE ON ScreenFieldMetadata
FOR EACH ROW
BEGIN
    IF NOT (NEW.ScreenCode <=> OLD.ScreenCode) THEN
        CALL sp_assert_indicator_code(NEW.ScreenCode, 'SCREEN',
            'ScreenFieldMetadata.ScreenCode');
    END IF;

    IF NOT (NEW.InputType <=> OLD.InputType) THEN
        CALL sp_assert_indicator_code(NEW.InputType, 'INPUT_TYPE',
            'ScreenFieldMetadata.InputType');
    END IF;

    CALL sp_assert_screen_field_rules(NEW.InputType, NEW.IndicatorName);
END//

DELIMITER ;

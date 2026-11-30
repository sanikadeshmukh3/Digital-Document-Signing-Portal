-- ============================================================================
-- File:     database/06_demo_tests/120_screen_metadata_demo.sql
-- Project:  Document Workflow and E-signing Portal
-- Database: MySQL 8.x  (schema 1.5.0 or later)
-- ============================================================================
--
-- PURPOSE
--   Demonstrate metadata-driven forms: screens and validation rules come
--   from ScreenFieldMetadata + ReferenceData, not from per-screen code.
--
-- WHAT THIS FILE PROVES
--   Part 1  The form          sp_get_screen_fields returns a screen's fields,
--                             labels, input types and rules.
--   Part 2  New option        ONE INSERT into ReferenceData adds a signature
--                             method. The drop-down service returns it and
--                             validation accepts it. Zero code changes.
--   Part 3  New field         ONE INSERT into ScreenFieldMetadata adds a field
--                             to the screen. IsActive = FALSE hides it again.
--   Part 4  Validation        fn_validate_screen_field enforces required,
--                             length and drop-down rules from the metadata.
--   Part 5  Bad metadata      Unknown screens, input types and indicators are
--                             rejected, and SELECT fields must name a list.
--   Part 6  Cleanup           Demo rows removed; script is re-runnable.
--
-- HOW TO RUN
--   mysql -u <user> -p <database> < database/06_demo_tests/120_screen_metadata_demo.sql
--   Every check writes PASS/FAIL to the scoreboard printed at the end.
--
-- IMPORTANT
--   - Negative tests run inside START TRANSACTION ... ROLLBACK.
--   - Demo rows are tagged with the marker 'SFM-DEMO' and removed in Part 6.
--   - This file is NOT part of the normal build manifest.
-- ============================================================================


-- ============================================================================
-- SESSION SETUP
-- ============================================================================

DROP TEMPORARY TABLE IF EXISTS sfm_results;
CREATE TEMPORARY TABLE sfm_results (
    seq        INT AUTO_INCREMENT PRIMARY KEY,
    area       VARCHAR(20),
    test_name  VARCHAR(200),
    result     VARCHAR(4),
    detail     TEXT
);


-- ============================================================================
-- HELPER PROCEDURES  (test plumbing; dropped at the end)
-- ============================================================================

DELIMITER $$

DROP PROCEDURE IF EXISTS sp__sfm_check $$
CREATE PROCEDURE sp__sfm_check(IN p_area VARCHAR(20), IN p_name VARCHAR(200),
                               IN p_pass BOOLEAN, IN p_detail TEXT)
BEGIN
    INSERT INTO sfm_results(area, test_name, result, detail)
    VALUES (p_area, p_name, IF(COALESCE(p_pass, 0), 'PASS', 'FAIL'), p_detail);
    SELECT IF(COALESCE(p_pass, 0), 'PASS', 'FAIL') AS Result,
           p_area AS Area, p_name AS Test, p_detail AS Detail;
END $$

-- NEGATIVE test: PASS only if p_stmt raises an error. Always rolled back.
DROP PROCEDURE IF EXISTS sp__sfm_expect_reject $$
CREATE PROCEDURE sp__sfm_expect_reject(IN p_area VARCHAR(20), IN p_name VARCHAR(200),
                                       IN p_stmt TEXT)
BEGIN
    DECLARE v_rejected BOOLEAN DEFAULT FALSE;
    DECLARE v_msg TEXT DEFAULT NULL;

    START TRANSACTION;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
            SET v_rejected = TRUE;
        END;

        SET @sfm_stmt = p_stmt;
        PREPARE sfm_s FROM @sfm_stmt;
        EXECUTE sfm_s;
        DEALLOCATE PREPARE sfm_s;
    END;
    ROLLBACK;

    CALL sp__sfm_check(p_area, p_name, v_rejected,
        IF(v_rejected, CONCAT('Rejected: ', v_msg),
                       'NOT rejected - the write was accepted (rolled back).'));
END $$

DROP PROCEDURE IF EXISTS sp__sfm_cleanup $$
CREATE PROCEDURE sp__sfm_cleanup()
BEGIN
    DELETE FROM ScreenFieldMetadata
    WHERE HelpText = 'SFM-DEMO';

    DELETE FROM ReferenceData
    WHERE Description = 'SFM-DEMO';
END $$

DELIMITER ;

-- Remove leftovers if a previous run was interrupted.
CALL sp__sfm_cleanup();


-- ============================================================================
-- PART 1 - THE FORM COMES FROM METADATA
-- ============================================================================

SELECT '=== PART 1: The signature form, built from metadata ===' AS Demo;

CALL sp_get_screen_fields('RECORD_SIGNATURE');

CALL sp__sfm_check('FORM', 'RECORD_SIGNATURE has 2 active fields',
    (SELECT COUNT(*) FROM ScreenFieldMetadata
     WHERE ScreenCode = 'RECORD_SIGNATURE' AND IsActive = TRUE) = 2,
    'signatureMethod (SELECT) and signatureReference (TEXT)');

CALL sp__sfm_check('FORM', 'signatureMethod drop-down is fed by SIGNATURE_METHOD',
    (SELECT IndicatorName FROM ScreenFieldMetadata
     WHERE ScreenCode = 'RECORD_SIGNATURE' AND FieldCode = 'signatureMethod')
        = 'SIGNATURE_METHOD',
    'The GUI calls sp_get_indicator_values(IndicatorName) for the options');

SELECT '--- Drop-down options BEFORE ---' AS Demo;
CALL sp_get_indicator_values('SIGNATURE_METHOD');

SET @sfm_options_before = (SELECT COUNT(*) FROM vw_IndicatorValue
                           WHERE IndicatorName = 'SIGNATURE_METHOD' AND IsActive = TRUE);


-- ============================================================================
-- PART 2 - ONE INSERT ADDS A DROP-DOWN OPTION
-- ============================================================================

SELECT '=== PART 2: One INSERT adds a signature method ===' AS Demo;

INSERT INTO ReferenceData (DomainName, Code, DisplayName, Description, DisplayOrder)
VALUES ('SIGNATURE_METHOD', 'DRAWN', 'Drawn Signature', 'SFM-DEMO', 20);

SELECT '--- Drop-down options AFTER ---' AS Demo;
CALL sp_get_indicator_values('SIGNATURE_METHOD');

CALL sp__sfm_check('NEW OPTION', 'Drop-down returns one more option',
    (SELECT COUNT(*) FROM vw_IndicatorValue
     WHERE IndicatorName = 'SIGNATURE_METHOD' AND IsActive = TRUE)
        = @sfm_options_before + 1,
    'DRAWN appears with no procedure, service or GUI change');

CALL sp__sfm_check('NEW OPTION', 'Validation accepts the new option',
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'DRAWN') IS NULL,
    'fn_validate_screen_field reads the same table');


-- ============================================================================
-- PART 3 - ONE INSERT ADDS A FIELD
-- ============================================================================

SELECT '=== PART 3: One INSERT adds a field to the screen ===' AS Demo;

INSERT INTO ScreenFieldMetadata
    (ScreenCode, FieldCode, FieldLabel, InputType, IndicatorName,
     RequiredFlag, MaxLength, HelpText, DisplayOrder)
VALUES
    ('RECORD_SIGNATURE', 'signerJobTitle', 'Job Title', 'TEXT', NULL,
     FALSE, 100, 'SFM-DEMO', 30);

CALL sp_get_screen_fields('RECORD_SIGNATURE');

CALL sp__sfm_check('NEW FIELD', 'Screen now has 3 active fields',
    (SELECT COUNT(*) FROM ScreenFieldMetadata
     WHERE ScreenCode = 'RECORD_SIGNATURE' AND IsActive = TRUE) = 3,
    'signerJobTitle added by data alone');

UPDATE ScreenFieldMetadata
SET IsActive = FALSE
WHERE ScreenCode = 'RECORD_SIGNATURE' AND FieldCode = 'signerJobTitle';

CALL sp__sfm_check('NEW FIELD', 'IsActive = FALSE hides the field again',
    (SELECT COUNT(*) FROM ScreenFieldMetadata
     WHERE ScreenCode = 'RECORD_SIGNATURE' AND IsActive = TRUE) = 2
    AND fn_validate_screen_field('RECORD_SIGNATURE', 'signerJobTitle', 'x') IS NOT NULL,
    'Hidden field is no longer offered or accepted');


-- ============================================================================
-- PART 4 - VALIDATION RULES COME FROM METADATA
-- ============================================================================

SELECT '=== PART 4: Validation from metadata ===' AS Demo;

SELECT
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', NULL)       AS MissingRequired,
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', 'A')        AS TooShort,
    fn_validate_screen_field('CREATE_DOCUMENT',  'title', REPEAT('x', 256))        AS TooLong,
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'FINGERPRINT') AS BadChoice,
    fn_validate_screen_field('CREATE_DOCUMENT',  'businessDescription', NULL)      AS OptionalEmpty;

CALL sp__sfm_check('VALIDATION', 'Required field left empty is rejected',
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', NULL) IS NOT NULL,
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', NULL));

CALL sp__sfm_check('VALIDATION', 'Value shorter than MinLength is rejected',
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', 'A') IS NOT NULL,
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', 'A'));

CALL sp__sfm_check('VALIDATION', 'Value longer than MaxLength is rejected',
    fn_validate_screen_field('CREATE_DOCUMENT', 'title', REPEAT('x', 256)) IS NOT NULL,
    fn_validate_screen_field('CREATE_DOCUMENT', 'title', REPEAT('x', 256)));

CALL sp__sfm_check('VALIDATION', 'Value not in the drop-down list is rejected',
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'FINGERPRINT') IS NOT NULL,
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureMethod', 'FINGERPRINT'));

CALL sp__sfm_check('VALIDATION', 'Good values and empty optional fields pass',
    fn_validate_screen_field('RECORD_SIGNATURE', 'signatureReference', 'Olivia Brooks') IS NULL
    AND fn_validate_screen_field('CREATE_DOCUMENT', 'classification', 'INTERNAL') IS NULL
    AND fn_validate_screen_field('CREATE_DOCUMENT', 'businessDescription', NULL) IS NULL,
    'NULL means valid');


-- ============================================================================
-- PART 5 - BAD METADATA IS REJECTED
-- ============================================================================

SELECT '=== PART 5: Bad metadata is rejected ===' AS Demo;

CALL sp__sfm_expect_reject('BAD METADATA', 'Unknown input type',
    'INSERT INTO ScreenFieldMetadata (ScreenCode, FieldCode, FieldLabel, InputType)
     VALUES (''RECORD_SIGNATURE'', ''x1'', ''X'', ''SLIDER'')');

CALL sp__sfm_expect_reject('BAD METADATA', 'Unknown screen',
    'INSERT INTO ScreenFieldMetadata (ScreenCode, FieldCode, FieldLabel, InputType)
     VALUES (''NO_SUCH_SCREEN'', ''x1'', ''X'', ''TEXT'')');

CALL sp__sfm_expect_reject('BAD METADATA', 'SELECT field without an indicator',
    'INSERT INTO ScreenFieldMetadata (ScreenCode, FieldCode, FieldLabel, InputType)
     VALUES (''RECORD_SIGNATURE'', ''x1'', ''X'', ''SELECT'')');

CALL sp__sfm_expect_reject('BAD METADATA', 'TEXT field with an indicator',
    'INSERT INTO ScreenFieldMetadata (ScreenCode, FieldCode, FieldLabel, InputType, IndicatorName)
     VALUES (''RECORD_SIGNATURE'', ''x1'', ''X'', ''TEXT'', ''SIGNATURE_METHOD'')');

CALL sp__sfm_expect_reject('BAD METADATA', 'SELECT field with an unknown indicator',
    'INSERT INTO ScreenFieldMetadata (ScreenCode, FieldCode, FieldLabel, InputType, IndicatorName)
     VALUES (''RECORD_SIGNATURE'', ''x1'', ''X'', ''SELECT'', ''NO_SUCH_LIST'')');

CALL sp__sfm_expect_reject('BAD METADATA', 'UPDATE to an unknown input type',
    'UPDATE ScreenFieldMetadata SET InputType = ''SLIDER''
     WHERE ScreenCode = ''CREATE_DOCUMENT'' AND FieldCode = ''title''');

CALL sp__sfm_expect_reject('BAD METADATA', 'Form service rejects an unknown screen',
    'CALL sp_get_screen_fields(''NO_SUCH_SCREEN'')');


-- ============================================================================
-- PART 6 - CLEANUP
-- ============================================================================

SELECT '=== PART 6: Cleanup ===' AS Demo;

CALL sp__sfm_cleanup();

CALL sp__sfm_check('CLEANUP', 'All SFM-DEMO rows removed',
    NOT EXISTS (SELECT 1 FROM ScreenFieldMetadata WHERE HelpText = 'SFM-DEMO')
    AND NOT EXISTS (SELECT 1 FROM ReferenceData WHERE Description = 'SFM-DEMO'),
    'ScreenFieldMetadata and ReferenceData demo rows deleted');


-- ============================================================================
-- SCOREBOARD
-- ============================================================================

SELECT '=== SCOREBOARD ===' AS Demo;

SELECT seq, area, test_name, result, detail
FROM sfm_results
ORDER BY seq;

SELECT
    SUM(result = 'PASS') AS Passed,
    SUM(result = 'FAIL') AS Failed,
    IF(SUM(result = 'FAIL') = 0, 'ALL SCREEN METADATA CHECKS PASSED',
                                 'SOME CHECKS FAILED') AS Summary
FROM sfm_results;


-- ============================================================================
-- TEARDOWN
-- ============================================================================

DROP PROCEDURE IF EXISTS sp__sfm_check;
DROP PROCEDURE IF EXISTS sp__sfm_expect_reject;
DROP PROCEDURE IF EXISTS sp__sfm_cleanup;
DROP TEMPORARY TABLE IF EXISTS sfm_results;

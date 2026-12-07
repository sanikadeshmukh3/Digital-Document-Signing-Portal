-- ============================================================
-- File:
-- database/05_validation/110_workflow_performance_index_validation.sql
--
-- Project: Document Workflow and E-signing Portal
--
-- Purpose:
--   Validate that the indexes the GUI's grid and dashboard queries
--   depend on exist with the expected leading columns. Without them
--   those queries silently fall back to full table scans (measured
--   in docs/demo_evidence/performance/).
--
-- Tests:
--   1. idx_Workflow_StartDate_ID        (StartDateTime, WorkflowID)
--   2. idx_Workflow_Status_StartDate_ID (WorkflowStatusID, StartDateTime, WorkflowID)
--   3. idx_Workflow_Status_Completion   (WorkflowStatusID, CompletionDateTime)
--   4. idx_Workflow_Status_Expiration   (WorkflowStatusID, ExpirationDateTime)
--   5. None of them is INVISIBLE (e.g. left over from a
--      with/without-index performance comparison).
-- ============================================================


SELECT
    '=== Workflow Performance Index Validation ==='
    AS ValidationTest;


DELIMITER //

DROP PROCEDURE IF EXISTS sp__validate_workflow_performance_indexes//

CREATE PROCEDURE sp__validate_workflow_performance_indexes()
BEGIN

    DECLARE v_columns VARCHAR(500);
    DECLARE v_count INT;
    DECLARE v_msg VARCHAR(255);
    DECLARE v_done BOOLEAN DEFAULT FALSE;
    DECLARE v_index VARCHAR(64);
    DECLARE v_expected VARCHAR(500);

    DECLARE c_expected CURSOR FOR
        SELECT 'idx_Workflow_StartDate_ID', 'StartDateTime,WorkflowID'
        UNION ALL
        SELECT 'idx_Workflow_Status_StartDate_ID', 'WorkflowStatusID,StartDateTime,WorkflowID'
        UNION ALL
        SELECT 'idx_Workflow_Status_Completion', 'WorkflowStatusID,CompletionDateTime'
        UNION ALL
        SELECT 'idx_Workflow_Status_Expiration', 'WorkflowStatusID,ExpirationDateTime';

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = TRUE;


    -- ========================================================
    -- TESTS 1-4
    -- Each index exists on Workflow with its columns in order.
    -- ========================================================

    OPEN c_expected;

    check_loop: LOOP
        FETCH c_expected INTO v_index, v_expected;
        IF v_done THEN
            LEAVE check_loop;
        END IF;

        SET v_columns = NULL;

        SELECT GROUP_CONCAT(COLUMN_NAME ORDER BY SEQ_IN_INDEX SEPARATOR ',')
        INTO v_columns
        FROM information_schema.STATISTICS
        WHERE TABLE_SCHEMA = DATABASE()
          AND TABLE_NAME = 'Workflow'
          AND INDEX_NAME = v_index;

        -- The NOT FOUND handler can fire on an empty aggregate in
        -- some versions; reset it so the loop keeps going.
        SET v_done = FALSE;

        IF v_columns IS NULL THEN
            SET v_msg = LEFT(CONCAT(
                'Index validation failed: missing index ', v_index, '.'), 128);
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;

        IF LOWER(v_columns) <> LOWER(v_expected) THEN
            SET v_msg = LEFT(CONCAT(
                'Index validation failed: ', v_index,
                ' has columns (', v_columns, ').'), 128);
            SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
        END IF;
    END LOOP;

    CLOSE c_expected;


    -- ========================================================
    -- TEST 5
    -- None of the performance indexes may be INVISIBLE.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_count
    FROM information_schema.STATISTICS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'Workflow'
      AND INDEX_NAME IN (
          'idx_Workflow_StartDate_ID',
          'idx_Workflow_Status_StartDate_ID',
          'idx_Workflow_Status_Completion',
          'idx_Workflow_Status_Expiration'
      )
      AND IS_VISIBLE = 'NO';

    IF v_count > 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Index validation failed: a workflow performance index is INVISIBLE.';
    END IF;

END//

DELIMITER ;


CALL sp__validate_workflow_performance_indexes();

DROP PROCEDURE sp__validate_workflow_performance_indexes;


SELECT
    'Workflow performance indexes present and visible.'
    AS ValidationResult;

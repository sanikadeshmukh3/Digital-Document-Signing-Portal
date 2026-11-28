-- ============================================================
-- File:
-- database/05_validation/080_workflow_grid_paging_tests.sql
--
-- Project:
-- Document Workflow and E-signing Portal
--
-- Purpose:
--   Validate the workflow operational grid and its keyset
--   pagination contract.
--
-- Tests:
--   1. vw_WorkflowGrid is one row per Workflow.
--   2. Page 1 can be retrieved in stable DESC order.
--   3. Page 2 follows the final row of page 1.
--   4. No WorkflowID appears on both pages.
--   5. Page-2 rows are strictly beyond the keyset cursor.
--   6. Status filtering returns only the requested status.
--
-- Note:
--   A deliberately small page size (2) is used so the seeded
--   database can demonstrate multiple pages.
-- ============================================================


SELECT
    '=== Workflow Grid Paging Tests ==='
    AS GridTest;


-- ============================================================
-- TEST 1
-- vw_WorkflowGrid must have exactly one row per Workflow.
-- ============================================================

SELECT
    '=== Test 1: one row per workflow ==='
    AS GridTest;


DELIMITER //

DROP PROCEDURE IF EXISTS sp__validate_workflow_grid_grain//

CREATE PROCEDURE sp__validate_workflow_grid_grain()
BEGIN
    DECLARE v_duplicate_count INT;

    SELECT COUNT(*)
    INTO v_duplicate_count
    FROM (
        SELECT WorkflowID
        FROM vw_WorkflowGrid
        GROUP BY WorkflowID
        HAVING COUNT(*) > 1
    ) duplicate_workflows;

    IF v_duplicate_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Workflow grid test failed: vw_WorkflowGrid contains duplicate WorkflowID rows.';
    END IF;

    SELECT
        'WORKFLOW GRID GRAIN TEST PASSED.'
        AS Result;
END//

DELIMITER ;

CALL sp__validate_workflow_grid_grain();

DROP PROCEDURE sp__validate_workflow_grid_grain;


-- ============================================================
-- TEST 2
-- PAGE 1
-- ============================================================

SELECT
    '=== Test 2: keyset page 1 ==='
    AS GridTest;


DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_page_1;

CREATE TEMPORARY TABLE tmp_workflow_grid_page_1 AS

SELECT
    WorkflowID,
    DocumentID,
    DocumentTitle,
    OwnerUserID,
    OwnerName,
    WorkflowPurposeTypeID,
    WorkflowPurposeCode,
    WorkflowPurposeName,
    WorkflowStatusID,
    WorkflowStatusCode,
    WorkflowStatusName,
    StartDateTime

FROM vw_WorkflowGrid

WHERE StartDateTime IS NOT NULL

ORDER BY
    StartDateTime DESC,
    WorkflowID DESC

LIMIT 2;


SELECT *
FROM tmp_workflow_grid_page_1
ORDER BY
    StartDateTime DESC,
    WorkflowID DESC;


-- ============================================================
-- Page 1 must not be empty.
-- ============================================================

DELIMITER //

DROP PROCEDURE IF EXISTS sp__assert_grid_page_1//

CREATE PROCEDURE sp__assert_grid_page_1()
BEGIN
    DECLARE v_count INT;

    SELECT COUNT(*)
    INTO v_count
    FROM tmp_workflow_grid_page_1;

    IF v_count = 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Workflow grid paging test failed: page 1 returned no rows.';
    END IF;
END//

DELIMITER ;

CALL sp__assert_grid_page_1();

DROP PROCEDURE sp__assert_grid_page_1;


-- ============================================================
-- Derive cursor from the LAST row returned by page 1.
--
-- Since page ordering is DESC, the last row has the smallest
-- (StartDateTime, WorkflowID) pair on that page.
-- ============================================================

SET @grid_cursor_start = (
    SELECT StartDateTime
    FROM tmp_workflow_grid_page_1
    ORDER BY
        StartDateTime ASC,
        WorkflowID ASC
    LIMIT 1
);


SET @grid_cursor_workflow_id = (
    SELECT WorkflowID
    FROM tmp_workflow_grid_page_1
    WHERE StartDateTime = @grid_cursor_start
    ORDER BY WorkflowID ASC
    LIMIT 1
);


SELECT
    @grid_cursor_start
        AS CursorStartDateTime,
    @grid_cursor_workflow_id
        AS CursorWorkflowID;


-- ============================================================
-- TEST 3
-- PAGE 2 using the cursor.
-- ============================================================

SELECT
    '=== Test 3: keyset page 2 ==='
    AS GridTest;


DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_page_2;

CREATE TEMPORARY TABLE tmp_workflow_grid_page_2 AS

SELECT
    WorkflowID,
    DocumentID,
    DocumentTitle,
    OwnerUserID,
    OwnerName,
    WorkflowPurposeTypeID,
    WorkflowPurposeCode,
    WorkflowPurposeName,
    WorkflowStatusID,
    WorkflowStatusCode,
    WorkflowStatusName,
    StartDateTime

FROM vw_WorkflowGrid

WHERE StartDateTime IS NOT NULL

  AND (
         StartDateTime < @grid_cursor_start

      OR (
             StartDateTime = @grid_cursor_start
         AND WorkflowID < @grid_cursor_workflow_id
      )
  )

ORDER BY
    StartDateTime DESC,
    WorkflowID DESC

LIMIT 2;


SELECT *
FROM tmp_workflow_grid_page_2
ORDER BY
    StartDateTime DESC,
    WorkflowID DESC;


-- ============================================================
-- TEST 4
-- No row may occur on both pages.
-- ============================================================

DELIMITER //

DROP PROCEDURE IF EXISTS sp__validate_workflow_grid_pages//

CREATE PROCEDURE sp__validate_workflow_grid_pages()
BEGIN
    DECLARE v_count INT;


    -- --------------------------------------------------------
    -- No duplicate WorkflowID across page 1 and page 2.
    -- --------------------------------------------------------

    SELECT COUNT(*)
    INTO v_count

    FROM tmp_workflow_grid_page_1 p1

    JOIN tmp_workflow_grid_page_2 p2
      ON p2.WorkflowID = p1.WorkflowID;

    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Workflow grid paging test failed: a WorkflowID appears on both page 1 and page 2.';
    END IF;


    -- --------------------------------------------------------
    -- Every page-2 row must be strictly past the cursor.
    -- --------------------------------------------------------

    SELECT COUNT(*)
    INTO v_count

    FROM tmp_workflow_grid_page_2

    WHERE NOT (
           StartDateTime < @grid_cursor_start

        OR (
               StartDateTime = @grid_cursor_start
           AND WorkflowID < @grid_cursor_workflow_id
        )
    );

    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Workflow grid paging test failed: page 2 contains a row at or before the page-1 cursor.';
    END IF;


    SELECT
        'WORKFLOW GRID KEYSET PAGING PASSED.'
        AS Result;

END//

DELIMITER ;


CALL sp__validate_workflow_grid_pages();

DROP PROCEDURE sp__validate_workflow_grid_pages;


-- ============================================================
-- TEST 5
-- Status-filtered grid.
--
-- Pick a status that actually exists in started workflows so
-- the test is not tied to a particular hard-coded ReferenceDataID.
-- ============================================================

SELECT
    '=== Test 5: workflow status filter ==='
    AS GridTest;


SET @grid_status_filter = (
    SELECT WorkflowStatusID
    FROM vw_WorkflowGrid
    WHERE StartDateTime IS NOT NULL
    ORDER BY WorkflowID
    LIMIT 1
);


DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_status_filter;

CREATE TEMPORARY TABLE tmp_workflow_grid_status_filter AS

SELECT
    WorkflowID,
    WorkflowStatusID,
    WorkflowStatusCode,
    DocumentTitle,
    StartDateTime

FROM vw_WorkflowGrid

WHERE StartDateTime IS NOT NULL
  AND WorkflowStatusID = @grid_status_filter

ORDER BY
    StartDateTime DESC,
    WorkflowID DESC

LIMIT 10;


SELECT *
FROM tmp_workflow_grid_status_filter
ORDER BY
    StartDateTime DESC,
    WorkflowID DESC;


-- ============================================================
-- Verify every returned row has the requested status.
-- ============================================================

DELIMITER //

DROP PROCEDURE IF EXISTS sp__validate_workflow_grid_filter//

CREATE PROCEDURE sp__validate_workflow_grid_filter()
BEGIN
    DECLARE v_count INT;

    SELECT COUNT(*)
    INTO v_count

    FROM tmp_workflow_grid_status_filter

    WHERE WorkflowStatusID <> @grid_status_filter;

    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Workflow grid filter test failed: result contains a workflow with the wrong status.';
    END IF;


    SELECT
        'WORKFLOW GRID FILTER TEST PASSED.'
        AS Result;

END//

DELIMITER ;


CALL sp__validate_workflow_grid_filter();

DROP PROCEDURE sp__validate_workflow_grid_filter;


-- ============================================================
-- Cleanup
-- ============================================================

DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_page_1;
DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_page_2;
DROP TEMPORARY TABLE IF EXISTS tmp_workflow_grid_status_filter;


SELECT
    'WORKFLOW GRID PAGING TESTS COMPLETED.'
    AS Result;
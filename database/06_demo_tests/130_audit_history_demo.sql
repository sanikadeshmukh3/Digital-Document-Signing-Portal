-- ============================================================================
-- File:     database/06_demo_tests/130_audit_history_demo.sql
-- Project:  Document Workflow and E-signing Portal
-- Database: MySQL 8.x  (schema 1.6.0 or later)
-- ============================================================================
--
-- PURPOSE
--   Demonstrate the audit trail: temporal history tables, capture triggers,
--   temporal queries and the unified audit grid (vw_AuditGrid).
--   Design: docs/Audit_Trail_Design.md
--
-- WHAT THIS FILE PROVES
--   Part 1  Baseline        Every live record has exactly one current
--                           version (ValidTo IS NULL).
--   Part 2  Capture         One demo Document goes through INSERT, UPDATE,
--                           a no-op UPDATE and DELETE. Each write closes the
--                           old version and opens the new one, and records
--                           who made it (@audit_user_id + USER()).
--   Part 3  Temporal        Full history, as-of and current-version queries.
--   Part 4  Audit grid      One row per changed attribute, NULL -> value
--                           counts, DELETE shows value -> NULL.
--   Part 5  Same txn        A workflow cancellation cascades to its steps and
--                           participants; all of it is captured, and a
--                           ROLLBACK removes the history with the change.
--   Part 6  Append-only     History rows cannot be edited or deleted, and no
--                           role holds INSERT/UPDATE/DELETE on them.
--
-- HOW TO RUN
--   mysql -u <build admin> -p <database> < database/06_demo_tests/130_audit_history_demo.sql
--   Every check writes PASS/FAIL to the scoreboard printed at the end.
--
-- IMPORTANT
--   - History is append-only BY DESIGN, so the demo Document's history rows
--     (ending in a DELETE tombstone) stay behind. That is the point: the
--     record is gone, its audit trail is not. Each run uses a new Document.
--   - Part 5 and the negative tests are rolled back; sample data is unchanged.
--   - This file is NOT part of the normal build manifest.
-- ============================================================================


-- ============================================================================
-- SESSION SETUP
-- ============================================================================

-- MEMORY engine: results survive the ROLLBACKs in Part 5 and Part 6.
DROP TEMPORARY TABLE IF EXISTS aud_results;
CREATE TEMPORARY TABLE aud_results (
    seq        INT AUTO_INCREMENT PRIMARY KEY,
    area       VARCHAR(20),
    test_name  VARCHAR(200),
    result     VARCHAR(4),
    detail     VARCHAR(500)
) ENGINE = MEMORY;


-- ============================================================================
-- HELPER PROCEDURES  (test plumbing; dropped at the end)
-- ============================================================================

DELIMITER $$

DROP PROCEDURE IF EXISTS sp__aud_check $$
CREATE PROCEDURE sp__aud_check(IN p_area VARCHAR(20), IN p_name VARCHAR(200),
                               IN p_pass BOOLEAN, IN p_detail VARCHAR(500))
BEGIN
    INSERT INTO aud_results(area, test_name, result, detail)
    VALUES (p_area, p_name, IF(COALESCE(p_pass, 0), 'PASS', 'FAIL'), p_detail);
    SELECT IF(COALESCE(p_pass, 0), 'PASS', 'FAIL') AS Result,
           p_area AS Area, p_name AS Test, p_detail AS Detail;
END $$

-- NEGATIVE test: PASS only if p_stmt raises an error. Always rolled back.
DROP PROCEDURE IF EXISTS sp__aud_expect_reject $$
CREATE PROCEDURE sp__aud_expect_reject(IN p_area VARCHAR(20), IN p_name VARCHAR(200),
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

        SET @aud_stmt = p_stmt;
        PREPARE aud_s FROM @aud_stmt;
        EXECUTE aud_s;
        DEALLOCATE PREPARE aud_s;
    END;
    ROLLBACK;

    CALL sp__aud_check(p_area, p_name, v_rejected,
        LEFT(IF(v_rejected, CONCAT('Rejected: ', v_msg),
                'NOT rejected - the write was accepted (rolled back).'), 500));
END $$

DELIMITER ;


-- ============================================================================
-- PART 1 - BASELINE: one current version per live record
-- ============================================================================

SELECT '=== PART 1: Baseline ===' AS Demo;

CALL sp__aud_check('BASELINE', 'Every Document has exactly one current version',
    NOT EXISTS (
        SELECT 1 FROM Document d
        WHERE (SELECT COUNT(*) FROM DocumentHistory h
               WHERE h.DocumentID = d.DocumentID AND h.ValidTo IS NULL) <> 1),
    'DocumentHistory ValidTo IS NULL count = 1 for each DocumentID');

CALL sp__aud_check('BASELINE', 'Every DocumentVersion has exactly one current version',
    NOT EXISTS (
        SELECT 1 FROM DocumentVersion d
        WHERE (SELECT COUNT(*) FROM DocumentVersionHistory h
               WHERE h.DocumentVersionID = d.DocumentVersionID AND h.ValidTo IS NULL) <> 1),
    'DocumentVersionHistory');

CALL sp__aud_check('BASELINE', 'Every Workflow has exactly one current version',
    NOT EXISTS (
        SELECT 1 FROM Workflow d
        WHERE (SELECT COUNT(*) FROM WorkflowHistory h
               WHERE h.WorkflowID = d.WorkflowID AND h.ValidTo IS NULL) <> 1),
    'WorkflowHistory');

CALL sp__aud_check('BASELINE', 'Every WorkflowStep has exactly one current version',
    NOT EXISTS (
        SELECT 1 FROM WorkflowStep d
        WHERE (SELECT COUNT(*) FROM WorkflowStepHistory h
               WHERE h.WorkflowStepID = d.WorkflowStepID AND h.ValidTo IS NULL) <> 1),
    'WorkflowStepHistory');

CALL sp__aud_check('BASELINE', 'Every WorkflowParticipant has exactly one current version',
    NOT EXISTS (
        SELECT 1 FROM WorkflowParticipant d
        WHERE (SELECT COUNT(*) FROM WorkflowParticipantHistory h
               WHERE h.WorkflowParticipantID = d.WorkflowParticipantID
                 AND h.ValidTo IS NULL) <> 1),
    'WorkflowParticipantHistory');


-- ============================================================================
-- PART 2 - CAPTURE: INSERT, UPDATE, no-op UPDATE, DELETE on one Document
-- ============================================================================

SELECT '=== PART 2: Capture ===' AS Demo;

-- Valid reference values borrowed from an existing document.
SELECT OwnerUserID, ClassificationID, LifecycleStatusID
INTO @aud_owner, @aud_class, @aud_life
FROM Document ORDER BY DocumentID LIMIT 1;

-- Three different portal users make the three changes.
SELECT MIN(UserID) INTO @aud_user_a FROM `User`;
SELECT MIN(UserID) INTO @aud_user_b FROM `User` WHERE UserID > @aud_user_a;
SELECT MIN(UserID) INTO @aud_user_c FROM `User` WHERE UserID > @aud_user_b;


-- 2a. INSERT by user A
SET @audit_user_id = @aud_user_a;

INSERT INTO Document (Title, BusinessDescription, OwnerUserID,
                      ClassificationID, LifecycleStatusID)
VALUES ('AUDIT-DEMO original title', NULL, @aud_owner, @aud_class, @aud_life);

SET @aud_doc = LAST_INSERT_ID();

CALL sp__aud_check('CAPTURE', 'INSERT opens version 1',
    (SELECT COUNT(*) = 1 AND MAX(ChangeType) = 'INSERT' AND MAX(ValidTo) IS NULL
     FROM DocumentHistory WHERE DocumentID = @aud_doc),
    CONCAT('DocumentID ', @aud_doc, ': 1 row, INSERT, ValidTo NULL'));

CALL sp__aud_check('CAPTURE', 'INSERT records who: @audit_user_id and USER()',
    (SELECT ChangedByUserID = @aud_user_a AND ChangedByDbLogin = USER()
     FROM DocumentHistory WHERE DocumentID = @aud_doc),
    CONCAT('ChangedByUserID = ', @aud_user_a, ', ChangedByDbLogin = ', USER()));


-- 2b. UPDATE by user B (title, and description NULL -> value)
SET @audit_user_id = @aud_user_b;

UPDATE Document
SET Title = 'AUDIT-DEMO corrected title',
    BusinessDescription = 'Added after review'
WHERE DocumentID = @aud_doc;

CALL sp__aud_check('CAPTURE', 'UPDATE closes the old version and opens a new one',
    (SELECT COUNT(*) = 2 AND SUM(ValidTo IS NULL) = 1
     FROM DocumentHistory WHERE DocumentID = @aud_doc),
    '2 versions, exactly 1 current');

CALL sp__aud_check('CAPTURE', 'Closed version ends exactly when the new one starts',
    (SELECT v1.ValidTo = v2.ValidFrom
     FROM DocumentHistory v1
     JOIN DocumentHistory v2
       ON v2.DocumentID = v1.DocumentID AND v2.ChangeType = 'UPDATE'
     WHERE v1.DocumentID = @aud_doc AND v1.ChangeType = 'INSERT'),
    'v1.ValidTo = v2.ValidFrom (no gap, no overlap)');

CALL sp__aud_check('CAPTURE', 'UPDATE version is the new row, by user B',
    (SELECT Title = 'AUDIT-DEMO corrected title' AND ChangedByUserID = @aud_user_b
     FROM DocumentHistory WHERE DocumentID = @aud_doc AND ValidTo IS NULL),
    'Current version holds the new title');


-- 2c. No-op UPDATE: nothing changes, so no new version
UPDATE Document SET Title = Title WHERE DocumentID = @aud_doc;

CALL sp__aud_check('CAPTURE', 'An UPDATE that changes nothing adds no version',
    (SELECT COUNT(*) = 2 FROM DocumentHistory WHERE DocumentID = @aud_doc),
    'Still 2 versions');


-- Remember a moment while version 2 was current, for Part 3.
SELECT ValidFrom INTO @aud_v2_time
FROM DocumentHistory WHERE DocumentID = @aud_doc AND ValidTo IS NULL;

SELECT ValidFrom INTO @aud_v1_time
FROM DocumentHistory WHERE DocumentID = @aud_doc AND ChangeType = 'INSERT';


-- 2d. DELETE by user C
SET @audit_user_id = @aud_user_c;

DELETE FROM Document WHERE DocumentID = @aud_doc;

CALL sp__aud_check('CAPTURE', 'DELETE writes a tombstone and leaves no current version',
    (SELECT COUNT(*) = 3
            AND SUM(ValidTo IS NULL) = 0
            AND SUM(ChangeType = 'DELETE') = 1
     FROM DocumentHistory WHERE DocumentID = @aud_doc),
    '3 versions, none current, 1 DELETE');

CALL sp__aud_check('CAPTURE', 'Tombstone has an empty validity period and records who',
    (SELECT ValidFrom = ValidTo AND ChangedByUserID = @aud_user_c
            AND Title = 'AUDIT-DEMO corrected title'
     FROM DocumentHistory WHERE DocumentID = @aud_doc AND ChangeType = 'DELETE'),
    'ValidFrom = ValidTo, ChangedByUserID = user C, last values kept');

SET @audit_user_id = NULL;


-- ============================================================================
-- PART 3 - TEMPORAL QUERIES
-- ============================================================================

SELECT '=== PART 3: Temporal queries ===' AS Demo;

-- 3a. Full life of one record
SELECT HistoryID, Title, BusinessDescription, ValidFrom, ValidTo,
       ChangeType, ChangedByUserID, ChangedByDbLogin
FROM DocumentHistory
WHERE DocumentID = @aud_doc
ORDER BY ValidFrom, HistoryID;

-- 3b. As of a past moment
CALL sp__aud_check('TEMPORAL', 'As-of the first version returns the original title',
    (SELECT COUNT(*) = 1 AND MAX(Title) = 'AUDIT-DEMO original title'
     FROM DocumentHistory
     WHERE DocumentID = @aud_doc
       AND ValidFrom <= @aud_v1_time
       AND (ValidTo IS NULL OR ValidTo > @aud_v1_time)),
    CONCAT('as of ', @aud_v1_time));

CALL sp__aud_check('TEMPORAL', 'As-of the second version returns the corrected title',
    (SELECT COUNT(*) = 1 AND MAX(Title) = 'AUDIT-DEMO corrected title'
     FROM DocumentHistory
     WHERE DocumentID = @aud_doc
       AND ValidFrom <= @aud_v2_time
       AND (ValidTo IS NULL OR ValidTo > @aud_v2_time)),
    CONCAT('as of ', @aud_v2_time));

CALL sp__aud_check('TEMPORAL', 'As-of now returns nothing: the record was deleted',
    (SELECT COUNT(*) = 0
     FROM DocumentHistory
     WHERE DocumentID = @aud_doc
       AND ValidFrom <= NOW(6)
       AND (ValidTo IS NULL OR ValidTo > NOW(6))),
    'No version is valid after the delete');

-- 3c. Current version of a live record
CALL sp__aud_check('TEMPORAL', 'Current-version query matches the live Workflow row',
    (SELECT h.WorkflowStatusID = w.WorkflowStatusID
     FROM WorkflowHistory h
     JOIN Workflow w ON w.WorkflowID = h.WorkflowID
     WHERE h.WorkflowID = (SELECT MIN(WorkflowID) FROM Workflow)
       AND h.ValidTo IS NULL),
    'WorkflowHistory ValidTo IS NULL = Workflow');


-- ============================================================================
-- PART 4 - AUDIT GRID
-- ============================================================================

SELECT '=== PART 4: Audit grid ===' AS Demo;

SELECT EventDateTime, EntityName, EntityID, AttributeName,
       OldValue, NewValue, ChangeType, ChangedByName
FROM vw_AuditGrid
WHERE EntityName = 'DOCUMENT' AND EntityID = @aud_doc
ORDER BY EventDateTime, HistoryID, AttributeName;

CALL sp__aud_check('GRID', 'Title change is one row: old -> new, by user B',
    (SELECT COUNT(*) = 1
     FROM vw_AuditGrid
     WHERE EntityName = 'DOCUMENT' AND EntityID = @aud_doc
       AND ChangeType = 'UPDATE' AND AttributeName = 'Title'
       AND OldValue = 'AUDIT-DEMO original title'
       AND NewValue = 'AUDIT-DEMO corrected title'
       AND ChangedByUserID = @aud_user_b),
    'vw_AuditGrid UPDATE row for Title');

CALL sp__aud_check('GRID', 'NULL -> value counts as a change',
    (SELECT COUNT(*) = 1
     FROM vw_AuditGrid
     WHERE EntityName = 'DOCUMENT' AND EntityID = @aud_doc
       AND ChangeType = 'UPDATE' AND AttributeName = 'BusinessDescription'
       AND OldValue IS NULL AND NewValue = 'Added after review'),
    'BusinessDescription NULL -> Added after review');

CALL sp__aud_check('GRID', 'The UPDATE version produced only the 2 changed attributes',
    (SELECT COUNT(*) = 2
     FROM vw_AuditGrid
     WHERE EntityName = 'DOCUMENT' AND EntityID = @aud_doc
       AND ChangeType = 'UPDATE'),
    'Unchanged attributes are not listed');

CALL sp__aud_check('GRID', 'DELETE shows value -> NULL',
    (SELECT COUNT(*) > 0 AND SUM(NewValue IS NOT NULL) = 0
     FROM vw_AuditGrid
     WHERE EntityName = 'DOCUMENT' AND EntityID = @aud_doc
       AND ChangeType = 'DELETE'),
    'Every DELETE row has NewValue NULL');

CALL sp__aud_check('GRID', 'Reference IDs are shown as codes',
    (SELECT COUNT(*) > 0
     FROM vw_AuditGrid
     WHERE EntityName = 'WORKFLOW' AND AttributeName = 'WorkflowStatus'
       AND NewValue IN (SELECT Code FROM ReferenceData
                        WHERE DomainName = 'WORKFLOW_STATUS')),
    'WorkflowStatus values are WORKFLOW_STATUS codes');


-- ============================================================================
-- PART 5 - SAME TRANSACTION: cascade captured, rollback removes history
-- ============================================================================

SELECT '=== PART 5: Same transaction ===' AS Demo;

SELECT MIN(w.WorkflowID) INTO @aud_wf
FROM Workflow w
JOIN ReferenceData rd ON rd.ReferenceDataID = w.WorkflowStatusID
WHERE rd.Code = 'ACTIVE';

SELECT ReferenceDataID INTO @aud_cancelled
FROM ReferenceData WHERE DomainName = 'WORKFLOW_STATUS' AND Code = 'CANCELLED';

SELECT COUNT(*) INTO @aud_wf_before FROM WorkflowHistory WHERE WorkflowID = @aud_wf;
SELECT COUNT(*) INTO @aud_step_before
FROM WorkflowStepHistory WHERE WorkflowID = @aud_wf;

START TRANSACTION;

SET @audit_user_id = @aud_user_a;

UPDATE Workflow
SET WorkflowStatusID = @aud_cancelled,
    CancellationDateTime = NOW(),
    CancellationReason = 'AUDIT-DEMO cancellation'
WHERE WorkflowID = @aud_wf;

-- Read the results INSIDE the transaction ...
SELECT COUNT(*) INTO @aud_wf_during FROM WorkflowHistory WHERE WorkflowID = @aud_wf;

SELECT COUNT(*) INTO @aud_step_during
FROM WorkflowStepHistory WHERE WorkflowID = @aud_wf;

SELECT COUNT(*) INTO @aud_cascade_by_a
FROM WorkflowStepHistory
WHERE WorkflowID = @aud_wf AND ChangeType = 'UPDATE'
  AND ChangedByUserID = @aud_user_a;

SELECT COUNT(*) INTO @aud_grid_status
FROM vw_AuditGrid
WHERE EntityName = 'WORKFLOW' AND EntityID = @aud_wf
  AND AttributeName = 'WorkflowStatus'
  AND OldValue = 'ACTIVE' AND NewValue = 'CANCELLED';

SELECT COUNT(DISTINCT EntityName) INTO @aud_grid_tables
FROM vw_AuditGrid
WHERE WorkflowID = @aud_wf AND ChangeType = 'UPDATE';

-- ... then undo everything.
ROLLBACK;

SET @audit_user_id = NULL;

CALL sp__aud_check('SAME-TXN', 'Workflow cancellation opened a new version',
    @aud_wf_during = @aud_wf_before + 1,
    CONCAT('WorkflowID ', @aud_wf, ': ', @aud_wf_before, ' -> ', @aud_wf_during));

CALL sp__aud_check('SAME-TXN', 'Cascaded step changes were captured, by the same user',
    @aud_step_during > @aud_step_before AND @aud_cascade_by_a > 0,
    CONCAT('step versions ', @aud_step_before, ' -> ', @aud_step_during));

CALL sp__aud_check('SAME-TXN', 'Grid shows ACTIVE -> CANCELLED on the workflow',
    @aud_grid_status = 1, 'vw_AuditGrid WorkflowStatus row');

CALL sp__aud_check('SAME-TXN', 'One search by WorkflowID spans several tables',
    @aud_grid_tables >= 2,
    CONCAT(@aud_grid_tables, ' entity types changed in this workflow'));

CALL sp__aud_check('SAME-TXN', 'ROLLBACK removed the history with the change',
    (SELECT COUNT(*) FROM WorkflowHistory WHERE WorkflowID = @aud_wf) = @aud_wf_before
    AND (SELECT COUNT(*) FROM WorkflowStepHistory WHERE WorkflowID = @aud_wf)
        = @aud_step_before,
    'History counts back to their values before the transaction');

CALL sp__aud_check('SAME-TXN', 'Workflow history trigger runs before the cascade trigger',
    (SELECT a.ACTION_ORDER < b.ACTION_ORDER
     FROM information_schema.TRIGGERS a
     JOIN information_schema.TRIGGERS b
       ON b.TRIGGER_SCHEMA = a.TRIGGER_SCHEMA
     WHERE a.TRIGGER_SCHEMA = DATABASE()
       AND a.TRIGGER_NAME = 'trg_Workflow_HistoryUpdate'
       AND b.TRIGGER_NAME = 'trg_Workflow_TerminalCascade'),
    'The workflow version is written before its steps and participants change');


-- ============================================================================
-- PART 6 - APPEND-ONLY
-- ============================================================================

SELECT '=== PART 6: Append-only ===' AS Demo;

CALL sp__aud_expect_reject('APPEND-ONLY', 'Editing a history value is rejected',
    CONCAT('UPDATE DocumentHistory SET Title = ''tampered'' WHERE DocumentID = ',
           @aud_doc));

CALL sp__aud_expect_reject('APPEND-ONLY', 'Re-closing a closed version is rejected',
    CONCAT('UPDATE DocumentHistory SET ValidTo = NOW(6) WHERE DocumentID = ',
           @aud_doc, ' AND ChangeType = ''INSERT'''));

CALL sp__aud_expect_reject('APPEND-ONLY', 'Changing who made a change is rejected',
    'UPDATE WorkflowHistory SET ChangedByUserID = 999 WHERE ValidTo IS NULL LIMIT 1');

CALL sp__aud_expect_reject('APPEND-ONLY', 'Deleting history is rejected',
    CONCAT('DELETE FROM DocumentHistory WHERE DocumentID = ', @aud_doc));

CALL sp__aud_expect_reject('APPEND-ONLY', 'Deleting workflow participant history is rejected',
    'DELETE FROM WorkflowParticipantHistory LIMIT 1');

CALL sp__aud_check('APPEND-ONLY', 'No role or user holds INSERT/UPDATE/DELETE on history',
    NOT EXISTS (
        SELECT 1 FROM mysql.tables_priv
        WHERE Db = DATABASE()
          AND Table_name IN ('DocumentHistory', 'DocumentVersionHistory',
                             'WorkflowHistory', 'WorkflowStepHistory',
                             'WorkflowParticipantHistory')
          AND (FIND_IN_SET('Insert', Table_priv)
               OR FIND_IN_SET('Update', Table_priv)
               OR FIND_IN_SET('Delete', Table_priv))),
    'mysql.tables_priv: SELECT only');

CALL sp__aud_check('APPEND-ONLY', 'The demo document''s history survived its deletion',
    (SELECT COUNT(*) = 3 FROM DocumentHistory WHERE DocumentID = @aud_doc),
    'INSERT, UPDATE and DELETE versions still present');


-- ============================================================================
-- SCOREBOARD
-- ============================================================================

SELECT '=== SCOREBOARD ===' AS Demo;

SELECT seq, area, test_name, result, detail
FROM aud_results
ORDER BY seq;

SELECT
    SUM(result = 'PASS') AS Passed,
    SUM(result = 'FAIL') AS Failed,
    IF(SUM(result = 'FAIL') = 0, 'ALL AUDIT TRAIL CHECKS PASSED',
                                 'SOME CHECKS FAILED') AS Summary
FROM aud_results;


-- ============================================================================
-- TEARDOWN
-- ============================================================================

DROP PROCEDURE IF EXISTS sp__aud_check;
DROP PROCEDURE IF EXISTS sp__aud_expect_reject;
DROP TEMPORARY TABLE IF EXISTS aud_results;

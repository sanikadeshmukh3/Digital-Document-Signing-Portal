-- ============================================================
-- TX-02 forced rollback demonstration
--
-- Proves that a failure AFTER the approval decision and
-- participant completion causes the complete transaction,
-- including temporal history, to roll back.
--
-- DEMO TEST ONLY - do not add to normal manifest.
-- ============================================================


-- ------------------------------------------------------------
-- 1. Locate an ACTIVE approval assignment.
-- ------------------------------------------------------------

SET @tx02_participant_id = NULL;
SET @tx02_user_id = NULL;
SET @tx02_workflow_id = NULL;
SET @tx02_failed = 0;

SELECT
    wp.WorkflowParticipantID,
    wp.UserID,
    ws.WorkflowID
INTO
    @tx02_participant_id,
    @tx02_user_id,
    @tx02_workflow_id
FROM WorkflowParticipant wp
JOIN WorkflowStep ws
  ON ws.WorkflowStepID = wp.WorkflowStepID
JOIN ReferenceData ps
  ON ps.ReferenceDataID = wp.AssignmentStatusID
 AND ps.DomainName = 'PARTICIPANT_STATUS'
JOIN ReferenceData aa
  ON aa.ReferenceDataID = wp.AssignedActionID
 AND aa.DomainName = 'ASSIGNED_ACTION'
WHERE ps.Code = 'ACTIVE'
  AND aa.Code = 'APPROVAL'
LIMIT 1;


-- ------------------------------------------------------------
-- 2. FAIL CLOSED if test fixture is unavailable.
-- ------------------------------------------------------------

DELIMITER //

DROP PROCEDURE IF EXISTS sp__tx02_require_fixture//

CREATE PROCEDURE sp__tx02_require_fixture()
BEGIN
    IF @tx02_participant_id IS NULL
       OR @tx02_user_id IS NULL
       OR @tx02_workflow_id IS NULL THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'TX-02 TEST SETUP FAILED: no ACTIVE approval assignment exists.';
    END IF;
END//

DELIMITER ;

CALL sp__tx02_require_fixture();
DROP PROCEDURE sp__tx02_require_fixture;


SELECT
    @tx02_participant_id AS ParticipantID,
    @tx02_user_id AS UserID,
    @tx02_workflow_id AS WorkflowID;


-- ------------------------------------------------------------
-- 3. Capture state BEFORE action.
-- ------------------------------------------------------------

SELECT COUNT(*)
INTO @decision_before
FROM ApprovalDecision
WHERE WorkflowParticipantID = @tx02_participant_id;


SELECT AssignmentStatusID
INTO @participant_status_before
FROM WorkflowParticipant
WHERE WorkflowParticipantID = @tx02_participant_id;


SELECT CompletionDateTime
INTO @participant_completion_before
FROM WorkflowParticipant
WHERE WorkflowParticipantID = @tx02_participant_id;


SELECT WorkflowStatusID
INTO @workflow_status_before
FROM Workflow
WHERE WorkflowID = @tx02_workflow_id;


SELECT COUNT(*)
INTO @audit_before
FROM AuditLog;


SELECT COUNT(*)
INTO @participant_history_before
FROM WorkflowParticipantHistory
WHERE WorkflowParticipantID = @tx02_participant_id;


-- ------------------------------------------------------------
-- 4. Inject a production-like downstream failure.
--
-- sp_record_approval_decision has already:
--   1. inserted ApprovalDecision
--   2. changed WorkflowParticipant to COMPLETED
--
-- before it tries to insert APPROVAL_RECORDED into AuditLog.
--
-- Failing here proves those previous writes roll back.
-- ------------------------------------------------------------

DELIMITER //

DROP TRIGGER IF EXISTS trg_TX02_ForceAuditFailure//

CREATE TRIGGER trg_TX02_ForceAuditFailure
BEFORE INSERT ON AuditLog
FOR EACH ROW
BEGIN
    IF NEW.EventType = 'APPROVAL_RECORDED' THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'TX-02 forced downstream audit failure';
    END IF;
END//

DELIMITER ;


-- ------------------------------------------------------------
-- 5. Invoke the REAL production procedure.
--
-- Catch its expected exception so assertions can continue.
-- ------------------------------------------------------------

DELIMITER //

DROP PROCEDURE IF EXISTS sp__tx02_execute_failure//

CREATE PROCEDURE sp__tx02_execute_failure()
BEGIN
    DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
    BEGIN
        SET @tx02_failed = 1;
    END;

    CALL sp_record_approval_decision(
        @tx02_participant_id,
        @tx02_user_id,
        'APPROVED',
        'TX-02 atomic rollback test',
        NULL
    );
END//

DELIMITER ;

CALL sp__tx02_execute_failure();


-- ------------------------------------------------------------
-- 6. Remove the temporary fault injection immediately.
-- ------------------------------------------------------------

DROP PROCEDURE sp__tx02_execute_failure;
DROP TRIGGER trg_TX02_ForceAuditFailure;


-- ------------------------------------------------------------
-- 7. Assertions
-- ------------------------------------------------------------

SELECT
    'Forced downstream failure occurred' AS Test,
    IF(@tx02_failed = 1, 'PASS', 'FAIL') AS Result;


SELECT
    'ApprovalDecision rolled back' AS Test,
    IF(
        (
            SELECT COUNT(*)
            FROM ApprovalDecision
            WHERE WorkflowParticipantID = @tx02_participant_id
        ) = @decision_before,
        'PASS',
        'FAIL'
    ) AS Result;


SELECT
    'Participant status rolled back' AS Test,
    IF(
        (
            SELECT AssignmentStatusID
            FROM WorkflowParticipant
            WHERE WorkflowParticipantID = @tx02_participant_id
        ) <=> @participant_status_before,
        'PASS',
        'FAIL'
    ) AS Result;


SELECT
    'Participant completion time rolled back' AS Test,
    IF(
        (
            SELECT CompletionDateTime
            FROM WorkflowParticipant
            WHERE WorkflowParticipantID = @tx02_participant_id
        ) <=> @participant_completion_before,
        'PASS',
        'FAIL'
    ) AS Result;


SELECT
    'Workflow status rolled back' AS Test,
    IF(
        (
            SELECT WorkflowStatusID
            FROM Workflow
            WHERE WorkflowID = @tx02_workflow_id
        ) <=> @workflow_status_before,
        'PASS',
        'FAIL'
    ) AS Result;


SELECT
    'AuditLog rolled back' AS Test,
    IF(
        (SELECT COUNT(*) FROM AuditLog) = @audit_before,
        'PASS',
        'FAIL'
    ) AS Result;


SELECT
    'Temporal participant history rolled back' AS Test,
    IF(
        (
            SELECT COUNT(*)
            FROM WorkflowParticipantHistory
            WHERE WorkflowParticipantID = @tx02_participant_id
        ) = @participant_history_before,
        'PASS',
        'FAIL'
    ) AS Result;
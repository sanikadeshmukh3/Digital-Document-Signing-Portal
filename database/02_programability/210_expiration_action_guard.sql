-- ============================================================
-- File: database/02_programability/210_expiration_action_guard.sql
-- Purpose:
--   Prevent participant actions from completing after the
--   parent Workflow.ExpirationDateTime has passed.
--
--   This is database-side defense in depth:
--   application/stored procedures remain responsible for normal
--   authorization/state validation, while this trigger guarantees
--   that no SQL path may mark an assignment COMPLETED after expiry.
-- ============================================================

DELIMITER //

DROP TRIGGER IF EXISTS trg_WorkflowParticipant_RejectExpiredCompletion//

CREATE TRIGGER trg_WorkflowParticipant_RejectExpiredCompletion
BEFORE UPDATE ON WorkflowParticipant
FOR EACH ROW
BEGIN
    DECLARE v_old_status_code VARCHAR(50);
    DECLARE v_new_status_code VARCHAR(50);
    DECLARE v_expiration DATETIME;
    DECLARE v_workflow_id BIGINT UNSIGNED;

    -- Decode old/new assignment states.
    SELECT Code
      INTO v_old_status_code
      FROM ReferenceData
     WHERE ReferenceDataID = OLD.AssignmentStatusID
       AND DomainName = 'ASSIGNMENT_STATUS'
     LIMIT 1;

    SELECT Code
      INTO v_new_status_code
      FROM ReferenceData
     WHERE ReferenceDataID = NEW.AssignmentStatusID
       AND DomainName = 'ASSIGNMENT_STATUS'
     LIMIT 1;

    -- Only care about a real transition into COMPLETED.
    IF v_new_status_code = 'COMPLETED'
       AND NOT (NEW.AssignmentStatusID <=> OLD.AssignmentStatusID) THEN

        SELECT
            w.WorkflowID,
            w.ExpirationDateTime
        INTO
            v_workflow_id,
            v_expiration
        FROM WorkflowStep ws
        JOIN Workflow w
          ON w.WorkflowID = ws.WorkflowID
        WHERE ws.WorkflowStepID = NEW.WorkflowStepID
        LIMIT 1;

        IF v_expiration IS NOT NULL
           AND v_expiration <= CURRENT_TIMESTAMP THEN

            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Workflow has expired; participant action cannot be completed.';
        END IF;

    END IF;
END//

DELIMITER ;
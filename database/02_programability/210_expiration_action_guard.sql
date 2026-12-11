-- ============================================================
-- File: database/02_programability/210_expiration_action_guard.sql
--
-- Prevent an assignment from transitioning to COMPLETED after
-- its parent workflow has reached ExpirationDateTime.
-- ============================================================

DELIMITER //

DROP TRIGGER IF EXISTS trg_WorkflowParticipant_RejectExpiredCompletion//

CREATE TRIGGER trg_WorkflowParticipant_RejectExpiredCompletion
BEFORE UPDATE ON WorkflowParticipant
FOR EACH ROW
BEGIN
    DECLARE v_new_status_code VARCHAR(50);
    DECLARE v_expiration DATETIME(6);

    -- Resolve the NEW participant status.
    SELECT Code
      INTO v_new_status_code
      FROM ReferenceData
     WHERE ReferenceDataID = NEW.AssignmentStatusID
       AND DomainName = 'PARTICIPANT_STATUS'
     LIMIT 1;

    -- Only intercept a genuine transition INTO COMPLETED.
    IF NEW.AssignmentStatusID <> OLD.AssignmentStatusID
       AND v_new_status_code = 'COMPLETED' THEN

        SELECT w.ExpirationDateTime
          INTO v_expiration
          FROM WorkflowStep ws
          JOIN Workflow w
            ON w.WorkflowID = ws.WorkflowID
         WHERE ws.WorkflowStepID = NEW.WorkflowStepID
         LIMIT 1;

        IF v_expiration IS NOT NULL
           AND v_expiration <= CURRENT_TIMESTAMP(6) THEN

            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Workflow has expired; participant action cannot be completed.';
        END IF;

    END IF;
END//

DELIMITER ;
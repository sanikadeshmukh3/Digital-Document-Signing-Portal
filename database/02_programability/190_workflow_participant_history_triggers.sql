-- ============================================================
-- File: database/02_programability/190_workflow_participant_history_triggers.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Capture triggers for WorkflowParticipant.
--   Design: docs/Audit_Trail_Design.md (section 5)
--
--   Every write to an audited table maintains its history table
--   in the SAME statement (and so the same transaction): if the
--   change rolls back, so does its history.
--
--     AFTER INSERT  open version 1                (ChangeType INSERT)
--     AFTER UPDATE  close current, open new       (ChangeType UPDATE)
--                   - skipped if no column changed
--     AFTER DELETE  close current, add tombstone  (ChangeType DELETE)
--
--   Who made the change:
--     ChangedByUserID  = @audit_user_id, a session variable the
--                        application sets on its connection before
--                        each write (app/db.py). SQL scripts set it
--                        themselves.
--     ChangedByDbLogin = USER(), the login that ran the write.
--                        (CURRENT_USER() would return the trigger's
--                        definer, not the caller.)
--
--   The history tables are append-only: BEFORE UPDATE / DELETE
--   triggers on them reject anything except closing the current
--   version.
--
--   Not stamped in DatabaseObjectVersion: new objects only.
-- ============================================================

DELIMITER //

-- ------------------------------------------------------------
-- WorkflowParticipant -> WorkflowParticipantHistory
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_WorkflowParticipant_HistoryInsert//

CREATE TRIGGER trg_WorkflowParticipant_HistoryInsert
AFTER INSERT ON WorkflowParticipant
FOR EACH ROW
BEGIN
    -- Version 1 of the new record.
    INSERT INTO WorkflowParticipantHistory (
        WorkflowParticipantID,
        WorkflowStepID,
        UserID,
        RoleID,
        AssignedActionID,
        AssignmentStatusID,
        RequiredFlag,
        ActivationDateTime,
        CompletionDateTime,
        DueDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        NEW.WorkflowParticipantID,
        NEW.WorkflowStepID,
        NEW.UserID,
        NEW.RoleID,
        NEW.AssignedActionID,
        NEW.AssignmentStatusID,
        NEW.RequiredFlag,
        NEW.ActivationDateTime,
        NEW.CompletionDateTime,
        NEW.DueDateTime,
        NOW(6),
        NULL,
        'INSERT',
        @audit_user_id,
        USER()
    );
END//


DROP TRIGGER IF EXISTS trg_WorkflowParticipant_HistoryUpdate//

CREATE TRIGGER trg_WorkflowParticipant_HistoryUpdate
AFTER UPDATE ON WorkflowParticipant
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- Only write a version when a column actually changed.
    IF NOT (NEW.WorkflowParticipantID <=> OLD.WorkflowParticipantID)
       OR NOT (NEW.WorkflowStepID <=> OLD.WorkflowStepID)
       OR NOT (NEW.UserID <=> OLD.UserID)
       OR NOT (NEW.RoleID <=> OLD.RoleID)
       OR NOT (NEW.AssignedActionID <=> OLD.AssignedActionID)
       OR NOT (NEW.AssignmentStatusID <=> OLD.AssignmentStatusID)
       OR NOT (NEW.RequiredFlag <=> OLD.RequiredFlag)
       OR NOT (NEW.ActivationDateTime <=> OLD.ActivationDateTime)
       OR NOT (NEW.CompletionDateTime <=> OLD.CompletionDateTime)
       OR NOT (NEW.DueDateTime <=> OLD.DueDateTime)
    THEN
        -- 1) Close the current version.
        UPDATE WorkflowParticipantHistory
        SET ValidTo = v_now
        WHERE WorkflowParticipantID = OLD.WorkflowParticipantID
          AND ValidTo IS NULL;

        -- 2) Open the new version.
        INSERT INTO WorkflowParticipantHistory (
            WorkflowParticipantID,
            WorkflowStepID,
            UserID,
            RoleID,
            AssignedActionID,
            AssignmentStatusID,
            RequiredFlag,
            ActivationDateTime,
            CompletionDateTime,
            DueDateTime,
            ValidFrom,
            ValidTo,
            ChangeType,
            ChangedByUserID,
            ChangedByDbLogin
        )
        VALUES (
            NEW.WorkflowParticipantID,
            NEW.WorkflowStepID,
            NEW.UserID,
            NEW.RoleID,
            NEW.AssignedActionID,
            NEW.AssignmentStatusID,
            NEW.RequiredFlag,
            NEW.ActivationDateTime,
            NEW.CompletionDateTime,
            NEW.DueDateTime,
            v_now,
            NULL,
            'UPDATE',
            @audit_user_id,
            USER()
        );
    END IF;
END//


DROP TRIGGER IF EXISTS trg_WorkflowParticipant_HistoryDelete//

CREATE TRIGGER trg_WorkflowParticipant_HistoryDelete
AFTER DELETE ON WorkflowParticipant
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- 1) Close the current version.
    UPDATE WorkflowParticipantHistory
    SET ValidTo = v_now
    WHERE WorkflowParticipantID = OLD.WorkflowParticipantID
      AND ValidTo IS NULL;

    -- 2) Tombstone: the deleted row, with an empty validity period
    --    (ValidFrom = ValidTo), so as-of queries after the delete
    --    find no version, but the timeline shows who deleted it.
    INSERT INTO WorkflowParticipantHistory (
        WorkflowParticipantID,
        WorkflowStepID,
        UserID,
        RoleID,
        AssignedActionID,
        AssignmentStatusID,
        RequiredFlag,
        ActivationDateTime,
        CompletionDateTime,
        DueDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        OLD.WorkflowParticipantID,
        OLD.WorkflowStepID,
        OLD.UserID,
        OLD.RoleID,
        OLD.AssignedActionID,
        OLD.AssignmentStatusID,
        OLD.RequiredFlag,
        OLD.ActivationDateTime,
        OLD.CompletionDateTime,
        OLD.DueDateTime,
        v_now,
        v_now,
        'DELETE',
        @audit_user_id,
        USER()
    );
END//


-- Append-only: the only allowed UPDATE is closing the current
-- version (ValidTo NULL -> a time). Nothing else may change.
DROP TRIGGER IF EXISTS trg_WorkflowParticipantHistory_AppendOnlyUpdate//

CREATE TRIGGER trg_WorkflowParticipantHistory_AppendOnlyUpdate
BEFORE UPDATE ON WorkflowParticipantHistory
FOR EACH ROW
BEGIN
    IF OLD.ValidTo IS NOT NULL
       OR NEW.ValidTo IS NULL
       OR NOT (NEW.HistoryID <=> OLD.HistoryID)
       OR NOT (NEW.WorkflowParticipantID <=> OLD.WorkflowParticipantID)
       OR NOT (NEW.WorkflowStepID <=> OLD.WorkflowStepID)
       OR NOT (NEW.UserID <=> OLD.UserID)
       OR NOT (NEW.RoleID <=> OLD.RoleID)
       OR NOT (NEW.AssignedActionID <=> OLD.AssignedActionID)
       OR NOT (NEW.AssignmentStatusID <=> OLD.AssignmentStatusID)
       OR NOT (NEW.RequiredFlag <=> OLD.RequiredFlag)
       OR NOT (NEW.ActivationDateTime <=> OLD.ActivationDateTime)
       OR NOT (NEW.CompletionDateTime <=> OLD.CompletionDateTime)
       OR NOT (NEW.DueDateTime <=> OLD.DueDateTime)
       OR NOT (NEW.ValidFrom <=> OLD.ValidFrom)
       OR NOT (NEW.ChangeType <=> OLD.ChangeType)
       OR NOT (NEW.ChangedByUserID <=> OLD.ChangedByUserID)
       OR NOT (NEW.ChangedByDbLogin <=> OLD.ChangedByDbLogin)
    THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'WorkflowParticipantHistory is append-only: only closing the current version is allowed.';
    END IF;
END//


DROP TRIGGER IF EXISTS trg_WorkflowParticipantHistory_PreventDelete//

CREATE TRIGGER trg_WorkflowParticipantHistory_PreventDelete
BEFORE DELETE ON WorkflowParticipantHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'WorkflowParticipantHistory is append-only: history rows may not be deleted.';
END//

DELIMITER ;

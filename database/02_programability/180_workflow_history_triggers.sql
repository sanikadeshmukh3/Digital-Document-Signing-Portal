-- ============================================================
-- File: database/02_programability/180_workflow_history_triggers.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Capture triggers for Workflow and WorkflowStep.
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
-- Workflow -> WorkflowHistory
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_Workflow_HistoryInsert//

CREATE TRIGGER trg_Workflow_HistoryInsert
AFTER INSERT ON Workflow
FOR EACH ROW
BEGIN
    -- Version 1 of the new record.
    INSERT INTO WorkflowHistory (
        WorkflowID,
        DocumentID,
        DocumentVersionID,
        InitiatorUserID,
        WorkflowPurposeTypeID,
        WorkflowStatusID,
        StartDateTime,
        CompletionDateTime,
        CancellationDateTime,
        CancellationReason,
        ExpirationDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        NEW.WorkflowID,
        NEW.DocumentID,
        NEW.DocumentVersionID,
        NEW.InitiatorUserID,
        NEW.WorkflowPurposeTypeID,
        NEW.WorkflowStatusID,
        NEW.StartDateTime,
        NEW.CompletionDateTime,
        NEW.CancellationDateTime,
        NEW.CancellationReason,
        NEW.ExpirationDateTime,
        NOW(6),
        NULL,
        'INSERT',
        @audit_user_id,
        USER()
    );
END//


DROP TRIGGER IF EXISTS trg_Workflow_HistoryUpdate//

CREATE TRIGGER trg_Workflow_HistoryUpdate
AFTER UPDATE ON Workflow
FOR EACH ROW
PRECEDES trg_Workflow_TerminalCascade
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- Only write a version when a column actually changed.
    IF NOT (NEW.WorkflowID <=> OLD.WorkflowID)
       OR NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.DocumentVersionID <=> OLD.DocumentVersionID)
       OR NOT (NEW.InitiatorUserID <=> OLD.InitiatorUserID)
       OR NOT (NEW.WorkflowPurposeTypeID <=> OLD.WorkflowPurposeTypeID)
       OR NOT (NEW.WorkflowStatusID <=> OLD.WorkflowStatusID)
       OR NOT (NEW.StartDateTime <=> OLD.StartDateTime)
       OR NOT (NEW.CompletionDateTime <=> OLD.CompletionDateTime)
       OR NOT (NEW.CancellationDateTime <=> OLD.CancellationDateTime)
       OR NOT (NEW.CancellationReason <=> OLD.CancellationReason)
       OR NOT (NEW.ExpirationDateTime <=> OLD.ExpirationDateTime)
    THEN
        -- 1) Close the current version.
        UPDATE WorkflowHistory
        SET ValidTo = v_now
        WHERE WorkflowID = OLD.WorkflowID
          AND ValidTo IS NULL;

        -- 2) Open the new version.
        INSERT INTO WorkflowHistory (
            WorkflowID,
            DocumentID,
            DocumentVersionID,
            InitiatorUserID,
            WorkflowPurposeTypeID,
            WorkflowStatusID,
            StartDateTime,
            CompletionDateTime,
            CancellationDateTime,
            CancellationReason,
            ExpirationDateTime,
            ValidFrom,
            ValidTo,
            ChangeType,
            ChangedByUserID,
            ChangedByDbLogin
        )
        VALUES (
            NEW.WorkflowID,
            NEW.DocumentID,
            NEW.DocumentVersionID,
            NEW.InitiatorUserID,
            NEW.WorkflowPurposeTypeID,
            NEW.WorkflowStatusID,
            NEW.StartDateTime,
            NEW.CompletionDateTime,
            NEW.CancellationDateTime,
            NEW.CancellationReason,
            NEW.ExpirationDateTime,
            v_now,
            NULL,
            'UPDATE',
            @audit_user_id,
            USER()
        );
    END IF;
END//


DROP TRIGGER IF EXISTS trg_Workflow_HistoryDelete//

CREATE TRIGGER trg_Workflow_HistoryDelete
AFTER DELETE ON Workflow
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- 1) Close the current version.
    UPDATE WorkflowHistory
    SET ValidTo = v_now
    WHERE WorkflowID = OLD.WorkflowID
      AND ValidTo IS NULL;

    -- 2) Tombstone: the deleted row, with an empty validity period
    --    (ValidFrom = ValidTo), so as-of queries after the delete
    --    find no version, but the timeline shows who deleted it.
    INSERT INTO WorkflowHistory (
        WorkflowID,
        DocumentID,
        DocumentVersionID,
        InitiatorUserID,
        WorkflowPurposeTypeID,
        WorkflowStatusID,
        StartDateTime,
        CompletionDateTime,
        CancellationDateTime,
        CancellationReason,
        ExpirationDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        OLD.WorkflowID,
        OLD.DocumentID,
        OLD.DocumentVersionID,
        OLD.InitiatorUserID,
        OLD.WorkflowPurposeTypeID,
        OLD.WorkflowStatusID,
        OLD.StartDateTime,
        OLD.CompletionDateTime,
        OLD.CancellationDateTime,
        OLD.CancellationReason,
        OLD.ExpirationDateTime,
        v_now,
        v_now,
        'DELETE',
        @audit_user_id,
        USER()
    );
END//


-- Append-only: the only allowed UPDATE is closing the current
-- version (ValidTo NULL -> a time). Nothing else may change.
DROP TRIGGER IF EXISTS trg_WorkflowHistory_AppendOnlyUpdate//

CREATE TRIGGER trg_WorkflowHistory_AppendOnlyUpdate
BEFORE UPDATE ON WorkflowHistory
FOR EACH ROW
BEGIN
    IF OLD.ValidTo IS NOT NULL
       OR NEW.ValidTo IS NULL
       OR NOT (NEW.HistoryID <=> OLD.HistoryID)
       OR NOT (NEW.WorkflowID <=> OLD.WorkflowID)
       OR NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.DocumentVersionID <=> OLD.DocumentVersionID)
       OR NOT (NEW.InitiatorUserID <=> OLD.InitiatorUserID)
       OR NOT (NEW.WorkflowPurposeTypeID <=> OLD.WorkflowPurposeTypeID)
       OR NOT (NEW.WorkflowStatusID <=> OLD.WorkflowStatusID)
       OR NOT (NEW.StartDateTime <=> OLD.StartDateTime)
       OR NOT (NEW.CompletionDateTime <=> OLD.CompletionDateTime)
       OR NOT (NEW.CancellationDateTime <=> OLD.CancellationDateTime)
       OR NOT (NEW.CancellationReason <=> OLD.CancellationReason)
       OR NOT (NEW.ExpirationDateTime <=> OLD.ExpirationDateTime)
       OR NOT (NEW.ValidFrom <=> OLD.ValidFrom)
       OR NOT (NEW.ChangeType <=> OLD.ChangeType)
       OR NOT (NEW.ChangedByUserID <=> OLD.ChangedByUserID)
       OR NOT (NEW.ChangedByDbLogin <=> OLD.ChangedByDbLogin)
    THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'WorkflowHistory is append-only: only closing the current version is allowed.';
    END IF;
END//


DROP TRIGGER IF EXISTS trg_WorkflowHistory_PreventDelete//

CREATE TRIGGER trg_WorkflowHistory_PreventDelete
BEFORE DELETE ON WorkflowHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'WorkflowHistory is append-only: history rows may not be deleted.';
END//


-- ------------------------------------------------------------
-- WorkflowStep -> WorkflowStepHistory
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_WorkflowStep_HistoryInsert//

CREATE TRIGGER trg_WorkflowStep_HistoryInsert
AFTER INSERT ON WorkflowStep
FOR EACH ROW
BEGIN
    -- Version 1 of the new record.
    INSERT INTO WorkflowStepHistory (
        WorkflowStepID,
        WorkflowID,
        SequenceNumber,
        StepTypeID,
        RequiredPolicy,
        StepStatusID,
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
        NEW.WorkflowStepID,
        NEW.WorkflowID,
        NEW.SequenceNumber,
        NEW.StepTypeID,
        NEW.RequiredPolicy,
        NEW.StepStatusID,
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


DROP TRIGGER IF EXISTS trg_WorkflowStep_HistoryUpdate//

CREATE TRIGGER trg_WorkflowStep_HistoryUpdate
AFTER UPDATE ON WorkflowStep
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- Only write a version when a column actually changed.
    IF NOT (NEW.WorkflowStepID <=> OLD.WorkflowStepID)
       OR NOT (NEW.WorkflowID <=> OLD.WorkflowID)
       OR NOT (NEW.SequenceNumber <=> OLD.SequenceNumber)
       OR NOT (NEW.StepTypeID <=> OLD.StepTypeID)
       OR NOT (NEW.RequiredPolicy <=> OLD.RequiredPolicy)
       OR NOT (NEW.StepStatusID <=> OLD.StepStatusID)
       OR NOT (NEW.ActivationDateTime <=> OLD.ActivationDateTime)
       OR NOT (NEW.CompletionDateTime <=> OLD.CompletionDateTime)
       OR NOT (NEW.DueDateTime <=> OLD.DueDateTime)
    THEN
        -- 1) Close the current version.
        UPDATE WorkflowStepHistory
        SET ValidTo = v_now
        WHERE WorkflowStepID = OLD.WorkflowStepID
          AND ValidTo IS NULL;

        -- 2) Open the new version.
        INSERT INTO WorkflowStepHistory (
            WorkflowStepID,
            WorkflowID,
            SequenceNumber,
            StepTypeID,
            RequiredPolicy,
            StepStatusID,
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
            NEW.WorkflowStepID,
            NEW.WorkflowID,
            NEW.SequenceNumber,
            NEW.StepTypeID,
            NEW.RequiredPolicy,
            NEW.StepStatusID,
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


DROP TRIGGER IF EXISTS trg_WorkflowStep_HistoryDelete//

CREATE TRIGGER trg_WorkflowStep_HistoryDelete
AFTER DELETE ON WorkflowStep
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- 1) Close the current version.
    UPDATE WorkflowStepHistory
    SET ValidTo = v_now
    WHERE WorkflowStepID = OLD.WorkflowStepID
      AND ValidTo IS NULL;

    -- 2) Tombstone: the deleted row, with an empty validity period
    --    (ValidFrom = ValidTo), so as-of queries after the delete
    --    find no version, but the timeline shows who deleted it.
    INSERT INTO WorkflowStepHistory (
        WorkflowStepID,
        WorkflowID,
        SequenceNumber,
        StepTypeID,
        RequiredPolicy,
        StepStatusID,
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
        OLD.WorkflowStepID,
        OLD.WorkflowID,
        OLD.SequenceNumber,
        OLD.StepTypeID,
        OLD.RequiredPolicy,
        OLD.StepStatusID,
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
DROP TRIGGER IF EXISTS trg_WorkflowStepHistory_AppendOnlyUpdate//

CREATE TRIGGER trg_WorkflowStepHistory_AppendOnlyUpdate
BEFORE UPDATE ON WorkflowStepHistory
FOR EACH ROW
BEGIN
    IF OLD.ValidTo IS NOT NULL
       OR NEW.ValidTo IS NULL
       OR NOT (NEW.HistoryID <=> OLD.HistoryID)
       OR NOT (NEW.WorkflowStepID <=> OLD.WorkflowStepID)
       OR NOT (NEW.WorkflowID <=> OLD.WorkflowID)
       OR NOT (NEW.SequenceNumber <=> OLD.SequenceNumber)
       OR NOT (NEW.StepTypeID <=> OLD.StepTypeID)
       OR NOT (NEW.RequiredPolicy <=> OLD.RequiredPolicy)
       OR NOT (NEW.StepStatusID <=> OLD.StepStatusID)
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
                'WorkflowStepHistory is append-only: only closing the current version is allowed.';
    END IF;
END//


DROP TRIGGER IF EXISTS trg_WorkflowStepHistory_PreventDelete//

CREATE TRIGGER trg_WorkflowStepHistory_PreventDelete
BEFORE DELETE ON WorkflowStepHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'WorkflowStepHistory is append-only: history rows may not be deleted.';
END//

DELIMITER ;

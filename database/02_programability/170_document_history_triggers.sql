-- ============================================================
-- File: database/02_programability/170_document_history_triggers.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Capture triggers for Document and DocumentVersion.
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
-- Document -> DocumentHistory
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_Document_HistoryInsert//

CREATE TRIGGER trg_Document_HistoryInsert
AFTER INSERT ON Document
FOR EACH ROW
BEGIN
    -- Version 1 of the new record.
    INSERT INTO DocumentHistory (
        DocumentID,
        Title,
        BusinessDescription,
        OwnerUserID,
        ClassificationID,
        LifecycleStatusID,
        CreatedDateTime,
        UpdatedDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        NEW.DocumentID,
        NEW.Title,
        NEW.BusinessDescription,
        NEW.OwnerUserID,
        NEW.ClassificationID,
        NEW.LifecycleStatusID,
        NEW.CreatedDateTime,
        NEW.UpdatedDateTime,
        NOW(6),
        NULL,
        'INSERT',
        @audit_user_id,
        USER()
    );
END//


DROP TRIGGER IF EXISTS trg_Document_HistoryUpdate//

CREATE TRIGGER trg_Document_HistoryUpdate
AFTER UPDATE ON Document
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- Only write a version when a column actually changed.
    IF NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.Title <=> OLD.Title)
       OR NOT (NEW.BusinessDescription <=> OLD.BusinessDescription)
       OR NOT (NEW.OwnerUserID <=> OLD.OwnerUserID)
       OR NOT (NEW.ClassificationID <=> OLD.ClassificationID)
       OR NOT (NEW.LifecycleStatusID <=> OLD.LifecycleStatusID)
       OR NOT (NEW.CreatedDateTime <=> OLD.CreatedDateTime)
       OR NOT (NEW.UpdatedDateTime <=> OLD.UpdatedDateTime)
    THEN
        -- 1) Close the current version.
        UPDATE DocumentHistory
        SET ValidTo = v_now
        WHERE DocumentID = OLD.DocumentID
          AND ValidTo IS NULL;

        -- 2) Open the new version.
        INSERT INTO DocumentHistory (
            DocumentID,
            Title,
            BusinessDescription,
            OwnerUserID,
            ClassificationID,
            LifecycleStatusID,
            CreatedDateTime,
            UpdatedDateTime,
            ValidFrom,
            ValidTo,
            ChangeType,
            ChangedByUserID,
            ChangedByDbLogin
        )
        VALUES (
            NEW.DocumentID,
            NEW.Title,
            NEW.BusinessDescription,
            NEW.OwnerUserID,
            NEW.ClassificationID,
            NEW.LifecycleStatusID,
            NEW.CreatedDateTime,
            NEW.UpdatedDateTime,
            v_now,
            NULL,
            'UPDATE',
            @audit_user_id,
            USER()
        );
    END IF;
END//


DROP TRIGGER IF EXISTS trg_Document_HistoryDelete//

CREATE TRIGGER trg_Document_HistoryDelete
AFTER DELETE ON Document
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- 1) Close the current version.
    UPDATE DocumentHistory
    SET ValidTo = v_now
    WHERE DocumentID = OLD.DocumentID
      AND ValidTo IS NULL;

    -- 2) Tombstone: the deleted row, with an empty validity period
    --    (ValidFrom = ValidTo), so as-of queries after the delete
    --    find no version, but the timeline shows who deleted it.
    INSERT INTO DocumentHistory (
        DocumentID,
        Title,
        BusinessDescription,
        OwnerUserID,
        ClassificationID,
        LifecycleStatusID,
        CreatedDateTime,
        UpdatedDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        OLD.DocumentID,
        OLD.Title,
        OLD.BusinessDescription,
        OLD.OwnerUserID,
        OLD.ClassificationID,
        OLD.LifecycleStatusID,
        OLD.CreatedDateTime,
        OLD.UpdatedDateTime,
        v_now,
        v_now,
        'DELETE',
        @audit_user_id,
        USER()
    );
END//


-- Append-only: the only allowed UPDATE is closing the current
-- version (ValidTo NULL -> a time). Nothing else may change.
DROP TRIGGER IF EXISTS trg_DocumentHistory_AppendOnlyUpdate//

CREATE TRIGGER trg_DocumentHistory_AppendOnlyUpdate
BEFORE UPDATE ON DocumentHistory
FOR EACH ROW
BEGIN
    IF OLD.ValidTo IS NOT NULL
       OR NEW.ValidTo IS NULL
       OR NOT (NEW.HistoryID <=> OLD.HistoryID)
       OR NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.Title <=> OLD.Title)
       OR NOT (NEW.BusinessDescription <=> OLD.BusinessDescription)
       OR NOT (NEW.OwnerUserID <=> OLD.OwnerUserID)
       OR NOT (NEW.ClassificationID <=> OLD.ClassificationID)
       OR NOT (NEW.LifecycleStatusID <=> OLD.LifecycleStatusID)
       OR NOT (NEW.CreatedDateTime <=> OLD.CreatedDateTime)
       OR NOT (NEW.UpdatedDateTime <=> OLD.UpdatedDateTime)
       OR NOT (NEW.ValidFrom <=> OLD.ValidFrom)
       OR NOT (NEW.ChangeType <=> OLD.ChangeType)
       OR NOT (NEW.ChangedByUserID <=> OLD.ChangedByUserID)
       OR NOT (NEW.ChangedByDbLogin <=> OLD.ChangedByDbLogin)
    THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'DocumentHistory is append-only: only closing the current version is allowed.';
    END IF;
END//


DROP TRIGGER IF EXISTS trg_DocumentHistory_PreventDelete//

CREATE TRIGGER trg_DocumentHistory_PreventDelete
BEFORE DELETE ON DocumentHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'DocumentHistory is append-only: history rows may not be deleted.';
END//


-- ------------------------------------------------------------
-- DocumentVersion -> DocumentVersionHistory
-- ------------------------------------------------------------

DROP TRIGGER IF EXISTS trg_DocumentVersion_HistoryInsert//

CREATE TRIGGER trg_DocumentVersion_HistoryInsert
AFTER INSERT ON DocumentVersion
FOR EACH ROW
BEGIN
    -- Version 1 of the new record.
    INSERT INTO DocumentVersionHistory (
        DocumentVersionID,
        DocumentID,
        VersionNumber,
        EffectiveInformation,
        CreatedDateTime,
        CreatedByUserID,
        CurrentVersionStatusID,
        LockedDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        NEW.DocumentVersionID,
        NEW.DocumentID,
        NEW.VersionNumber,
        NEW.EffectiveInformation,
        NEW.CreatedDateTime,
        NEW.CreatedByUserID,
        NEW.CurrentVersionStatusID,
        NEW.LockedDateTime,
        NOW(6),
        NULL,
        'INSERT',
        @audit_user_id,
        USER()
    );
END//


DROP TRIGGER IF EXISTS trg_DocumentVersion_HistoryUpdate//

CREATE TRIGGER trg_DocumentVersion_HistoryUpdate
AFTER UPDATE ON DocumentVersion
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- Only write a version when a column actually changed.
    IF NOT (NEW.DocumentVersionID <=> OLD.DocumentVersionID)
       OR NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.VersionNumber <=> OLD.VersionNumber)
       OR NOT (NEW.EffectiveInformation <=> OLD.EffectiveInformation)
       OR NOT (NEW.CreatedDateTime <=> OLD.CreatedDateTime)
       OR NOT (NEW.CreatedByUserID <=> OLD.CreatedByUserID)
       OR NOT (NEW.CurrentVersionStatusID <=> OLD.CurrentVersionStatusID)
       OR NOT (NEW.LockedDateTime <=> OLD.LockedDateTime)
    THEN
        -- 1) Close the current version.
        UPDATE DocumentVersionHistory
        SET ValidTo = v_now
        WHERE DocumentVersionID = OLD.DocumentVersionID
          AND ValidTo IS NULL;

        -- 2) Open the new version.
        INSERT INTO DocumentVersionHistory (
            DocumentVersionID,
            DocumentID,
            VersionNumber,
            EffectiveInformation,
            CreatedDateTime,
            CreatedByUserID,
            CurrentVersionStatusID,
            LockedDateTime,
            ValidFrom,
            ValidTo,
            ChangeType,
            ChangedByUserID,
            ChangedByDbLogin
        )
        VALUES (
            NEW.DocumentVersionID,
            NEW.DocumentID,
            NEW.VersionNumber,
            NEW.EffectiveInformation,
            NEW.CreatedDateTime,
            NEW.CreatedByUserID,
            NEW.CurrentVersionStatusID,
            NEW.LockedDateTime,
            v_now,
            NULL,
            'UPDATE',
            @audit_user_id,
            USER()
        );
    END IF;
END//


DROP TRIGGER IF EXISTS trg_DocumentVersion_HistoryDelete//

CREATE TRIGGER trg_DocumentVersion_HistoryDelete
AFTER DELETE ON DocumentVersion
FOR EACH ROW
BEGIN
    DECLARE v_now DATETIME(6) DEFAULT NOW(6);

    -- 1) Close the current version.
    UPDATE DocumentVersionHistory
    SET ValidTo = v_now
    WHERE DocumentVersionID = OLD.DocumentVersionID
      AND ValidTo IS NULL;

    -- 2) Tombstone: the deleted row, with an empty validity period
    --    (ValidFrom = ValidTo), so as-of queries after the delete
    --    find no version, but the timeline shows who deleted it.
    INSERT INTO DocumentVersionHistory (
        DocumentVersionID,
        DocumentID,
        VersionNumber,
        EffectiveInformation,
        CreatedDateTime,
        CreatedByUserID,
        CurrentVersionStatusID,
        LockedDateTime,
        ValidFrom,
        ValidTo,
        ChangeType,
        ChangedByUserID,
        ChangedByDbLogin
    )
    VALUES (
        OLD.DocumentVersionID,
        OLD.DocumentID,
        OLD.VersionNumber,
        OLD.EffectiveInformation,
        OLD.CreatedDateTime,
        OLD.CreatedByUserID,
        OLD.CurrentVersionStatusID,
        OLD.LockedDateTime,
        v_now,
        v_now,
        'DELETE',
        @audit_user_id,
        USER()
    );
END//


-- Append-only: the only allowed UPDATE is closing the current
-- version (ValidTo NULL -> a time). Nothing else may change.
DROP TRIGGER IF EXISTS trg_DocumentVersionHistory_AppendOnlyUpdate//

CREATE TRIGGER trg_DocumentVersionHistory_AppendOnlyUpdate
BEFORE UPDATE ON DocumentVersionHistory
FOR EACH ROW
BEGIN
    IF OLD.ValidTo IS NOT NULL
       OR NEW.ValidTo IS NULL
       OR NOT (NEW.HistoryID <=> OLD.HistoryID)
       OR NOT (NEW.DocumentVersionID <=> OLD.DocumentVersionID)
       OR NOT (NEW.DocumentID <=> OLD.DocumentID)
       OR NOT (NEW.VersionNumber <=> OLD.VersionNumber)
       OR NOT (NEW.EffectiveInformation <=> OLD.EffectiveInformation)
       OR NOT (NEW.CreatedDateTime <=> OLD.CreatedDateTime)
       OR NOT (NEW.CreatedByUserID <=> OLD.CreatedByUserID)
       OR NOT (NEW.CurrentVersionStatusID <=> OLD.CurrentVersionStatusID)
       OR NOT (NEW.LockedDateTime <=> OLD.LockedDateTime)
       OR NOT (NEW.ValidFrom <=> OLD.ValidFrom)
       OR NOT (NEW.ChangeType <=> OLD.ChangeType)
       OR NOT (NEW.ChangedByUserID <=> OLD.ChangedByUserID)
       OR NOT (NEW.ChangedByDbLogin <=> OLD.ChangedByDbLogin)
    THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'DocumentVersionHistory is append-only: only closing the current version is allowed.';
    END IF;
END//


DROP TRIGGER IF EXISTS trg_DocumentVersionHistory_PreventDelete//

CREATE TRIGGER trg_DocumentVersionHistory_PreventDelete
BEFORE DELETE ON DocumentVersionHistory
FOR EACH ROW
BEGIN
    SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT =
            'DocumentVersionHistory is append-only: history rows may not be deleted.';
END//

DELIMITER ;

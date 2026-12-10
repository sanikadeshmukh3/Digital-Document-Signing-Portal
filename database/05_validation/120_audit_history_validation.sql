-- ============================================================
-- File: database/05_validation/120_audit_history_validation.sql
-- Project: Document Workflow and E-signing Portal
--
-- Purpose:
--   Build-time checks for schema 1.6.0 (audit trail).
--   Design: docs/Audit_Trail_Design.md (section 12)
--   Fails the build (SIGNAL 45000) if:
--     - a history table, capture/append-only trigger or
--       vw_AuditGrid is missing
--     - a history table is missing a column of its source table,
--       or has it with a different type (column drift: a column
--       added to a core table but not to its history would stop
--       being audited, silently)
--     - a live record does not have exactly one current version,
--       or a current version has no live record
--     - a current version differs from its live row (a write
--       bypassed the capture triggers)
--     - any role or user holds INSERT/UPDATE/DELETE on history
-- ============================================================

DELIMITER $$

DROP PROCEDURE IF EXISTS sp__validate_audit_history $$

CREATE PROCEDURE sp__validate_audit_history()
BEGIN
    DECLARE v_count INT;

    -- ----- 1. Objects -----
    SELECT COUNT(*) INTO v_count
    FROM information_schema.TABLES
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_TYPE = 'BASE TABLE'
      AND TABLE_NAME IN ('DocumentHistory', 'DocumentVersionHistory',
                         'WorkflowHistory', 'WorkflowStepHistory',
                         'WorkflowParticipantHistory');
    IF v_count <> 5 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: not all 5 history tables are present.';
    END IF;

    -- 3 capture triggers per core table + 2 append-only per history table
    SELECT COUNT(*) INTO v_count
    FROM information_schema.TRIGGERS
    WHERE TRIGGER_SCHEMA = DATABASE()
      AND (TRIGGER_NAME LIKE 'trg\_%\_HistoryInsert'
           OR TRIGGER_NAME LIKE 'trg\_%\_HistoryUpdate'
           OR TRIGGER_NAME LIKE 'trg\_%\_HistoryDelete'
           OR TRIGGER_NAME LIKE 'trg\_%History\_AppendOnlyUpdate'
           OR TRIGGER_NAME LIKE 'trg\_%History\_PreventDelete');
    IF v_count <> 25 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: expected 25 history triggers (15 capture + 10 append-only).';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM information_schema.VIEWS
    WHERE TABLE_SCHEMA = DATABASE()
      AND TABLE_NAME = 'vw_AuditGrid';
    IF v_count <> 1 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: view vw_AuditGrid is missing.';
    END IF;

    -- ----- 2. Column drift: every source column is mirrored -----
    SELECT COUNT(*) INTO v_count
    FROM information_schema.COLUMNS src
    LEFT JOIN information_schema.COLUMNS hist
           ON hist.TABLE_SCHEMA = src.TABLE_SCHEMA
          AND hist.TABLE_NAME = CONCAT(src.TABLE_NAME, 'History')
          AND hist.COLUMN_NAME = src.COLUMN_NAME
          AND hist.COLUMN_TYPE = src.COLUMN_TYPE
    WHERE src.TABLE_SCHEMA = DATABASE()
      AND src.TABLE_NAME IN ('Document', 'DocumentVersion', 'Workflow',
                             'WorkflowStep', 'WorkflowParticipant')
      AND hist.COLUMN_NAME IS NULL;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a history table is missing a source column (or has a different type).';
    END IF;

    -- ----- 3. Exactly one current version per live record -----
    SELECT COUNT(*) INTO v_count
    FROM Document d
    WHERE (SELECT COUNT(*) FROM DocumentHistory h
           WHERE h.DocumentID = d.DocumentID AND h.ValidTo IS NULL) <> 1;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a Document does not have exactly one current history version.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM DocumentVersion d
    WHERE (SELECT COUNT(*) FROM DocumentVersionHistory h
           WHERE h.DocumentVersionID = d.DocumentVersionID AND h.ValidTo IS NULL) <> 1;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a DocumentVersion does not have exactly one current history version.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM Workflow d
    WHERE (SELECT COUNT(*) FROM WorkflowHistory h
           WHERE h.WorkflowID = d.WorkflowID AND h.ValidTo IS NULL) <> 1;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a Workflow does not have exactly one current history version.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM WorkflowStep d
    WHERE (SELECT COUNT(*) FROM WorkflowStepHistory h
           WHERE h.WorkflowStepID = d.WorkflowStepID AND h.ValidTo IS NULL) <> 1;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a WorkflowStep does not have exactly one current history version.';
    END IF;

    SELECT COUNT(*) INTO v_count
    FROM WorkflowParticipant d
    WHERE (SELECT COUNT(*) FROM WorkflowParticipantHistory h
           WHERE h.WorkflowParticipantID = d.WorkflowParticipantID
             AND h.ValidTo IS NULL) <> 1;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a WorkflowParticipant does not have exactly one current history version.';
    END IF;

    -- ----- 4. No current version for a record that no longer exists -----
    SELECT
        (SELECT COUNT(*) FROM DocumentHistory h
         WHERE h.ValidTo IS NULL
           AND NOT EXISTS (SELECT 1 FROM Document d WHERE d.DocumentID = h.DocumentID))
      + (SELECT COUNT(*) FROM DocumentVersionHistory h
         WHERE h.ValidTo IS NULL
           AND NOT EXISTS (SELECT 1 FROM DocumentVersion d
                           WHERE d.DocumentVersionID = h.DocumentVersionID))
      + (SELECT COUNT(*) FROM WorkflowHistory h
         WHERE h.ValidTo IS NULL
           AND NOT EXISTS (SELECT 1 FROM Workflow d WHERE d.WorkflowID = h.WorkflowID))
      + (SELECT COUNT(*) FROM WorkflowStepHistory h
         WHERE h.ValidTo IS NULL
           AND NOT EXISTS (SELECT 1 FROM WorkflowStep d
                           WHERE d.WorkflowStepID = h.WorkflowStepID))
      + (SELECT COUNT(*) FROM WorkflowParticipantHistory h
         WHERE h.ValidTo IS NULL
           AND NOT EXISTS (SELECT 1 FROM WorkflowParticipant d
                           WHERE d.WorkflowParticipantID = h.WorkflowParticipantID))
    INTO v_count;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a current history version exists for a deleted record.';
    END IF;

    -- ----- 5. Current version = live row (no write bypassed capture) -----
    SELECT
        (SELECT COUNT(*) FROM Document d
         JOIN DocumentHistory h ON h.DocumentID = d.DocumentID AND h.ValidTo IS NULL
         WHERE NOT (h.Title <=> d.Title)
            OR NOT (h.OwnerUserID <=> d.OwnerUserID)
            OR NOT (h.ClassificationID <=> d.ClassificationID)
            OR NOT (h.LifecycleStatusID <=> d.LifecycleStatusID))
      + (SELECT COUNT(*) FROM DocumentVersion d
         JOIN DocumentVersionHistory h
           ON h.DocumentVersionID = d.DocumentVersionID AND h.ValidTo IS NULL
         WHERE NOT (h.CurrentVersionStatusID <=> d.CurrentVersionStatusID)
            OR NOT (h.LockedDateTime <=> d.LockedDateTime))
      + (SELECT COUNT(*) FROM Workflow d
         JOIN WorkflowHistory h ON h.WorkflowID = d.WorkflowID AND h.ValidTo IS NULL
         WHERE NOT (h.WorkflowStatusID <=> d.WorkflowStatusID)
            OR NOT (h.CompletionDateTime <=> d.CompletionDateTime)
            OR NOT (h.CancellationDateTime <=> d.CancellationDateTime))
      + (SELECT COUNT(*) FROM WorkflowStep d
         JOIN WorkflowStepHistory h
           ON h.WorkflowStepID = d.WorkflowStepID AND h.ValidTo IS NULL
         WHERE NOT (h.StepStatusID <=> d.StepStatusID)
            OR NOT (h.CompletionDateTime <=> d.CompletionDateTime))
      + (SELECT COUNT(*) FROM WorkflowParticipant d
         JOIN WorkflowParticipantHistory h
           ON h.WorkflowParticipantID = d.WorkflowParticipantID AND h.ValidTo IS NULL
         WHERE NOT (h.AssignmentStatusID <=> d.AssignmentStatusID)
            OR NOT (h.CompletionDateTime <=> d.CompletionDateTime))
    INTO v_count;
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a current history version does not match its live row.';
    END IF;

    -- ----- 6. History is read-only for every role and user -----
    SELECT COUNT(*) INTO v_count
    FROM mysql.tables_priv
    WHERE Db = DATABASE()
      AND Table_name IN ('DocumentHistory', 'DocumentVersionHistory',
                         'WorkflowHistory', 'WorkflowStepHistory',
                         'WorkflowParticipantHistory')
      AND (FIND_IN_SET('Insert', Table_priv)
           OR FIND_IN_SET('Update', Table_priv)
           OR FIND_IN_SET('Delete', Table_priv));
    IF v_count <> 0 THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Audit validation failed: a role or user holds INSERT/UPDATE/DELETE on a history table.';
    END IF;

    SELECT 'Audit history validation passed' AS Result;
END $$

DELIMITER ;

CALL sp__validate_audit_history();

DROP PROCEDURE IF EXISTS sp__validate_audit_history;

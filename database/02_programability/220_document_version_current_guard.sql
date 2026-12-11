-- ============================================================
-- File: database/02_programability/220_document_version_current_guard.sql
--
-- Purpose:
--   Enforce at most one CURRENT DocumentVersion per Document
--   even when writes bypass sp_create_document_version().
--
-- Concurrency:
--   Locks the parent Document row before checking existing
--   CURRENT versions, serializing competing writes per document.
-- ============================================================

DELIMITER //

DROP TRIGGER IF EXISTS trg_DocumentVersion_OneCurrentInsert//

CREATE TRIGGER trg_DocumentVersion_OneCurrentInsert
BEFORE INSERT ON DocumentVersion
FOR EACH ROW
BEGIN
    DECLARE v_current_status_id BIGINT UNSIGNED;
    DECLARE v_existing_current_count INT DEFAULT 0;
    DECLARE v_document_lock BIGINT UNSIGNED;

    -- Resolve CURRENT status.
    SELECT ReferenceDataID
      INTO v_current_status_id
      FROM ReferenceData
     WHERE DomainName = 'DOCUMENT_VERSION_STATUS'
       AND Code = 'CURRENT'
       AND IsActive = TRUE
     LIMIT 1;

    IF v_current_status_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'CURRENT document version status is not configured.';
    END IF;

    -- Only perform the uniqueness check when the new row
    -- is actually being created as CURRENT.
    IF NEW.CurrentVersionStatusID = v_current_status_id THEN

        -- Serialize competing version writes for this document.
        SELECT DocumentID
          INTO v_document_lock
          FROM Document
         WHERE DocumentID = NEW.DocumentID
         FOR UPDATE;

        IF v_document_lock IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Document does not exist.';
        END IF;

        SELECT COUNT(*)
          INTO v_existing_current_count
          FROM DocumentVersion
         WHERE DocumentID = NEW.DocumentID
           AND CurrentVersionStatusID = v_current_status_id;

        IF v_existing_current_count > 0 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Document already has a CURRENT version.';
        END IF;

    END IF;
END//


DROP TRIGGER IF EXISTS trg_DocumentVersion_OneCurrentUpdate//

CREATE TRIGGER trg_DocumentVersion_OneCurrentUpdate
BEFORE UPDATE ON DocumentVersion
FOR EACH ROW
BEGIN
    DECLARE v_current_status_id BIGINT UNSIGNED;
    DECLARE v_existing_current_count INT DEFAULT 0;
    DECLARE v_document_lock BIGINT UNSIGNED;

    SELECT ReferenceDataID
      INTO v_current_status_id
      FROM ReferenceData
     WHERE DomainName = 'DOCUMENT_VERSION_STATUS'
       AND Code = 'CURRENT'
       AND IsActive = TRUE
     LIMIT 1;

    IF v_current_status_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'CURRENT document version status is not configured.';
    END IF;

    -- Only check when this update would make the row CURRENT,
    -- or move a CURRENT row to another Document.
    IF NEW.CurrentVersionStatusID = v_current_status_id
       AND (
            OLD.CurrentVersionStatusID <> v_current_status_id
            OR NEW.DocumentID <> OLD.DocumentID
       ) THEN

        SELECT DocumentID
          INTO v_document_lock
          FROM Document
         WHERE DocumentID = NEW.DocumentID
         FOR UPDATE;

        IF v_document_lock IS NULL THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Document does not exist.';
        END IF;

        SELECT COUNT(*)
          INTO v_existing_current_count
          FROM DocumentVersion
         WHERE DocumentID = NEW.DocumentID
           AND CurrentVersionStatusID = v_current_status_id
           AND DocumentVersionID <> OLD.DocumentVersionID;

        IF v_existing_current_count > 0 THEN
            SIGNAL SQLSTATE '45000'
                SET MESSAGE_TEXT =
                    'Document already has a CURRENT version.';
        END IF;

    END IF;
END//

DELIMITER ;
-- ============================================================
-- File: database/01_schema/120_document_history_tables.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Temporal history tables for Document and DocumentVersion.
--   Design: docs/Audit_Trail_Design.md
--
--   Each history table mirrors EVERY column of its source table,
--   then adds the temporal metadata:
--     HistoryID         version sequence (tie-breaker)
--     ValidFrom         when this version became true
--     ValidTo           when it stopped being true (NULL = current)
--     ChangeType        INSERT / UPDATE / DELETE / BASELINE
--     ChangedByUserID   portal user who caused the change
--     ChangedByDbLogin  database login that ran the write
--
--   Mirrored columns carry NO foreign keys, UNIQUE or CHECK
--   constraints: history must keep any value that was ever
--   valid, even if rules or referenced rows change later.
--
--   Rows are written only by the capture triggers in
--   database/02_programability/170_document_history_triggers.sql
-- ============================================================


-- ------------------------------------------------------------
-- DocumentHistory
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS DocumentHistory (
    HistoryID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Mirror of Document
    DocumentID BIGINT UNSIGNED NOT NULL,
    Title VARCHAR(255) NOT NULL,
    BusinessDescription TEXT NULL,
    OwnerUserID BIGINT UNSIGNED NOT NULL,
    ClassificationID BIGINT UNSIGNED NOT NULL,
    LifecycleStatusID BIGINT UNSIGNED NOT NULL,
    CreatedDateTime DATETIME NOT NULL,
    UpdatedDateTime DATETIME NOT NULL,

    -- Temporal metadata
    ValidFrom DATETIME(6) NOT NULL,
    ValidTo DATETIME(6) NULL,
    ChangeType VARCHAR(10) NOT NULL,
    ChangedByUserID BIGINT UNSIGNED NULL,
    ChangedByDbLogin VARCHAR(288) NOT NULL,

    CONSTRAINT pk_DocumentHistory
        PRIMARY KEY (HistoryID),

    CONSTRAINT chk_DocumentHistory_ChangeType
        CHECK (ChangeType IN ('INSERT', 'UPDATE', 'DELETE', 'BASELINE')),

    CONSTRAINT chk_DocumentHistory_Validity
        CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom),

    INDEX ix_DocumentHistory_Record (DocumentID, ValidFrom, HistoryID)
);


-- ------------------------------------------------------------
-- DocumentVersionHistory
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS DocumentVersionHistory (
    HistoryID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Mirror of DocumentVersion
    DocumentVersionID BIGINT UNSIGNED NOT NULL,
    DocumentID BIGINT UNSIGNED NOT NULL,
    VersionNumber INT UNSIGNED NOT NULL,
    EffectiveInformation TEXT NULL,
    CreatedDateTime DATETIME NOT NULL,
    CreatedByUserID BIGINT UNSIGNED NOT NULL,
    CurrentVersionStatusID BIGINT UNSIGNED NOT NULL,
    LockedDateTime DATETIME NULL,

    -- Temporal metadata
    ValidFrom DATETIME(6) NOT NULL,
    ValidTo DATETIME(6) NULL,
    ChangeType VARCHAR(10) NOT NULL,
    ChangedByUserID BIGINT UNSIGNED NULL,
    ChangedByDbLogin VARCHAR(288) NOT NULL,

    CONSTRAINT pk_DocumentVersionHistory
        PRIMARY KEY (HistoryID),

    CONSTRAINT chk_DocumentVersionHistory_ChangeType
        CHECK (ChangeType IN ('INSERT', 'UPDATE', 'DELETE', 'BASELINE')),

    CONSTRAINT chk_DocumentVersionHistory_Validity
        CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom),

    INDEX ix_DocumentVersionHistory_Record
        (DocumentVersionID, ValidFrom, HistoryID),

    INDEX ix_DocumentVersionHistory_Document (DocumentID)
);

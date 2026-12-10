-- ============================================================
-- File: database/01_schema/130_workflow_history_tables.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Temporal history tables for Workflow and WorkflowStep.
--   Same shape as 120_document_history_tables.sql: every source
--   column mirrored, plus the temporal metadata columns.
--   Design: docs/Audit_Trail_Design.md
--
--   Rows are written only by the capture triggers in
--   database/02_programability/180_workflow_history_triggers.sql
-- ============================================================


-- ------------------------------------------------------------
-- WorkflowHistory
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS WorkflowHistory (
    HistoryID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Mirror of Workflow
    WorkflowID BIGINT UNSIGNED NOT NULL,
    DocumentID BIGINT UNSIGNED NOT NULL,
    DocumentVersionID BIGINT UNSIGNED NOT NULL,
    InitiatorUserID BIGINT UNSIGNED NOT NULL,
    WorkflowPurposeTypeID BIGINT UNSIGNED NOT NULL,
    WorkflowStatusID BIGINT UNSIGNED NOT NULL,
    StartDateTime DATETIME NULL,
    CompletionDateTime DATETIME NULL,
    CancellationDateTime DATETIME NULL,
    CancellationReason VARCHAR(500) NULL,
    ExpirationDateTime DATETIME NULL,

    -- Temporal metadata
    ValidFrom DATETIME(6) NOT NULL,
    ValidTo DATETIME(6) NULL,
    ChangeType VARCHAR(10) NOT NULL,
    ChangedByUserID BIGINT UNSIGNED NULL,
    ChangedByDbLogin VARCHAR(288) NOT NULL,

    CONSTRAINT pk_WorkflowHistory
        PRIMARY KEY (HistoryID),

    CONSTRAINT chk_WorkflowHistory_ChangeType
        CHECK (ChangeType IN ('INSERT', 'UPDATE', 'DELETE', 'BASELINE')),

    CONSTRAINT chk_WorkflowHistory_Validity
        CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom),

    INDEX ix_WorkflowHistory_Record (WorkflowID, ValidFrom, HistoryID),

    INDEX ix_WorkflowHistory_Document (DocumentID)
);


-- ------------------------------------------------------------
-- WorkflowStepHistory
-- ------------------------------------------------------------

CREATE TABLE IF NOT EXISTS WorkflowStepHistory (
    HistoryID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Mirror of WorkflowStep
    WorkflowStepID BIGINT UNSIGNED NOT NULL,
    WorkflowID BIGINT UNSIGNED NOT NULL,
    SequenceNumber INT UNSIGNED NOT NULL,
    StepTypeID BIGINT UNSIGNED NOT NULL,
    RequiredPolicy VARCHAR(30) NOT NULL,
    StepStatusID BIGINT UNSIGNED NOT NULL,
    ActivationDateTime DATETIME NULL,
    CompletionDateTime DATETIME NULL,
    DueDateTime DATETIME NULL,

    -- Temporal metadata
    ValidFrom DATETIME(6) NOT NULL,
    ValidTo DATETIME(6) NULL,
    ChangeType VARCHAR(10) NOT NULL,
    ChangedByUserID BIGINT UNSIGNED NULL,
    ChangedByDbLogin VARCHAR(288) NOT NULL,

    CONSTRAINT pk_WorkflowStepHistory
        PRIMARY KEY (HistoryID),

    CONSTRAINT chk_WorkflowStepHistory_ChangeType
        CHECK (ChangeType IN ('INSERT', 'UPDATE', 'DELETE', 'BASELINE')),

    CONSTRAINT chk_WorkflowStepHistory_Validity
        CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom),

    INDEX ix_WorkflowStepHistory_Record
        (WorkflowStepID, ValidFrom, HistoryID),

    INDEX ix_WorkflowStepHistory_Workflow (WorkflowID)
);

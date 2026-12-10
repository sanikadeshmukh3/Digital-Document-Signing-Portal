-- ============================================================
-- File: database/01_schema/140_workflow_participant_history_table.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Temporal history table for WorkflowParticipant.
--   Same shape as 120_document_history_tables.sql: every source
--   column mirrored, plus the temporal metadata columns.
--   Design: docs/Audit_Trail_Design.md
--
--   Signature and ApprovalDecision are NOT given history tables:
--   they are immutable (trg_Signature_Prevent*,
--   trg_ApprovalDecision_Prevent*), so each row only ever has
--   one version, which the table itself already stores.
--
--   Rows are written only by the capture triggers in
--   database/02_programability/190_workflow_participant_history_triggers.sql
-- ============================================================


CREATE TABLE IF NOT EXISTS WorkflowParticipantHistory (
    HistoryID BIGINT UNSIGNED AUTO_INCREMENT,

    -- Mirror of WorkflowParticipant
    WorkflowParticipantID BIGINT UNSIGNED NOT NULL,
    WorkflowStepID BIGINT UNSIGNED NOT NULL,
    UserID BIGINT UNSIGNED NOT NULL,
    RoleID BIGINT UNSIGNED NOT NULL,
    AssignedActionID BIGINT UNSIGNED NOT NULL,
    AssignmentStatusID BIGINT UNSIGNED NOT NULL,
    RequiredFlag BOOLEAN NOT NULL,
    ActivationDateTime DATETIME NULL,
    CompletionDateTime DATETIME NULL,
    DueDateTime DATETIME NULL,

    -- Temporal metadata
    ValidFrom DATETIME(6) NOT NULL,
    ValidTo DATETIME(6) NULL,
    ChangeType VARCHAR(10) NOT NULL,
    ChangedByUserID BIGINT UNSIGNED NULL,
    ChangedByDbLogin VARCHAR(288) NOT NULL,

    CONSTRAINT pk_WorkflowParticipantHistory
        PRIMARY KEY (HistoryID),

    CONSTRAINT chk_WorkflowParticipantHistory_ChangeType
        CHECK (ChangeType IN ('INSERT', 'UPDATE', 'DELETE', 'BASELINE')),

    CONSTRAINT chk_WorkflowParticipantHistory_Validity
        CHECK (ValidTo IS NULL OR ValidTo >= ValidFrom),

    INDEX ix_WorkflowParticipantHistory_Record
        (WorkflowParticipantID, ValidFrom, HistoryID),

    INDEX ix_WorkflowParticipantHistory_Step (WorkflowStepID)
);

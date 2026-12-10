-- ============================================================
-- File: database/04_seed/060_audit_history_baseline.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   Give every record that existed BEFORE the history triggers
--   were created one starting version, so every live record has
--   exactly one current version (ValidTo IS NULL).
--   Design: docs/Audit_Trail_Design.md (section 6)
--
--   - ChangeType = 'BASELINE', ValidFrom = migration time.
--     The current values are not necessarily the values at
--     creation, so back-dating them to CreatedDateTime would be
--     false. BASELINE says: history starts here.
--   - ChangedByUserID = NULL (no portal user made this change);
--     ChangedByDbLogin = the build login.
--   - Idempotent: a record that already has any history row is
--     skipped, so re-running adds nothing.
-- ============================================================


SET @baseline_time = NOW(6);


-- ------------------------------------------------------------
-- Document
-- ------------------------------------------------------------

INSERT INTO DocumentHistory (
    DocumentID, Title, BusinessDescription, OwnerUserID,
    ClassificationID, LifecycleStatusID, CreatedDateTime,
    UpdatedDateTime,
    ValidFrom, ValidTo, ChangeType, ChangedByUserID, ChangedByDbLogin
)
SELECT
    d.DocumentID, d.Title, d.BusinessDescription, d.OwnerUserID,
    d.ClassificationID, d.LifecycleStatusID, d.CreatedDateTime,
    d.UpdatedDateTime,
    @baseline_time, NULL, 'BASELINE', NULL, USER()
FROM Document d
WHERE NOT EXISTS (
    SELECT 1 FROM DocumentHistory h
    WHERE h.DocumentID = d.DocumentID
);


-- ------------------------------------------------------------
-- DocumentVersion
-- ------------------------------------------------------------

INSERT INTO DocumentVersionHistory (
    DocumentVersionID, DocumentID, VersionNumber, EffectiveInformation,
    CreatedDateTime, CreatedByUserID, CurrentVersionStatusID,
    LockedDateTime,
    ValidFrom, ValidTo, ChangeType, ChangedByUserID, ChangedByDbLogin
)
SELECT
    dv.DocumentVersionID, dv.DocumentID, dv.VersionNumber,
    dv.EffectiveInformation, dv.CreatedDateTime, dv.CreatedByUserID,
    dv.CurrentVersionStatusID, dv.LockedDateTime,
    @baseline_time, NULL, 'BASELINE', NULL, USER()
FROM DocumentVersion dv
WHERE NOT EXISTS (
    SELECT 1 FROM DocumentVersionHistory h
    WHERE h.DocumentVersionID = dv.DocumentVersionID
);


-- ------------------------------------------------------------
-- Workflow
-- ------------------------------------------------------------

INSERT INTO WorkflowHistory (
    WorkflowID, DocumentID, DocumentVersionID, InitiatorUserID,
    WorkflowPurposeTypeID, WorkflowStatusID, StartDateTime,
    CompletionDateTime, CancellationDateTime, CancellationReason,
    ExpirationDateTime,
    ValidFrom, ValidTo, ChangeType, ChangedByUserID, ChangedByDbLogin
)
SELECT
    w.WorkflowID, w.DocumentID, w.DocumentVersionID, w.InitiatorUserID,
    w.WorkflowPurposeTypeID, w.WorkflowStatusID, w.StartDateTime,
    w.CompletionDateTime, w.CancellationDateTime, w.CancellationReason,
    w.ExpirationDateTime,
    @baseline_time, NULL, 'BASELINE', NULL, USER()
FROM Workflow w
WHERE NOT EXISTS (
    SELECT 1 FROM WorkflowHistory h
    WHERE h.WorkflowID = w.WorkflowID
);


-- ------------------------------------------------------------
-- WorkflowStep
-- ------------------------------------------------------------

INSERT INTO WorkflowStepHistory (
    WorkflowStepID, WorkflowID, SequenceNumber, StepTypeID,
    RequiredPolicy, StepStatusID, ActivationDateTime,
    CompletionDateTime, DueDateTime,
    ValidFrom, ValidTo, ChangeType, ChangedByUserID, ChangedByDbLogin
)
SELECT
    s.WorkflowStepID, s.WorkflowID, s.SequenceNumber, s.StepTypeID,
    s.RequiredPolicy, s.StepStatusID, s.ActivationDateTime,
    s.CompletionDateTime, s.DueDateTime,
    @baseline_time, NULL, 'BASELINE', NULL, USER()
FROM WorkflowStep s
WHERE NOT EXISTS (
    SELECT 1 FROM WorkflowStepHistory h
    WHERE h.WorkflowStepID = s.WorkflowStepID
);


-- ------------------------------------------------------------
-- WorkflowParticipant
-- ------------------------------------------------------------

INSERT INTO WorkflowParticipantHistory (
    WorkflowParticipantID, WorkflowStepID, UserID, RoleID,
    AssignedActionID, AssignmentStatusID, RequiredFlag,
    ActivationDateTime, CompletionDateTime, DueDateTime,
    ValidFrom, ValidTo, ChangeType, ChangedByUserID, ChangedByDbLogin
)
SELECT
    p.WorkflowParticipantID, p.WorkflowStepID, p.UserID, p.RoleID,
    p.AssignedActionID, p.AssignmentStatusID, p.RequiredFlag,
    p.ActivationDateTime, p.CompletionDateTime, p.DueDateTime,
    @baseline_time, NULL, 'BASELINE', NULL, USER()
FROM WorkflowParticipant p
WHERE NOT EXISTS (
    SELECT 1 FROM WorkflowParticipantHistory h
    WHERE h.WorkflowParticipantID = p.WorkflowParticipantID
);

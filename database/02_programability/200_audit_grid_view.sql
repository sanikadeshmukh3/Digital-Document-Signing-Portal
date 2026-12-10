-- ============================================================
-- File: database/02_programability/200_audit_grid_view.sql
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.6.0 (Audit trail - temporal history)
--
-- Purpose:
--   vw_AuditGrid: ONE denormalized grid across the five history
--   tables. One row = one attribute change on one record.
--   Design: docs/Audit_Trail_Design.md (section 8)
--
-- How it works, per history table:
--   1. LAG(col) OVER (PARTITION BY <record id>
--                     ORDER BY ValidFrom, HistoryID)
--      puts each version's previous value next to its value.
--   2. A LATERAL block lists the audited attributes once each
--      (one UNION ALL branch per attribute), giving one row per
--      attribute per version.
--   3. The outer query keeps only real changes. MySQL's null-safe
--      <=> is used, so NULL -> value counts as a change.
--
--   INSERT / BASELINE versions have no previous version: their
--   values show as NULL -> value. DELETE tombstones show
--   value -> NULL.
--
--   ReferenceData IDs are shown as codes (ACTIVE, not 12).
--
--   WorkflowID / DocumentID let one search cover a record and
--   its children: workflow 42 returns changes to the workflow,
--   its steps and its participants.
--
-- Not stamped in DatabaseObjectVersion: new objects only.
-- ============================================================


CREATE OR REPLACE VIEW vw_AuditGrid AS

WITH

-- ------------------------------------------------------------
-- Document versions with their previous values
-- ------------------------------------------------------------
doc AS (
    SELECT
        h.HistoryID, h.ValidFrom, h.ChangeType,
        h.ChangedByUserID, h.ChangedByDbLogin,
        h.DocumentID AS EntityID,
        CAST(NULL AS UNSIGNED) AS WorkflowID,
        h.DocumentID,

        h.Title,
        LAG(h.Title) OVER w AS PrevTitle,

        h.BusinessDescription,
        LAG(h.BusinessDescription) OVER w AS PrevBusinessDescription,

        h.OwnerUserID,
        LAG(h.OwnerUserID) OVER w AS PrevOwnerUserID,

        cls.Code AS Classification,
        LAG(cls.Code) OVER w AS PrevClassification,

        lcs.Code AS LifecycleStatus,
        LAG(lcs.Code) OVER w AS PrevLifecycleStatus

    FROM DocumentHistory h
    LEFT JOIN ReferenceData cls ON cls.ReferenceDataID = h.ClassificationID
    LEFT JOIN ReferenceData lcs ON lcs.ReferenceDataID = h.LifecycleStatusID
    WINDOW w AS (PARTITION BY h.DocumentID ORDER BY h.ValidFrom, h.HistoryID)
),

-- ------------------------------------------------------------
-- DocumentVersion versions
-- ------------------------------------------------------------
dv AS (
    SELECT
        h.HistoryID, h.ValidFrom, h.ChangeType,
        h.ChangedByUserID, h.ChangedByDbLogin,
        h.DocumentVersionID AS EntityID,
        CAST(NULL AS UNSIGNED) AS WorkflowID,
        h.DocumentID,

        h.EffectiveInformation,
        LAG(h.EffectiveInformation) OVER w AS PrevEffectiveInformation,

        vs.Code AS VersionStatus,
        LAG(vs.Code) OVER w AS PrevVersionStatus,

        h.LockedDateTime,
        LAG(h.LockedDateTime) OVER w AS PrevLockedDateTime

    FROM DocumentVersionHistory h
    LEFT JOIN ReferenceData vs ON vs.ReferenceDataID = h.CurrentVersionStatusID
    WINDOW w AS (PARTITION BY h.DocumentVersionID ORDER BY h.ValidFrom, h.HistoryID)
),

-- ------------------------------------------------------------
-- Workflow versions
-- ------------------------------------------------------------
wf AS (
    SELECT
        h.HistoryID, h.ValidFrom, h.ChangeType,
        h.ChangedByUserID, h.ChangedByDbLogin,
        h.WorkflowID AS EntityID,
        h.WorkflowID,
        h.DocumentID,

        h.DocumentVersionID,
        LAG(h.DocumentVersionID) OVER w AS PrevDocumentVersionID,

        ws.Code AS WorkflowStatus,
        LAG(ws.Code) OVER w AS PrevWorkflowStatus,

        h.StartDateTime,
        LAG(h.StartDateTime) OVER w AS PrevStartDateTime,

        h.CompletionDateTime,
        LAG(h.CompletionDateTime) OVER w AS PrevCompletionDateTime,

        h.CancellationDateTime,
        LAG(h.CancellationDateTime) OVER w AS PrevCancellationDateTime,

        h.CancellationReason,
        LAG(h.CancellationReason) OVER w AS PrevCancellationReason,

        h.ExpirationDateTime,
        LAG(h.ExpirationDateTime) OVER w AS PrevExpirationDateTime

    FROM WorkflowHistory h
    LEFT JOIN ReferenceData ws ON ws.ReferenceDataID = h.WorkflowStatusID
    WINDOW w AS (PARTITION BY h.WorkflowID ORDER BY h.ValidFrom, h.HistoryID)
),

-- ------------------------------------------------------------
-- WorkflowStep versions
-- ------------------------------------------------------------
st AS (
    SELECT
        h.HistoryID, h.ValidFrom, h.ChangeType,
        h.ChangedByUserID, h.ChangedByDbLogin,
        h.WorkflowStepID AS EntityID,
        h.WorkflowID,
        w0.DocumentID,

        ss.Code AS StepStatus,
        LAG(ss.Code) OVER w AS PrevStepStatus,

        h.ActivationDateTime,
        LAG(h.ActivationDateTime) OVER w AS PrevActivationDateTime,

        h.CompletionDateTime,
        LAG(h.CompletionDateTime) OVER w AS PrevCompletionDateTime,

        h.DueDateTime,
        LAG(h.DueDateTime) OVER w AS PrevDueDateTime

    FROM WorkflowStepHistory h
    LEFT JOIN Workflow w0 ON w0.WorkflowID = h.WorkflowID
    LEFT JOIN ReferenceData ss ON ss.ReferenceDataID = h.StepStatusID
    WINDOW w AS (PARTITION BY h.WorkflowStepID ORDER BY h.ValidFrom, h.HistoryID)
),

-- ------------------------------------------------------------
-- WorkflowParticipant versions
-- ------------------------------------------------------------
pt AS (
    SELECT
        h.HistoryID, h.ValidFrom, h.ChangeType,
        h.ChangedByUserID, h.ChangedByDbLogin,
        h.WorkflowParticipantID AS EntityID,
        s0.WorkflowID,
        w0.DocumentID,

        ast.Code AS AssignmentStatus,
        LAG(ast.Code) OVER w AS PrevAssignmentStatus,

        h.ActivationDateTime,
        LAG(h.ActivationDateTime) OVER w AS PrevActivationDateTime,

        h.CompletionDateTime,
        LAG(h.CompletionDateTime) OVER w AS PrevCompletionDateTime,

        h.DueDateTime,
        LAG(h.DueDateTime) OVER w AS PrevDueDateTime

    FROM WorkflowParticipantHistory h
    LEFT JOIN WorkflowStep s0 ON s0.WorkflowStepID = h.WorkflowStepID
    LEFT JOIN Workflow w0 ON w0.WorkflowID = s0.WorkflowID
    LEFT JOIN ReferenceData ast ON ast.ReferenceDataID = h.AssignmentStatusID
    WINDOW w AS (PARTITION BY h.WorkflowParticipantID ORDER BY h.ValidFrom, h.HistoryID)
),

-- ------------------------------------------------------------
-- One row per audited attribute per version (unfiltered)
-- ------------------------------------------------------------
attr AS (
    SELECT 'DOCUMENT' AS EntityName, x.EntityID, x.WorkflowID, x.DocumentID,
           x.HistoryID, x.ValidFrom, x.ChangeType,
           x.ChangedByUserID, x.ChangedByDbLogin,
           a.AttributeName, a.PrevValue, a.CurValue
    FROM doc x
    JOIN LATERAL (
        SELECT 'Title' AS AttributeName,
               CAST(x.PrevTitle AS CHAR) AS PrevValue,
               CAST(x.Title AS CHAR) AS CurValue
        UNION ALL
        SELECT 'BusinessDescription',
               CAST(x.PrevBusinessDescription AS CHAR),
               CAST(x.BusinessDescription AS CHAR)
        UNION ALL
        SELECT 'OwnerUserID',
               CAST(x.PrevOwnerUserID AS CHAR),
               CAST(x.OwnerUserID AS CHAR)
        UNION ALL
        SELECT 'Classification', x.PrevClassification, x.Classification
        UNION ALL
        SELECT 'LifecycleStatus', x.PrevLifecycleStatus, x.LifecycleStatus
    ) a ON TRUE

    UNION ALL

    SELECT 'DOCUMENT_VERSION', x.EntityID, x.WorkflowID, x.DocumentID,
           x.HistoryID, x.ValidFrom, x.ChangeType,
           x.ChangedByUserID, x.ChangedByDbLogin,
           a.AttributeName, a.PrevValue, a.CurValue
    FROM dv x
    JOIN LATERAL (
        SELECT 'EffectiveInformation' AS AttributeName,
               CAST(x.PrevEffectiveInformation AS CHAR) AS PrevValue,
               CAST(x.EffectiveInformation AS CHAR) AS CurValue
        UNION ALL
        SELECT 'VersionStatus', x.PrevVersionStatus, x.VersionStatus
        UNION ALL
        SELECT 'LockedDateTime',
               CAST(x.PrevLockedDateTime AS CHAR),
               CAST(x.LockedDateTime AS CHAR)
    ) a ON TRUE

    UNION ALL

    SELECT 'WORKFLOW', x.EntityID, x.WorkflowID, x.DocumentID,
           x.HistoryID, x.ValidFrom, x.ChangeType,
           x.ChangedByUserID, x.ChangedByDbLogin,
           a.AttributeName, a.PrevValue, a.CurValue
    FROM wf x
    JOIN LATERAL (
        SELECT 'DocumentVersionID' AS AttributeName,
               CAST(x.PrevDocumentVersionID AS CHAR) AS PrevValue,
               CAST(x.DocumentVersionID AS CHAR) AS CurValue
        UNION ALL
        SELECT 'WorkflowStatus', x.PrevWorkflowStatus, x.WorkflowStatus
        UNION ALL
        SELECT 'StartDateTime',
               CAST(x.PrevStartDateTime AS CHAR),
               CAST(x.StartDateTime AS CHAR)
        UNION ALL
        SELECT 'CompletionDateTime',
               CAST(x.PrevCompletionDateTime AS CHAR),
               CAST(x.CompletionDateTime AS CHAR)
        UNION ALL
        SELECT 'CancellationDateTime',
               CAST(x.PrevCancellationDateTime AS CHAR),
               CAST(x.CancellationDateTime AS CHAR)
        UNION ALL
        SELECT 'CancellationReason',
               CAST(x.PrevCancellationReason AS CHAR),
               CAST(x.CancellationReason AS CHAR)
        UNION ALL
        SELECT 'ExpirationDateTime',
               CAST(x.PrevExpirationDateTime AS CHAR),
               CAST(x.ExpirationDateTime AS CHAR)
    ) a ON TRUE

    UNION ALL

    SELECT 'WORKFLOW_STEP', x.EntityID, x.WorkflowID, x.DocumentID,
           x.HistoryID, x.ValidFrom, x.ChangeType,
           x.ChangedByUserID, x.ChangedByDbLogin,
           a.AttributeName, a.PrevValue, a.CurValue
    FROM st x
    JOIN LATERAL (
        SELECT 'StepStatus' AS AttributeName,
               CAST(x.PrevStepStatus AS CHAR) AS PrevValue,
               CAST(x.StepStatus AS CHAR) AS CurValue
        UNION ALL
        SELECT 'ActivationDateTime',
               CAST(x.PrevActivationDateTime AS CHAR),
               CAST(x.ActivationDateTime AS CHAR)
        UNION ALL
        SELECT 'CompletionDateTime',
               CAST(x.PrevCompletionDateTime AS CHAR),
               CAST(x.CompletionDateTime AS CHAR)
        UNION ALL
        SELECT 'DueDateTime',
               CAST(x.PrevDueDateTime AS CHAR),
               CAST(x.DueDateTime AS CHAR)
    ) a ON TRUE

    UNION ALL

    SELECT 'WORKFLOW_PARTICIPANT', x.EntityID, x.WorkflowID, x.DocumentID,
           x.HistoryID, x.ValidFrom, x.ChangeType,
           x.ChangedByUserID, x.ChangedByDbLogin,
           a.AttributeName, a.PrevValue, a.CurValue
    FROM pt x
    JOIN LATERAL (
        SELECT 'AssignmentStatus' AS AttributeName,
               CAST(x.PrevAssignmentStatus AS CHAR) AS PrevValue,
               CAST(x.AssignmentStatus AS CHAR) AS CurValue
        UNION ALL
        SELECT 'ActivationDateTime',
               CAST(x.PrevActivationDateTime AS CHAR),
               CAST(x.ActivationDateTime AS CHAR)
        UNION ALL
        SELECT 'CompletionDateTime',
               CAST(x.PrevCompletionDateTime AS CHAR),
               CAST(x.CompletionDateTime AS CHAR)
        UNION ALL
        SELECT 'DueDateTime',
               CAST(x.PrevDueDateTime AS CHAR),
               CAST(x.DueDateTime AS CHAR)
    ) a ON TRUE
)

-- ------------------------------------------------------------
-- Keep only real changes; add the user's name
-- ------------------------------------------------------------
SELECT
    c.ValidFrom AS EventDateTime,
    c.EntityName,
    c.EntityID,
    c.WorkflowID,
    c.DocumentID,
    c.HistoryID,
    c.AttributeName,

    CASE WHEN c.ChangeType = 'DELETE'
         THEN c.CurValue ELSE c.PrevValue END AS OldValue,

    CASE WHEN c.ChangeType = 'DELETE'
         THEN NULL ELSE c.CurValue END AS NewValue,

    c.ChangeType,
    c.ChangedByUserID,
    CASE WHEN u.UserID IS NULL THEN NULL
         ELSE CONCAT(u.FirstName, ' ', u.LastName) END AS ChangedByName,
    c.ChangedByDbLogin

FROM attr c
LEFT JOIN `User` u ON u.UserID = c.ChangedByUserID

WHERE (c.ChangeType = 'DELETE' AND c.CurValue IS NOT NULL)
   OR (c.ChangeType <> 'DELETE' AND NOT (c.PrevValue <=> c.CurValue));

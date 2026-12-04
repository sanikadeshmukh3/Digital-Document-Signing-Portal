-- ============================================================
-- File:
-- database/02_programability/160_allowed_transitions_ui_metadata.sql
--
-- Project: Document Workflow and E-signing Portal
--
-- Schema Version: 1.5.0 - Metadata-driven GUI actions
--
-- Purpose:
--   Replace sp_get_allowed_workflow_transitions so it returns the
--   UI metadata columns added by 01_schema/070_workflow_ui_metadata.sql:
--
--     ActionDisplayName         button text
--     RequiresReasonFlag        GUI must collect a reason
--     ReasonLabel               label for that reason input
--     ConfirmationRequiredFlag  GUI must confirm before submitting
--     DisplayOrder              button order
--
--   The previous version (100_get_allowed_workflow_transitions.sql)
--   derived RequiresReasonFlag from a CASE on TransitionCode and did
--   not return the other columns, so the GUI could not render actions
--   purely from metadata. These values now come straight from
--   WorkflowStatusTransition: changing a label, a reason requirement
--   or the button order is an UPDATE, with no GUI or service change.
--
--   The authorization logic (who may take which action) is unchanged.
--
-- Note:
--   DROP PROCEDURE removes routine-level privileges, so
--   03_security/080_allowed_transitions_ui_metadata_grants.sql
--   re-grants EXECUTE.
-- ============================================================

DELIMITER //

DROP PROCEDURE IF EXISTS sp_get_allowed_workflow_transitions//

CREATE PROCEDURE sp_get_allowed_workflow_transitions (
    IN p_workflow_id BIGINT UNSIGNED,
    IN p_user_id BIGINT UNSIGNED
)
READS SQL DATA
BEGIN
    DECLARE v_workflow_status_id BIGINT UNSIGNED;
    DECLARE v_owner_user_id BIGINT UNSIGNED;
    DECLARE v_expiration_datetime DATETIME;

    -- --------------------------------------------------------
    -- Validate Workflow and retrieve current context.
    -- --------------------------------------------------------
    SELECT
        w.WorkflowStatusID,
        d.OwnerUserID,
        w.ExpirationDateTime
    INTO
        v_workflow_status_id,
        v_owner_user_id,
        v_expiration_datetime
    FROM Workflow w
    JOIN Document d
        ON d.DocumentID = w.DocumentID
    WHERE w.WorkflowID = p_workflow_id;

    IF v_workflow_status_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Workflow does not exist.';
    END IF;

    -- --------------------------------------------------------
    -- Currently available HUMAN actions, with their UI metadata.
    -- System-only transitions with no matching human role are not
    -- returned.
    -- --------------------------------------------------------
    SELECT DISTINCT
        wt.WorkflowStatusTransitionID,
        wt.TransitionCode,
        wt.ActionDisplayName,
        from_status.Code            AS CurrentStatusCode,
        from_status.DisplayName     AS CurrentStatusDisplayName,
        to_status.Code              AS TargetStatusCode,
        to_status.DisplayName       AS TargetStatusDisplayName,
        wt.Description,
        r.RoleName                  AS AuthorizedRole,
        wt.RequiresReasonFlag,
        wt.ReasonLabel,
        wt.ConfirmationRequiredFlag,
        wt.DisplayOrder
    FROM WorkflowStatusTransition wt
    JOIN ReferenceData from_status
        ON from_status.ReferenceDataID = wt.FromStatusID
       AND from_status.DomainName = 'WORKFLOW_STATUS'
    JOIN ReferenceData to_status
        ON to_status.ReferenceDataID = wt.ToStatusID
       AND to_status.DomainName = 'WORKFLOW_STATUS'
    JOIN WorkflowTransitionRole wtr
        ON wtr.WorkflowStatusTransitionID = wt.WorkflowStatusTransitionID
       AND wtr.AllowedFlag = TRUE
    JOIN Role r
        ON r.RoleID = wtr.RoleID
       AND r.ActiveStatus = TRUE
    JOIN UserRole ur
        ON ur.RoleID = r.RoleID
       AND ur.UserID = p_user_id
    WHERE wt.FromStatusID = v_workflow_status_id
      AND wt.IsActive = TRUE
      AND (
          -- Activation: Document Owner of THIS document.
          (
              wt.TransitionCode = 'ACTIVATE_WORKFLOW'
              AND r.RoleName = 'Document Owner'
              AND p_user_id = v_owner_user_id
          )

          OR

          -- Cancellation: owner of THIS document, or any
          -- System Administrator.
          (
              wt.TransitionCode = 'CANCEL_WORKFLOW'
              AND (
                  (r.RoleName = 'Document Owner'
                   AND p_user_id = v_owner_user_id)
                  OR r.RoleName = 'System Administrator'
              )
          )

          OR

          -- Rejection: an ACTIVE approval assignment for this user
          -- in an ACTIVE step of this workflow.
          (
              wt.TransitionCode = 'REJECT_WORKFLOW'
              AND r.RoleName = 'Approver'
              AND EXISTS (
                  SELECT 1
                  FROM WorkflowParticipant wp
                  JOIN WorkflowStep ws
                      ON ws.WorkflowStepID = wp.WorkflowStepID
                  JOIN ReferenceData action_ref
                      ON action_ref.ReferenceDataID = wp.AssignedActionID
                     AND action_ref.DomainName = 'ASSIGNED_ACTION'
                     AND action_ref.Code = 'APPROVAL'
                  JOIN ReferenceData participant_status
                      ON participant_status.ReferenceDataID = wp.AssignmentStatusID
                     AND participant_status.DomainName = 'PARTICIPANT_STATUS'
                     AND participant_status.Code = 'ACTIVE'
                  JOIN ReferenceData step_status
                      ON step_status.ReferenceDataID = ws.StepStatusID
                     AND step_status.DomainName = 'STEP_STATUS'
                     AND step_status.Code = 'ACTIVE'
                  WHERE ws.WorkflowID = p_workflow_id
                    AND wp.UserID = p_user_id
                    AND wp.RoleID = r.RoleID
              )
          )

          OR

          -- Administrative expiration, once expiration time is reached.
          (
              wt.TransitionCode = 'EXPIRE_WORKFLOW'
              AND r.RoleName = 'System Administrator'
              AND v_expiration_datetime IS NOT NULL
              AND v_expiration_datetime <= CURRENT_TIMESTAMP
          )
      )
    ORDER BY
        wt.DisplayOrder,
        wt.TransitionCode;
END//

DELIMITER ;

-- ============================================================
-- File: database/02_programability/230_expire_workflows_single_audit.sql
-- Project: Document Workflow and E-signing Portal
--
-- Migration: 054
-- Schema Version: 1.7.0
--
-- Purpose:
--   Write exactly one WORKFLOW_EXPIRED audit event per expired
--   workflow.
--
--   sp_expire_workflows (070_refactor_workflow_procedures.sql)
--   calls sp_transition_workflow, which already inserts the
--   WORKFLOW_EXPIRED AuditLog row. The procedure then inserted a
--   second, identical row, so every expiration was audited twice
--   (020_positive_lifecycle_tests.sql Test 9 expects one).
--
--   070 is an applied migration and is not edited (its checksum
--   is recorded in SchemaMigration). This migration recreates the
--   procedure without the duplicate INSERT and updates its
--   object version stamp. Nothing else in the procedure changes.
-- ============================================================

DELIMITER $$

DROP PROCEDURE IF EXISTS sp_expire_workflows $$

CREATE PROCEDURE sp_expire_workflows (IN p_actor_user_id BIGINT UNSIGNED)
BEGIN
    -- Same as 070, minus the second WORKFLOW_EXPIRED audit insert.
    -- sp_transition_workflow records the transition audit event.

    DECLARE v_done INT DEFAULT FALSE;

    DECLARE v_workflow_id BIGINT UNSIGNED;

    DECLARE v_active_workflow_status_id BIGINT UNSIGNED;

    DECLARE v_pending_step_status_id BIGINT UNSIGNED;
    DECLARE v_active_step_status_id BIGINT UNSIGNED;
    DECLARE v_cancelled_step_status_id BIGINT UNSIGNED;

    DECLARE v_pending_participant_status_id BIGINT UNSIGNED;
    DECLARE v_active_participant_status_id BIGINT UNSIGNED;
    DECLARE v_cancelled_participant_status_id BIGINT UNSIGNED;


    DECLARE cur_expired_workflows CURSOR FOR
        SELECT WorkflowID
        FROM Workflow
        WHERE WorkflowStatusID = v_active_workflow_status_id
          AND ExpirationDateTime IS NOT NULL
          AND ExpirationDateTime <= CURRENT_TIMESTAMP
        FOR UPDATE;


    DECLARE CONTINUE HANDLER FOR NOT FOUND
        SET v_done = TRUE;


    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;


    START TRANSACTION;


    -- --------------------------------------------------------
    -- Resolve workflow statuses.
    -- --------------------------------------------------------

    SELECT ReferenceDataID
    INTO v_active_workflow_status_id
    FROM ReferenceData
    WHERE DomainName = 'WORKFLOW_STATUS'
      AND Code = 'ACTIVE'
      AND IsActive = TRUE
    LIMIT 1;


    -- --------------------------------------------------------
    -- Resolve step statuses.
    -- --------------------------------------------------------

    SELECT ReferenceDataID
    INTO v_pending_step_status_id
    FROM ReferenceData
    WHERE DomainName = 'STEP_STATUS'
      AND Code = 'PENDING'
      AND IsActive = TRUE
    LIMIT 1;


    SELECT ReferenceDataID
    INTO v_active_step_status_id
    FROM ReferenceData
    WHERE DomainName = 'STEP_STATUS'
      AND Code = 'ACTIVE'
      AND IsActive = TRUE
    LIMIT 1;


    SELECT ReferenceDataID
    INTO v_cancelled_step_status_id
    FROM ReferenceData
    WHERE DomainName = 'STEP_STATUS'
      AND Code = 'CANCELLED'
      AND IsActive = TRUE
    LIMIT 1;


    -- --------------------------------------------------------
    -- Resolve participant statuses.
    -- --------------------------------------------------------

    SELECT ReferenceDataID
    INTO v_pending_participant_status_id
    FROM ReferenceData
    WHERE DomainName = 'PARTICIPANT_STATUS'
      AND Code = 'PENDING'
      AND IsActive = TRUE
    LIMIT 1;


    SELECT ReferenceDataID
    INTO v_active_participant_status_id
    FROM ReferenceData
    WHERE DomainName = 'PARTICIPANT_STATUS'
      AND Code = 'ACTIVE'
      AND IsActive = TRUE
    LIMIT 1;


    SELECT ReferenceDataID
    INTO v_cancelled_participant_status_id
    FROM ReferenceData
    WHERE DomainName = 'PARTICIPANT_STATUS'
      AND Code = 'CANCELLED'
      AND IsActive = TRUE
    LIMIT 1;


    -- --------------------------------------------------------
    -- Validate required status configuration.
    -- --------------------------------------------------------

    IF v_active_workflow_status_id IS NULL
       OR v_pending_step_status_id IS NULL
       OR v_active_step_status_id IS NULL
       OR v_cancelled_step_status_id IS NULL
       OR v_pending_participant_status_id IS NULL
       OR v_active_participant_status_id IS NULL
       OR v_cancelled_participant_status_id IS NULL THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Required expiration status reference data is missing.';
    END IF;


    -- --------------------------------------------------------
    -- Process expired ACTIVE workflows.
    -- --------------------------------------------------------

    OPEN cur_expired_workflows;


    expire_loop: LOOP

        FETCH cur_expired_workflows
        INTO v_workflow_id;


        IF v_done THEN
            LEAVE expire_loop;
        END IF;


        -- Expire workflow. sp_transition_workflow writes the
        -- WORKFLOW_EXPIRED audit event in this same transaction.
        CALL sp_transition_workflow(
            v_workflow_id,
            p_actor_user_id,
            'EXPIRED',
            'Workflow expiration date/time reached.',
            CONCAT(
                'WF-EXP-',
                v_workflow_id
            )
        );

    END LOOP;


    CLOSE cur_expired_workflows;


    COMMIT;


    SELECT
        'Workflow expiration scan completed.' AS Result;

END $$


DELIMITER ;


-- ------------------------------------------------------------
-- Object version stamp for the replaced procedure
-- ------------------------------------------------------------

UPDATE DatabaseObjectVersion
SET
    ObjectVersion = '1.1.0',
    StampedSchemaVersion = '1.7.0',
    StampMigrationVersion = '054',
    LastStampedDateTime = CURRENT_TIMESTAMP
WHERE ObjectType = 'PROCEDURE'
  AND ObjectName = 'sp_expire_workflows';

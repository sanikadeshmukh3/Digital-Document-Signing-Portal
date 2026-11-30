-- ============================================================
-- File:
-- database/05_validation/100_workflow_dashboard_validation.sql
--
-- Project:
-- Document Workflow and E-signing Portal
--
-- Purpose:
--   Validate operational dashboard metrics against the
--   underlying ODS Workflow records.
--
-- Tests:
--   1. Dashboard view exists.
--   2. Expected dashboard metrics exist exactly once.
--   3. Metric values are never negative.
--   4. ACTIVE count reconciles with Workflow.
--   5. COMPLETED count reconciles with Workflow.
--   6. REJECTED count reconciles with Workflow.
--   7. STARTED_TODAY reconciles.
--   8. COMPLETED_TODAY reconciles.
--   9. OVERDUE_ACTIVE reconciles.
-- ============================================================


SELECT
    '=== Workflow Dashboard Validation ==='
    AS ValidationTest;


DELIMITER //

DROP PROCEDURE IF EXISTS sp__validate_workflow_dashboard//

CREATE PROCEDURE sp__validate_workflow_dashboard()
BEGIN

    DECLARE v_count INT;
    DECLARE v_expected BIGINT;
    DECLARE v_actual BIGINT;


    -- ========================================================
    -- TEST 1
    -- Dashboard view must exist.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_count

    FROM information_schema.VIEWS

    WHERE TABLE_SCHEMA = DATABASE()

      AND LOWER(TABLE_NAME) =
          LOWER('vw_WorkflowDashboardMetrics');


    IF v_count <> 1 THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: vw_WorkflowDashboardMetrics is missing.';

    END IF;


    -- ========================================================
    -- TEST 2
    -- Exactly six expected metrics must exist.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_count

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode IN (
        'ACTIVE_WORKFLOWS',
        'STARTED_TODAY',
        'COMPLETED_TODAY',
        'OVERDUE_ACTIVE',
        'COMPLETED_WORKFLOWS',
        'REJECTED_WORKFLOWS'
    );


    IF v_count <> 6 THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: expected dashboard metrics are missing.';

    END IF;


    -- ========================================================
    -- TEST 3
    -- Metric codes must be unique.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_count

    FROM (
        SELECT MetricCode
        FROM vw_WorkflowDashboardMetrics
        GROUP BY MetricCode
        HAVING COUNT(*) > 1
    ) duplicate_metrics;


    IF v_count <> 0 THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: duplicate MetricCode found.';

    END IF;


    -- ========================================================
    -- TEST 4
    -- Metrics may never be negative.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_count

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricValue < 0;


    IF v_count <> 0 THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: negative metric value found.';

    END IF;


    -- ========================================================
    -- TEST 5
    -- ACTIVE workflows reconcile to Workflow.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow w

    JOIN ReferenceData rd
      ON rd.ReferenceDataID = w.WorkflowStatusID
     AND rd.DomainName = 'WORKFLOW_STATUS'

    WHERE rd.Code = 'ACTIVE';


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'ACTIVE_WORKFLOWS';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: ACTIVE_WORKFLOWS does not reconcile.';

    END IF;


    -- ========================================================
    -- TEST 6
    -- COMPLETED workflows reconcile.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow w

    JOIN ReferenceData rd
      ON rd.ReferenceDataID = w.WorkflowStatusID
     AND rd.DomainName = 'WORKFLOW_STATUS'

    WHERE rd.Code = 'COMPLETED';


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'COMPLETED_WORKFLOWS';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: COMPLETED_WORKFLOWS does not reconcile.';

    END IF;


    -- ========================================================
    -- TEST 7
    -- REJECTED workflows reconcile.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow w

    JOIN ReferenceData rd
      ON rd.ReferenceDataID = w.WorkflowStatusID
     AND rd.DomainName = 'WORKFLOW_STATUS'

    WHERE rd.Code = 'REJECTED';


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'REJECTED_WORKFLOWS';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: REJECTED_WORKFLOWS does not reconcile.';

    END IF;


    -- ========================================================
    -- TEST 8
    -- STARTED_TODAY reconciles.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow

    WHERE StartDateTime >= CURRENT_DATE

      AND StartDateTime <
          CURRENT_DATE + INTERVAL 1 DAY;


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'STARTED_TODAY';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: STARTED_TODAY does not reconcile.';

    END IF;


    -- ========================================================
    -- TEST 9
    -- COMPLETED_TODAY reconciles.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow w

    JOIN ReferenceData rd
      ON rd.ReferenceDataID = w.WorkflowStatusID
     AND rd.DomainName = 'WORKFLOW_STATUS'

    WHERE rd.Code = 'COMPLETED'

      AND w.CompletionDateTime >= CURRENT_DATE

      AND w.CompletionDateTime <
          CURRENT_DATE + INTERVAL 1 DAY;


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'COMPLETED_TODAY';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: COMPLETED_TODAY does not reconcile.';

    END IF;


    -- ========================================================
    -- TEST 10
    -- OVERDUE_ACTIVE reconciles.
    -- ========================================================

    SELECT COUNT(*)
    INTO v_expected

    FROM Workflow w

    JOIN ReferenceData rd
      ON rd.ReferenceDataID = w.WorkflowStatusID
     AND rd.DomainName = 'WORKFLOW_STATUS'

    WHERE rd.Code = 'ACTIVE'

      AND w.ExpirationDateTime IS NOT NULL

      AND w.ExpirationDateTime <
          CURRENT_TIMESTAMP;


    SELECT MetricValue
    INTO v_actual

    FROM vw_WorkflowDashboardMetrics

    WHERE MetricCode = 'OVERDUE_ACTIVE';


    IF v_actual <> v_expected THEN

        SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT =
                'Dashboard validation failed: OVERDUE_ACTIVE does not reconcile.';

    END IF;


    SELECT
        'WORKFLOW DASHBOARD VALIDATION PASSED.'
        AS Result;

END//

DELIMITER ;


CALL sp__validate_workflow_dashboard();

DROP PROCEDURE sp__validate_workflow_dashboard;


-- ============================================================
-- Display final dashboard output for build/demo evidence.
-- ============================================================

SELECT
    MetricCode,
    MetricLabel,
    MetricValue,
    DrilldownStatusCode,
    DrilldownDateField,
    DrilldownDateMode

FROM vw_WorkflowDashboardMetrics

ORDER BY MetricCode;
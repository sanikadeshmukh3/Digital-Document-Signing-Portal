-- ============================================================================
-- File: database/06_demo_tests/180_open_test_cases.sql
--
-- Purpose:
--   Execute the test cases that were marked * in the Testing Plan
--   (implementation present, scenario not yet demonstrated):
--
--     TC-FR04-P01 / N01   User records
--     TC-FR05-P01 / N01   User roles
--     TC-PAR-P01 / P02    Parallel steps sharing a SequenceNumber
--     TC-SEQ-BOUND-01     SequenceNumber must be positive
--     TC-DATE-BOUND-01    Due date equal to activation date is allowed
--     TC-DATE-N01         Due / expiration dates earlier than start rejected
--     TC-FR02-N02         At most one CURRENT DocumentVersion
--     TC-FR16-N02         Completion rejected once ExpirationDateTime passed
--
--   TC-CONC-01 needs two real sessions, so it is run by
--   180_concurrency_test.sh. This script only prepares its workflow.
--
-- Each check prints PASS or FAIL and a scoreboard at the end.
-- Rejection tests run inside a transaction that is rolled back.
-- Demo rows are tagged GAP-DEMO.
-- ============================================================================

DROP TEMPORARY TABLE IF EXISTS gap_results;
CREATE TEMPORARY TABLE gap_results (
    id        INT AUTO_INCREMENT PRIMARY KEY,
    test_id   VARCHAR(20),
    test_name VARCHAR(200),
    result    VARCHAR(4),
    detail    TEXT
);

DELIMITER $$

-- ----------------------------------------------------------------------------
-- Helpers (dropped at the end)
-- ----------------------------------------------------------------------------
DROP PROCEDURE IF EXISTS sp__gap_check $$
CREATE PROCEDURE sp__gap_check(IN p_test VARCHAR(20), IN p_name VARCHAR(200),
                               IN p_pass BOOLEAN, IN p_detail TEXT)
BEGIN
    INSERT INTO gap_results(test_id, test_name, result, detail)
    VALUES (p_test, p_name, IF(COALESCE(p_pass, 0), 'PASS', 'FAIL'), p_detail);
END $$

-- Run a statement that must be rejected. The transaction is rolled back.
DROP PROCEDURE IF EXISTS sp__gap_expect_reject $$
CREATE PROCEDURE sp__gap_expect_reject(IN p_test VARCHAR(20), IN p_name VARCHAR(200),
                                       IN p_stmt TEXT)
BEGIN
    DECLARE v_rejected BOOLEAN DEFAULT FALSE;
    DECLARE v_msg TEXT DEFAULT NULL;
    START TRANSACTION;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
            SET v_rejected = TRUE;
        END;
        SET @gap_stmt = p_stmt;
        PREPARE gap_s FROM @gap_stmt;
        EXECUTE gap_s;
        DEALLOCATE PREPARE gap_s;
    END;
    ROLLBACK;
    CALL sp__gap_check(p_test, p_name, v_rejected,
        IF(v_rejected, CONCAT('Rejected: ', v_msg), 'NOT rejected (rolled back).'));
END $$

-- Run a statement that must succeed. The change is kept.
DROP PROCEDURE IF EXISTS sp__gap_expect_ok $$
CREATE PROCEDURE sp__gap_expect_ok(IN p_test VARCHAR(20), IN p_name VARCHAR(200),
                                   IN p_stmt TEXT)
BEGIN
    DECLARE v_failed BOOLEAN DEFAULT FALSE;
    DECLARE v_msg TEXT DEFAULT NULL;
    BEGIN
        DECLARE CONTINUE HANDLER FOR SQLEXCEPTION
        BEGIN
            GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
            SET v_failed = TRUE;
        END;
        SET @gap_stmt = p_stmt;
        PREPARE gap_s FROM @gap_stmt;
        EXECUTE gap_s;
        DEALLOCATE PREPARE gap_s;
    END;
    CALL sp__gap_check(p_test, p_name, NOT v_failed,
        IF(v_failed, CONCAT('Unexpected error: ', v_msg), 'Accepted.'));
END $$

-- Create a document and its version 1 through the real procedure.
DROP PROCEDURE IF EXISTS sp__gap_new_doc $$
CREATE PROCEDURE sp__gap_new_doc(IN p_title VARCHAR(200),
                                 OUT o_doc BIGINT UNSIGNED, OUT o_ver BIGINT UNSIGNED)
BEGIN
    INSERT INTO Document (Title, BusinessDescription, OwnerUserID, ClassificationID, LifecycleStatusID)
    VALUES (p_title, 'GAP-DEMO', @olivia,
            (SELECT ReferenceDataID FROM ReferenceData
              WHERE DomainName = 'DOCUMENT_CLASSIFICATION' AND Code = 'INTERNAL'),
            (SELECT ReferenceDataID FROM ReferenceData
              WHERE DomainName = 'DOCUMENT_STATUS' AND Code = 'DRAFT'));
    SET o_doc = LAST_INSERT_ID();
    CALL sp_create_document_version(@olivia, o_doc, 1, 'GAP-DEMO version 1');
    SELECT DocumentVersionID INTO o_ver FROM DocumentVersion
     WHERE DocumentID = o_doc AND VersionNumber = 1;
END $$

DELIMITER ;

-- Status code of a step / participant, for readable checks.
DROP FUNCTION IF EXISTS fn__gap_code;
CREATE FUNCTION fn__gap_code(p_id BIGINT UNSIGNED) RETURNS VARCHAR(50)
    READS SQL DATA
    RETURN (SELECT Code FROM ReferenceData WHERE ReferenceDataID = p_id);

-- ----------------------------------------------------------------------------
-- Setup: seeded people, roles and reference values
-- ----------------------------------------------------------------------------
SET @olivia = (SELECT UserID FROM `User` WHERE Email = 'olivia.brooks@initech.example');
SET @marcus = (SELECT UserID FROM `User` WHERE Email = 'marcus.reed@initech.example');
SET @daniel = (SELECT UserID FROM `User` WHERE Email = 'daniel.cho@initech.example');
SET @sofia  = (SELECT UserID FROM `User` WHERE Email = 'sofia.alvarez@initech.example');
SET @rev_role = (SELECT RoleID FROM Role WHERE RoleName = 'Reviewer');
SET @app_role = (SELECT RoleID FROM Role WHERE RoleName = 'Approver');
SET @sig_role = (SELECT RoleID FROM Role WHERE RoleName = 'Signer');
SET @acct_active = (SELECT ReferenceDataID FROM ReferenceData
                     WHERE DomainName = 'ACCOUNT_STATUS' AND Code = 'ACTIVE');
SET @doc_status_active = (SELECT ReferenceDataID FROM ReferenceData
                           WHERE DomainName = 'DOCUMENT_STATUS' AND Code = 'ACTIVE');
SET @ver_current = (SELECT ReferenceDataID FROM ReferenceData
                     WHERE DomainName = 'DOCUMENT_VERSION_STATUS' AND Code = 'CURRENT');
SET @ver_draft = (SELECT ReferenceDataID FROM ReferenceData
                   WHERE DomainName = 'DOCUMENT_VERSION_STATUS' AND Code = 'DRAFT');
SET @due7  = DATE_FORMAT(NOW() + INTERVAL 7 DAY,  '%Y-%m-%d %H:%i:%s');
SET @due14 = DATE_FORMAT(NOW() + INTERVAL 14 DAY, '%Y-%m-%d %H:%i:%s');

-- Standard three-step chain: review -> approval -> signature.
SET @steps_standard = JSON_ARRAY(
    JSON_OBJECT('sequence_number', 1, 'step_type', 'REVIEW', 'due_date', @due7,
        'participants', JSON_ARRAY(JSON_OBJECT('user_id', @marcus, 'role_id', @rev_role, 'action', 'REVIEW', 'required', 1))),
    JSON_OBJECT('sequence_number', 2, 'step_type', 'APPROVAL', 'due_date', @due14,
        'participants', JSON_ARRAY(JSON_OBJECT('user_id', @daniel, 'role_id', @app_role, 'action', 'APPROVAL', 'required', 1))),
    JSON_OBJECT('sequence_number', 3, 'step_type', 'SIGNATURE', 'due_date', @due14,
        'participants', JSON_ARRAY(JSON_OBJECT('user_id', @sofia, 'role_id', @sig_role, 'action', 'SIGNATURE', 'required', 1))));


-- ============================================================================
-- TC-FR04-P01 / TC-FR04-N01  User records
-- ============================================================================
CALL sp__gap_expect_ok('TC-FR04-P01', 'Insert a valid user (names, email, affiliation, ACTIVE status)',
    'INSERT INTO `User` (FirstName, LastName, Email, OrganizationalAffiliation, AccountStatusID)
     VALUES (''Gap'', ''Tester'', ''gap.tester@initech.example'', ''QA'', @acct_active)');
SET @gap_user = (SELECT UserID FROM `User` WHERE Email = 'gap.tester@initech.example');
CALL sp__gap_check('TC-FR04-P01', 'Verification: user row stored with ACTIVE status',
    (SELECT COUNT(*) = 1 AND MAX(fn__gap_code(AccountStatusID)) = 'ACTIVE'
       FROM `User` WHERE Email = 'gap.tester@initech.example'),
    CONCAT('UserID ', @gap_user, ' found, AccountStatus ACTIVE'));

SET @user_count_before = (SELECT COUNT(*) FROM `User`);
CALL sp__gap_expect_reject('TC-FR04-N01', 'Blank first name',
    'INSERT INTO `User` (FirstName, LastName, Email, AccountStatusID)
     VALUES (''   '', ''Blank'', ''blank.first@initech.example'', @acct_active)');
CALL sp__gap_expect_reject('TC-FR04-N01', 'NULL last name',
    'INSERT INTO `User` (FirstName, LastName, Email, AccountStatusID)
     VALUES (''No'', NULL, ''null.last@initech.example'', @acct_active)');
CALL sp__gap_expect_reject('TC-FR04-N01', 'Duplicate email (already used by Olivia)',
    'INSERT INTO `User` (FirstName, LastName, Email, AccountStatusID)
     VALUES (''Dup'', ''Email'', ''olivia.brooks@initech.example'', @acct_active)');
CALL sp__gap_expect_reject('TC-FR04-N01', 'Account status from the wrong domain (DOCUMENT_STATUS.ACTIVE)',
    'INSERT INTO `User` (FirstName, LastName, Email, AccountStatusID)
     VALUES (''Bad'', ''Status'', ''bad.status@initech.example'', @doc_status_active)');
CALL sp__gap_expect_reject('TC-FR04-N01', 'Account status that does not exist',
    'INSERT INTO `User` (FirstName, LastName, Email, AccountStatusID)
     VALUES (''No'', ''Status'', ''no.status@initech.example'', 999999999)');
CALL sp__gap_check('TC-FR04-N01', 'Verification: no invalid user was stored',
    (SELECT COUNT(*) FROM `User`) = @user_count_before,
    CONCAT('User rows before=', @user_count_before, ' after=', (SELECT COUNT(*) FROM `User`)));


-- ============================================================================
-- TC-FR05-P01 / TC-FR05-N01  User roles
-- ============================================================================
CALL sp__gap_expect_ok('TC-FR05-P01', 'Assign the Reviewer role to the new user',
    'INSERT INTO UserRole (UserID, RoleID) VALUES (@gap_user, @rev_role)');
CALL sp__gap_expect_ok('TC-FR05-P01', 'Assign a second role (Signer) to the same user',
    'INSERT INTO UserRole (UserID, RoleID) VALUES (@gap_user, @sig_role)');
CALL sp__gap_check('TC-FR05-P01', 'Verification: user holds exactly 2 roles',
    (SELECT COUNT(*) FROM UserRole WHERE UserID = @gap_user) = 2,
    (SELECT GROUP_CONCAT(r.RoleName ORDER BY r.RoleName) FROM UserRole ur
       JOIN Role r ON r.RoleID = ur.RoleID WHERE ur.UserID = @gap_user));
CALL sp__gap_expect_reject('TC-FR05-N01', 'Assign the same role twice',
    'INSERT INTO UserRole (UserID, RoleID) VALUES (@gap_user, @rev_role)');
CALL sp__gap_expect_reject('TC-FR05-N01', 'Assign a role that does not exist',
    'INSERT INTO UserRole (UserID, RoleID) VALUES (@gap_user, 999999999)');
CALL sp__gap_check('TC-FR05-N01', 'Verification: still exactly one Reviewer association',
    (SELECT COUNT(*) FROM UserRole WHERE UserID = @gap_user AND RoleID = @rev_role) = 1,
    'UserRole count for (user, Reviewer) = 1');


-- ============================================================================
-- TC-PAR-P01 / TC-PAR-P02  Parallel steps
--   Sequence 1: REVIEW (Marcus) and APPROVAL (Daniel) run in parallel.
--   Sequence 2: SIGNATURE (Sofia).
-- ============================================================================
CALL sp__gap_new_doc('GAP-DEMO Parallel Steps', @par_doc, @par_ver);
CALL sp_initiate_workflow(@olivia, @par_doc, @par_ver, 'FULL_REVIEW_APPROVAL_SIGNATURE',
    NOW() + INTERVAL 30 DAY,
    JSON_ARRAY(
        JSON_OBJECT('sequence_number', 1, 'step_type', 'REVIEW', 'due_date', @due7,
            'participants', JSON_ARRAY(JSON_OBJECT('user_id', @marcus, 'role_id', @rev_role, 'action', 'REVIEW', 'required', 1))),
        JSON_OBJECT('sequence_number', 1, 'step_type', 'APPROVAL', 'due_date', @due7,
            'participants', JSON_ARRAY(JSON_OBJECT('user_id', @daniel, 'role_id', @app_role, 'action', 'APPROVAL', 'required', 1))),
        JSON_OBJECT('sequence_number', 2, 'step_type', 'SIGNATURE', 'due_date', @due14,
            'participants', JSON_ARRAY(JSON_OBJECT('user_id', @sofia, 'role_id', @sig_role, 'action', 'SIGNATURE', 'required', 1)))));
SET @par_wf = (SELECT MAX(WorkflowID) FROM Workflow WHERE DocumentVersionID = @par_ver);
SET @par_rev_step = (SELECT ws.WorkflowStepID FROM WorkflowStep ws WHERE ws.WorkflowID = @par_wf AND fn__gap_code(ws.StepTypeID) = 'REVIEW');
SET @par_app_step = (SELECT ws.WorkflowStepID FROM WorkflowStep ws WHERE ws.WorkflowID = @par_wf AND fn__gap_code(ws.StepTypeID) = 'APPROVAL');
SET @par_sig_step = (SELECT ws.WorkflowStepID FROM WorkflowStep ws WHERE ws.WorkflowID = @par_wf AND fn__gap_code(ws.StepTypeID) = 'SIGNATURE');
SET @par_rev_wp = (SELECT WorkflowParticipantID FROM WorkflowParticipant WHERE WorkflowStepID = @par_rev_step);
SET @par_app_wp = (SELECT WorkflowParticipantID FROM WorkflowParticipant WHERE WorkflowStepID = @par_app_step);
SET @par_sig_wp = (SELECT WorkflowParticipantID FROM WorkflowParticipant WHERE WorkflowStepID = @par_sig_step);

CALL sp__gap_check('TC-PAR-P01', 'Setup: both sequence-1 steps start ACTIVE, sequence 2 PENDING',
    fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_rev_step)) = 'ACTIVE'
    AND fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_app_step)) = 'ACTIVE'
    AND fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_sig_step)) = 'PENDING',
    CONCAT('WorkflowID ', @par_wf, ': REVIEW and APPROVAL share SequenceNumber 1'));

-- Complete step A (the review) only.
CALL sp_complete_review_acknowledgement(@par_rev_wp, @marcus);
SET @par_p01 = CONCAT_WS(', ',
    CONCAT('REVIEW=',    fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_rev_step))),
    CONCAT('APPROVAL=',  fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_app_step))),
    CONCAT('SIGNATURE=', fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_sig_step))),
    CONCAT('signer assignment=', fn__gap_code((SELECT AssignmentStatusID FROM WorkflowParticipant WHERE WorkflowParticipantID = @par_sig_wp))),
    CONCAT('workflow=',  fn__gap_code((SELECT WorkflowStatusID FROM Workflow WHERE WorkflowID = @par_wf))));
CALL sp__gap_check('TC-PAR-P01', 'After step A only: B still ACTIVE, sequence 2 not activated early',
    @par_p01 = 'REVIEW=COMPLETED, APPROVAL=ACTIVE, SIGNATURE=PENDING, signer assignment=PENDING, workflow=ACTIVE',
    @par_p01);

-- Complete step B (the approval).
CALL sp_record_approval_decision(@par_app_wp, @daniel, 'APPROVED', 'Parallel approval', NULL);
SET @par_p02 = CONCAT_WS(', ',
    CONCAT('REVIEW=',    fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_rev_step))),
    CONCAT('APPROVAL=',  fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_app_step))),
    CONCAT('SIGNATURE=', fn__gap_code((SELECT StepStatusID FROM WorkflowStep WHERE WorkflowStepID = @par_sig_step))),
    CONCAT('signer assignment=', fn__gap_code((SELECT AssignmentStatusID FROM WorkflowParticipant WHERE WorkflowParticipantID = @par_sig_wp))),
    CONCAT('workflow=',  fn__gap_code((SELECT WorkflowStatusID FROM Workflow WHERE WorkflowID = @par_wf))));
CALL sp__gap_check('TC-PAR-P02', 'After both parallel steps: sequence 2 becomes ACTIVE',
    @par_p02 = 'REVIEW=COMPLETED, APPROVAL=COMPLETED, SIGNATURE=ACTIVE, signer assignment=ACTIVE, workflow=ACTIVE',
    @par_p02);


-- ============================================================================
-- TC-SEQ-BOUND-01  SequenceNumber must be positive
-- ============================================================================
SET @step_count_before = (SELECT COUNT(*) FROM WorkflowStep);
CALL sp__gap_expect_reject('TC-SEQ-BOUND-01', 'Direct INSERT of a WorkflowStep with SequenceNumber 0',
    'INSERT INTO WorkflowStep (WorkflowID, SequenceNumber, StepTypeID, StepStatusID)
     VALUES (@par_wf, 0,
             (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = ''STEP_TYPE'' AND Code = ''REVIEW''),
             (SELECT ReferenceDataID FROM ReferenceData WHERE DomainName = ''STEP_STATUS'' AND Code = ''PENDING''))');
CALL sp__gap_new_doc('GAP-DEMO Sequence Boundary', @seq_doc, @seq_ver);
CALL sp__gap_expect_reject('TC-SEQ-BOUND-01', 'sp_initiate_workflow with a step at SequenceNumber 0',
    'CALL sp_initiate_workflow(@olivia, @seq_doc, @seq_ver, ''FULL_REVIEW_APPROVAL_SIGNATURE'', NOW() + INTERVAL 30 DAY,
        JSON_ARRAY(JSON_OBJECT(''sequence_number'', 0, ''step_type'', ''REVIEW'', ''due_date'', @due7,
            ''participants'', JSON_ARRAY(JSON_OBJECT(''user_id'', @marcus, ''role_id'', @rev_role, ''action'', ''REVIEW'', ''required'', 1)))))');
CALL sp__gap_check('TC-SEQ-BOUND-01', 'Verification: no step with SequenceNumber <= 0 exists',
    (SELECT COUNT(*) FROM WorkflowStep WHERE SequenceNumber <= 0) = 0
    AND (SELECT COUNT(*) FROM WorkflowStep) = @step_count_before
    AND (SELECT COUNT(*) FROM Workflow WHERE DocumentVersionID = @seq_ver) = 0,
    CONCAT('WorkflowStep rows before=', @step_count_before, ' after=', (SELECT COUNT(*) FROM WorkflowStep),
           '; no workflow created for the test document'));


-- ============================================================================
-- TC-DATE-BOUND-01 / TC-DATE-N01  Date rules
--   chk_WorkflowStep_DueDate        DueDateTime >= ActivationDateTime
--   chk_WorkflowParticipant_DueDate DueDateTime >= ActivationDateTime
--   chk_Workflow_Expiration         ExpirationDateTime >= StartDateTime
-- ============================================================================
CALL sp__gap_new_doc('GAP-DEMO Date Rules', @date_doc, @date_ver);
CALL sp_initiate_workflow(@olivia, @date_doc, @date_ver, 'FULL_REVIEW_APPROVAL_SIGNATURE',
    NOW() + INTERVAL 30 DAY, @steps_standard);
SET @date_wf = (SELECT MAX(WorkflowID) FROM Workflow WHERE DocumentVersionID = @date_ver);
SET @date_step = (SELECT WorkflowStepID FROM WorkflowStep WHERE WorkflowID = @date_wf AND SequenceNumber = 1);
SET @date_wp = (SELECT WorkflowParticipantID FROM WorkflowParticipant WHERE WorkflowStepID = @date_step);

CALL sp__gap_expect_ok('TC-DATE-BOUND-01', 'Step DueDateTime equal to ActivationDateTime (lower boundary)',
    'UPDATE WorkflowStep SET DueDateTime = ActivationDateTime WHERE WorkflowStepID = @date_step');
CALL sp__gap_check('TC-DATE-BOUND-01', 'Verification: boundary value stored',
    (SELECT DueDateTime = ActivationDateTime FROM WorkflowStep WHERE WorkflowStepID = @date_step),
    (SELECT CONCAT('Activation=', ActivationDateTime, ' Due=', DueDateTime) FROM WorkflowStep WHERE WorkflowStepID = @date_step));
CALL sp__gap_expect_ok('TC-DATE-BOUND-01', 'Workflow ExpirationDateTime equal to StartDateTime (lower boundary)',
    'UPDATE Workflow SET ExpirationDateTime = StartDateTime WHERE WorkflowID = @date_wf');
-- Put the expiration back so the workflow stays usable.
UPDATE Workflow SET ExpirationDateTime = NOW() + INTERVAL 30 DAY WHERE WorkflowID = @date_wf;

CALL sp__gap_expect_reject('TC-DATE-N01', 'Step DueDateTime 1 second before ActivationDateTime',
    'UPDATE WorkflowStep SET DueDateTime = ActivationDateTime - INTERVAL 1 SECOND WHERE WorkflowStepID = @date_step');
CALL sp__gap_expect_reject('TC-DATE-N01', 'Participant DueDateTime 1 day before ActivationDateTime',
    'UPDATE WorkflowParticipant SET DueDateTime = ActivationDateTime - INTERVAL 1 DAY WHERE WorkflowParticipantID = @date_wp');
CALL sp__gap_expect_reject('TC-DATE-N01', 'Workflow ExpirationDateTime 1 day before StartDateTime',
    'UPDATE Workflow SET ExpirationDateTime = StartDateTime - INTERVAL 1 DAY WHERE WorkflowID = @date_wf');
CALL sp__gap_check('TC-DATE-N01', 'Verification: no invalid date is stored anywhere',
    (SELECT COUNT(*) FROM WorkflowStep WHERE DueDateTime < ActivationDateTime) = 0
    AND (SELECT COUNT(*) FROM WorkflowParticipant WHERE DueDateTime < ActivationDateTime) = 0
    AND (SELECT COUNT(*) FROM Workflow WHERE ExpirationDateTime < StartDateTime) = 0,
    'Rows violating the date rules: 0');


-- ============================================================================
-- TC-FR02-N02  At most one CURRENT version per document
-- ============================================================================
CALL sp__gap_new_doc('GAP-DEMO One Current Version', @cur_doc, @cur_ver);
CALL sp__gap_check('TC-FR02-N02', 'Setup: version 1 is CURRENT',
    fn__gap_code((SELECT CurrentVersionStatusID FROM DocumentVersion WHERE DocumentVersionID = @cur_ver)) = 'CURRENT',
    CONCAT('DocumentID ', @cur_doc, ' version 1 = CURRENT'));
CALL sp__gap_expect_reject('TC-FR02-N02', 'INSERT a second version already marked CURRENT',
    'INSERT INTO DocumentVersion (DocumentID, VersionNumber, EffectiveInformation, CreatedByUserID, CurrentVersionStatusID)
     VALUES (@cur_doc, 2, ''second current'', @olivia, @ver_current)');
CALL sp__gap_expect_ok('TC-FR02-N02', 'Setup: INSERT version 2 as DRAFT',
    'INSERT INTO DocumentVersion (DocumentID, VersionNumber, EffectiveInformation, CreatedByUserID, CurrentVersionStatusID)
     VALUES (@cur_doc, 2, ''draft version'', @olivia, @ver_draft)');
CALL sp__gap_expect_reject('TC-FR02-N02', 'UPDATE the DRAFT version 2 to CURRENT while version 1 is CURRENT',
    'UPDATE DocumentVersion SET CurrentVersionStatusID = @ver_current WHERE DocumentID = @cur_doc AND VersionNumber = 2');
CALL sp__gap_check('TC-FR02-N02', 'Verification: exactly one CURRENT version for the document',
    (SELECT COUNT(*) FROM DocumentVersion WHERE DocumentID = @cur_doc AND CurrentVersionStatusID = @ver_current) = 1,
    (SELECT GROUP_CONCAT(CONCAT('v', VersionNumber, '=', fn__gap_code(CurrentVersionStatusID)) ORDER BY VersionNumber)
       FROM DocumentVersion WHERE DocumentID = @cur_doc));
CALL sp__gap_check('TC-FR02-N02', 'Verification: no document in the database has two CURRENT versions',
    (SELECT COUNT(*) FROM (SELECT DocumentID FROM DocumentVersion WHERE CurrentVersionStatusID = @ver_current
                            GROUP BY DocumentID HAVING COUNT(*) > 1) x) = 0,
    'Documents with more than one CURRENT version: 0');


-- ============================================================================
-- TC-FR16-N02  Completion rejected once ExpirationDateTime has passed,
--              before the expiration sweep has run
-- ============================================================================
CALL sp__gap_new_doc('GAP-DEMO Expired Before Sweep', @exp_doc, @exp_ver);
CALL sp_initiate_workflow(@olivia, @exp_doc, @exp_ver, 'FULL_REVIEW_APPROVAL_SIGNATURE',
    NOW() + INTERVAL 30 DAY, @steps_standard);
SET @exp_wf = (SELECT MAX(WorkflowID) FROM Workflow WHERE DocumentVersionID = @exp_ver);
SET @exp_wp = (SELECT wp.WorkflowParticipantID FROM WorkflowParticipant wp
                 JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
                WHERE ws.WorkflowID = @exp_wf AND ws.SequenceNumber = 1);
-- Move the dates into the past (start 2 h ago, expired 1 h ago).
-- The sweep (sp_expire_workflows) is NOT run.
UPDATE Workflow
   SET StartDateTime = NOW() - INTERVAL 2 HOUR,
       ExpirationDateTime = NOW() - INTERVAL 1 HOUR
 WHERE WorkflowID = @exp_wf;
SET @exp_audit_before = (SELECT COUNT(*) FROM AuditLog);
CALL sp__gap_check('TC-FR16-N02', 'Setup: workflow still ACTIVE but past its ExpirationDateTime',
    (SELECT fn__gap_code(WorkflowStatusID) = 'ACTIVE' AND ExpirationDateTime <= NOW() FROM Workflow WHERE WorkflowID = @exp_wf),
    (SELECT CONCAT('WorkflowID ', WorkflowID, ' status=', fn__gap_code(WorkflowStatusID), ' expired at ', ExpirationDateTime)
       FROM Workflow WHERE WorkflowID = @exp_wf));
CALL sp__gap_expect_reject('TC-FR16-N02', 'Assigned reviewer completes review after expiration',
    'CALL sp_complete_review_acknowledgement(@exp_wp, @marcus)');
CALL sp__gap_check('TC-FR16-N02', 'Verification: assignment still ACTIVE, no completion time, no audit row',
    (SELECT fn__gap_code(AssignmentStatusID) = 'ACTIVE' AND CompletionDateTime IS NULL
       FROM WorkflowParticipant WHERE WorkflowParticipantID = @exp_wp)
    AND (SELECT COUNT(*) FROM AuditLog) = @exp_audit_before,
    (SELECT CONCAT('assignment=', fn__gap_code(AssignmentStatusID), ', CompletionDateTime=', IFNULL(CompletionDateTime, 'NULL'),
                   ', AuditLog rows before=', @exp_audit_before, ' after=', (SELECT COUNT(*) FROM AuditLog))
       FROM WorkflowParticipant WHERE WorkflowParticipantID = @exp_wp));
CALL sp__gap_check('TC-FR16-N02', 'Verification: workflow not yet EXPIRED (guard works without the sweep)',
    (SELECT fn__gap_code(WorkflowStatusID) FROM Workflow WHERE WorkflowID = @exp_wf) = 'ACTIVE',
    'Workflow status = ACTIVE');


-- ============================================================================
-- TC-CONC-01 setup (the race itself is run by 180_concurrency_test.sh)
--   Sequence 1: APPROVAL (Daniel). Sequence 2: SIGNATURE (Sofia).
-- ============================================================================
CALL sp__gap_new_doc('GAP-DEMO Concurrency', @conc_doc, @conc_ver);
CALL sp_initiate_workflow(@olivia, @conc_doc, @conc_ver, 'FULL_REVIEW_APPROVAL_SIGNATURE',
    NOW() + INTERVAL 30 DAY,
    JSON_ARRAY(
        JSON_OBJECT('sequence_number', 1, 'step_type', 'APPROVAL', 'due_date', @due7,
            'participants', JSON_ARRAY(JSON_OBJECT('user_id', @daniel, 'role_id', @app_role, 'action', 'APPROVAL', 'required', 1))),
        JSON_OBJECT('sequence_number', 2, 'step_type', 'SIGNATURE', 'due_date', @due14,
            'participants', JSON_ARRAY(JSON_OBJECT('user_id', @sofia, 'role_id', @sig_role, 'action', 'SIGNATURE', 'required', 1)))));
SET @conc_wf = (SELECT MAX(WorkflowID) FROM Workflow WHERE DocumentVersionID = @conc_ver);
SELECT @conc_wf AS ConcurrencyWorkflowID,
       (SELECT wp.WorkflowParticipantID FROM WorkflowParticipant wp
          JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
         WHERE ws.WorkflowID = @conc_wf AND ws.SequenceNumber = 1) AS ConcurrencyParticipantID,
       @daniel AS ApproverUserID;


-- ============================================================================
-- Results
-- ============================================================================
SELECT id AS `#`, test_id AS TestID, test_name AS Test, result AS Result, detail AS Detail
  FROM gap_results ORDER BY id;

SELECT test_id AS TestID,
       SUM(result = 'PASS') AS Passed,
       SUM(result = 'FAIL') AS Failed,
       IF(SUM(result = 'FAIL') = 0, 'PASS', 'FAIL') AS TestResult
  FROM gap_results GROUP BY test_id ORDER BY MIN(id);

SELECT SUM(result = 'PASS') AS Passed, SUM(result = 'FAIL') AS Failed,
       IF(SUM(result = 'FAIL') = 0, 'ALL OPEN TEST CASES PASSED', 'SOME CHECKS FAILED') AS Summary
  FROM gap_results;

DROP PROCEDURE IF EXISTS sp__gap_check;
DROP PROCEDURE IF EXISTS sp__gap_expect_reject;
DROP PROCEDURE IF EXISTS sp__gap_expect_ok;
DROP PROCEDURE IF EXISTS sp__gap_new_doc;
DROP FUNCTION IF EXISTS fn__gap_code;
DROP TEMPORARY TABLE IF EXISTS gap_results;

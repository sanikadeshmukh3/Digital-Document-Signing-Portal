#!/usr/bin/env bash
# TC-CONC-01: two sessions try to complete the same approval at the same time.
# Run after 180_open_test_cases.sql, which creates the workflow it uses.
# Usage: bash database/06_demo_tests/180_concurrency_test.sh <database>
#   (needs MYSQL_PWD, DB_HOST, DB_PORT and DB_ADMIN_USER, e.g. from build/.env)
DB=$1
M() { mysql -h"$DB_HOST" -P"$DB_PORT" -u"$DB_ADMIN_USER" "$DB" "$@"; }
Q() { M -N -B -e "$1"; }

read WP USER < <(Q "SELECT wp.WorkflowParticipantID, wp.UserID FROM WorkflowParticipant wp
  JOIN WorkflowStep ws ON ws.WorkflowStepID = wp.WorkflowStepID
  JOIN Workflow w ON w.WorkflowID = ws.WorkflowID
  JOIN Document d ON d.DocumentID = w.DocumentID
  WHERE d.Title = 'GAP-DEMO Concurrency' AND ws.SequenceNumber = 1")
echo "Participant $WP, approver $USER"
echo "Before: $(Q "SELECT CONCAT('assignment=', (SELECT Code FROM ReferenceData WHERE ReferenceDataID = AssignmentStatusID),
  ', decisions=', (SELECT COUNT(*) FROM ApprovalDecision WHERE WorkflowParticipantID = $WP))
  FROM WorkflowParticipant WHERE WorkflowParticipantID = $WP")"

# Session L holds the participant row for 3 seconds so A and B queue up together.
M -e "START TRANSACTION; SELECT WorkflowParticipantID FROM WorkflowParticipant WHERE WorkflowParticipantID = $WP FOR UPDATE; DO SLEEP(3); COMMIT;" > /dev/null &
L=$!
sleep 1
M -e "CALL sp_record_approval_decision($WP, $USER, 'APPROVED', 'session A', NULL)" > /tmp/conc_A.txt 2>&1 & A=$!
M -e "CALL sp_record_approval_decision($WP, $USER, 'APPROVED', 'session B', NULL)" > /tmp/conc_B.txt 2>&1 & B=$!
wait $A; RA=$?; wait $B; RB=$?; wait $L
echo "Session A exit=$RA $(cat /tmp/conc_A.txt)"
echo "Session B exit=$RB $(cat /tmp/conc_B.txt)"

M -t -e "SELECT * FROM ApprovalDecision WHERE WorkflowParticipantID = $WP;
SELECT (SELECT Code FROM ReferenceData WHERE ReferenceDataID = AssignmentStatusID) AS AssignmentStatus, CompletionDateTime
  FROM WorkflowParticipant WHERE WorkflowParticipantID = $WP;
SELECT ws.SequenceNumber, (SELECT Code FROM ReferenceData WHERE ReferenceDataID = ws.StepStatusID) AS StepStatus
  FROM WorkflowStep ws WHERE ws.WorkflowID = (SELECT WorkflowID FROM WorkflowStep WHERE WorkflowStepID =
  (SELECT WorkflowStepID FROM WorkflowParticipant WHERE WorkflowParticipantID = $WP)) ORDER BY 1;"

DEC=$(Q "SELECT COUNT(*) FROM ApprovalDecision WHERE WorkflowParticipantID = $WP")
ST=$(Q "SELECT Code FROM ReferenceData WHERE ReferenceDataID = (SELECT AssignmentStatusID FROM WorkflowParticipant WHERE WorkflowParticipantID = $WP)")
OK=$(( (RA == 0) + (RB == 0) ))
if [ "$OK" -eq 1 ] && [ "$DEC" -eq 1 ] && [ "$ST" = "COMPLETED" ]; then
  echo "TC-CONC-01 PASS: 1 of 2 concurrent sessions succeeded; ApprovalDecision rows=$DEC; assignment=$ST"
else
  echo "TC-CONC-01 FAIL: successes=$OK; ApprovalDecision rows=$DEC; assignment=$ST"
fi

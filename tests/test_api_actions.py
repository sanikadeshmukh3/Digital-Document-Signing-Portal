"""Unit tests for metadata-driven workflow actions and assignments.

No database needed: db.call_procedure / db.query are monkeypatched.
"""
from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


def _transition(code, role="Document Owner", order=30, **extra):
    row = {
        "TransitionCode": code,
        "ActionDisplayName": code.replace("_", " ").title(),
        "CurrentStatusCode": "ACTIVE",
        "TargetStatusCode": "CANCELLED",
        "TargetStatusDisplayName": "Cancelled",
        "AuthorizedRole": role,
        "RequiresReasonFlag": 1,
        "ReasonLabel": "Cancellation Reason",
        "ConfirmationRequiredFlag": 1,
        "DisplayOrder": order,
        "Description": "desc",
    }
    row.update(extra)
    return row


def _assignment(action="APPROVAL", status="ACTIVE", workflow_status="ACTIVE"):
    return {
        "WorkflowParticipantID": 77,
        "WorkflowID": 5,
        "WorkflowStepID": 12,
        "SequenceNumber": 2,
        "AssignedAction": action,
        "AssignedActionName": action.title(),
        "AssignmentStatus": status,
        "WorkflowStatus": workflow_status,
        "RequiredFlag": 1,
        "DueDateTime": None,
        "DocumentVersionID": 3,
    }


class FakeDb:
    """Records calls and answers from canned procedure/query results."""

    def __init__(self, procedures=None, query_rows=None):
        self.procedures = procedures or {}
        self.query_rows = query_rows or []
        self.calls = []
        self.actors = []

    def call_procedure(self, name, args, actor_user_id=None):
        self.calls.append((name, args))
        self.actors.append(actor_user_id)
        return self.procedures.get(name, [])

    def query(self, sql, params):
        self.calls.append(("query", params))
        if "fn_validate_screen_field" in sql:
            return [{"Error": None}]
        return self.query_rows

    def install(self, monkeypatch):
        monkeypatch.setattr(main.db, "call_procedure", self.call_procedure)
        monkeypatch.setattr(main.db, "query", self.query)
        return self


# ------------------------------------------------------------
# GET actions
# ------------------------------------------------------------

def test_actions_are_one_per_transition_and_sorted_by_display_order(monkeypatch):
    FakeDb(procedures={
        "sp_get_allowed_workflow_transitions": [
            _transition("CANCEL_WORKFLOW", role="Document Owner", order=30),
            _transition("CANCEL_WORKFLOW", role="System Administrator", order=30),
            _transition("REJECT_WORKFLOW", role="Approver", order=20),
        ]
    }).install(monkeypatch)

    actions = client.get("/api/workflows/5/actions?userId=1").json()["actions"]

    assert [a["transitionCode"] for a in actions] == ["REJECT_WORKFLOW", "CANCEL_WORKFLOW"]
    assert actions[1]["authorizedRoles"] == ["Document Owner", "System Administrator"]


def test_actions_flag_transitions_without_a_handler(monkeypatch):
    FakeDb(procedures={
        "sp_get_allowed_workflow_transitions": [
            _transition("EXPIRE_WORKFLOW", role="System Administrator", order=50),
            _transition("CANCEL_WORKFLOW"),
        ]
    }).install(monkeypatch)

    actions = {
        a["transitionCode"]: a
        for a in client.get("/api/workflows/5/actions?userId=1").json()["actions"]
    }
    assert actions["CANCEL_WORKFLOW"]["executable"] is True
    assert actions["EXPIRE_WORKFLOW"]["executable"] is False


# ------------------------------------------------------------
# POST actions/{code}
# ------------------------------------------------------------

def test_action_not_offered_to_user_is_403(monkeypatch):
    fake = FakeDb(procedures={"sp_get_allowed_workflow_transitions": []}).install(monkeypatch)

    response = client.post(
        "/api/workflows/5/actions/CANCEL_WORKFLOW",
        json={"currentUserId": 9, "reason": "x"},
    )
    assert response.status_code == 403
    assert all(name != "sp_cancel_workflow" for name, _ in fake.calls)


def test_action_requiring_reason_rejects_blank_reason(monkeypatch):
    fake = FakeDb(procedures={
        "sp_get_allowed_workflow_transitions": [_transition("CANCEL_WORKFLOW")]
    }).install(monkeypatch)

    response = client.post(
        "/api/workflows/5/actions/CANCEL_WORKFLOW",
        json={"currentUserId": 1, "reason": "   "},
    )
    assert response.status_code == 400
    assert response.json()["detail"]["fieldErrors"]["reason"] == "Cancellation Reason is required."
    assert all(name != "sp_cancel_workflow" for name, _ in fake.calls)


def test_cancel_action_calls_cancel_procedure(monkeypatch):
    fake = FakeDb(procedures={
        "sp_get_allowed_workflow_transitions": [_transition("CANCEL_WORKFLOW")]
    }).install(monkeypatch)

    response = client.post(
        "/api/workflows/5/actions/CANCEL_WORKFLOW",
        json={"currentUserId": 1, "reason": "Superseded"},
    )
    assert response.status_code == 200
    assert ("sp_cancel_workflow", [5, 1, "Superseded"]) in fake.calls


def test_reject_action_records_rejected_decision_on_users_assignment(monkeypatch):
    fake = FakeDb(
        procedures={
            "sp_get_allowed_workflow_transitions": [
                _transition("REJECT_WORKFLOW", role="Approver",
                            TargetStatusCode="REJECTED", ReasonLabel="Rejection Reason")
            ]
        },
        query_rows=[_assignment("APPROVAL")],
    ).install(monkeypatch)

    response = client.post(
        "/api/workflows/5/actions/REJECT_WORKFLOW",
        json={"currentUserId": 4, "reason": "Wrong figures"},
    )
    assert response.status_code == 200
    assert (
        "sp_record_approval_decision",
        [77, 4, "REJECTED", None, "Wrong figures"],
    ) in fake.calls


def test_non_executable_action_is_400(monkeypatch):
    FakeDb(procedures={
        "sp_get_allowed_workflow_transitions": [
            _transition("EXPIRE_WORKFLOW", role="System Administrator",
                        RequiresReasonFlag=0)
        ]
    }).install(monkeypatch)

    response = client.post(
        "/api/workflows/5/actions/EXPIRE_WORKFLOW",
        json={"currentUserId": 1},
    )
    assert response.status_code == 400


# ------------------------------------------------------------
# Assignments
# ------------------------------------------------------------

def test_assignments_map_actions_to_metadata_screens(monkeypatch):
    FakeDb(query_rows=[
        _assignment("SIGNATURE"),
        _assignment("REVIEW", status="PENDING"),
    ]).install(monkeypatch)

    body = client.get("/api/workflows/5/assignments?userId=4").json()
    signature, review = body["assignments"]

    assert signature["screenCode"] == "RECORD_SIGNATURE"
    assert signature["actionable"] is True
    assert signature["documentVersionId"] == 3
    assert review["screenCode"] is None
    assert review["actionable"] is False


def test_assignment_on_inactive_workflow_is_not_actionable(monkeypatch):
    FakeDb(query_rows=[_assignment("APPROVAL", workflow_status="CANCELLED")]).install(monkeypatch)

    body = client.get("/api/workflows/5/assignments?userId=4").json()
    assert body["assignments"][0]["actionable"] is False


# ------------------------------------------------------------
# Users and protected writes
# ------------------------------------------------------------

def test_user_lookup_splits_roles(monkeypatch):
    FakeDb(query_rows=[{
        "UserID": 4, "FullName": "Olivia Brooks",
        "AccountStatus": "ACTIVE", "Roles": "Approver|Signer",
    }]).install(monkeypatch)

    body = client.get("/api/users/4").json()
    assert body["name"] == "Olivia Brooks"
    assert body["roles"] == ["Approver", "Signer"]


def test_unknown_user_is_404(monkeypatch):
    FakeDb(query_rows=[]).install(monkeypatch)
    assert client.get("/api/users/999").status_code == 404


def test_signature_defaults_status_to_signed(monkeypatch):
    fake = FakeDb(procedures={
        "sp_get_screen_fields": [
            {"FieldCode": "signatureMethod"},
            {"FieldCode": "signatureReference"},
        ]
    }).install(monkeypatch)

    response = client.post(
        "/api/assignments/77/signature",
        json={
            "currentUserId": 4,
            "documentVersionId": 3,
            "signatureMethod": "TYPED_NAME",
            "signatureReference": "Olivia Brooks",
        },
    )
    assert response.status_code == 200
    assert (
        "sp_record_signature",
        [77, 4, 3, "SIGNED", "TYPED_NAME", "Olivia Brooks"],
    ) in fake.calls


def test_approval_is_validated_against_screen_metadata(monkeypatch):
    fake = FakeDb(procedures={
        "sp_get_screen_fields": [
            {"FieldCode": "decision"},
            {"FieldCode": "comments"},
            {"FieldCode": "rejectionReason"},
        ]
    })
    fake.install(monkeypatch)

    def query(sql, params):
        if "fn_validate_screen_field" in sql and params[1] == "decision":
            return [{"Error": "Decision: 'MAYBE' is not a valid choice."}]
        return [{"Error": None}]

    monkeypatch.setattr(main.db, "query", query)

    response = client.post(
        "/api/assignments/77/approval",
        json={"currentUserId": 4, "decisionCode": "MAYBE"},
    )
    assert response.status_code == 400
    assert "decision" in response.json()["detail"]["fieldErrors"]
    assert all(name != "sp_record_approval_decision" for name, _ in fake.calls)

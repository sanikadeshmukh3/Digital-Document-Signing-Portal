import mysql.connector
from fastapi.testclient import TestClient

from app import main

client = TestClient(main.app)


def test_health(monkeypatch):
    monkeypatch.setattr(main.db, "query", lambda sql, params: [{"ok": 1}])
    response = client.get("/api/health")
    assert response.status_code == 200
    assert response.json() == {"status": "ok"}


def test_indicator_shape(monkeypatch):
    monkeypatch.setattr(
        main.db,
        "call_procedure",
        lambda name, args: [
            {
                "IndicatorValue": "ACTIVE",
                "DisplayName": "Active",
                "Description": "In progress",
                "DisplayOrder": 20,
            }
        ],
    )
    response = client.get("/api/indicators/WORKFLOW_STATUS")
    assert response.status_code == 200
    assert response.json()["values"][0]["code"] == "ACTIVE"


def test_unknown_grid_filter_is_400():
    response = client.get("/api/workflows?notAllowed=x")
    assert response.status_code == 400


def test_dashboard_builds_drilldown_url(monkeypatch):
    monkeypatch.setattr(
        main.db,
        "query",
        lambda sql, params: [
            {
                "MetricCode": "OVERDUE_ACTIVE",
                "MetricLabel": "Overdue Active Workflows",
                "MetricValue": 7,
                "DrilldownStatusCode": "ACTIVE",
                "DrilldownDateField": "ExpirationDateTime",
                "DrilldownDateMode": "BEFORE_NOW",
            }
        ],
    )
    response = client.get("/api/dashboard/daily")
    assert response.status_code == 200
    metric = response.json()["metrics"][0]
    assert metric["drilldown"]["status"] == "ACTIVE"
    assert "dateField=ExpirationDateTime" in metric["gridUrl"]


def test_actions_expose_ui_metadata(monkeypatch):
    monkeypatch.setattr(
        main.db,
        "call_procedure",
        lambda name, args: [
            {
                "TransitionCode": "CANCEL_WORKFLOW",
                "ActionDisplayName": "Cancel Workflow",
                "CurrentStatusCode": "ACTIVE",
                "TargetStatusCode": "CANCELLED",
                "TargetStatusDisplayName": "Cancelled",
                "AuthorizedRole": "Document Owner",
                "RequiresReasonFlag": 1,
                "ReasonLabel": "Cancellation Reason",
                "ConfirmationRequiredFlag": 1,
                "DisplayOrder": 30,
                "Description": "Cancel an active workflow.",
            }
        ],
    )
    response = client.get("/api/workflows/5/actions?userId=1")
    assert response.status_code == 200
    action = response.json()["actions"][0]
    assert action["label"] == "Cancel Workflow"
    assert action["reasonLabel"] == "Cancellation Reason"
    assert action["confirmationRequired"] is True


def test_cancel_calls_protected_procedure(monkeypatch):
    seen = {}

    def fake_call(name, args, actor_user_id=None):
        seen["name"] = name
        seen["args"] = args
        return []

    monkeypatch.setattr(main.db, "call_procedure", fake_call)

    response = client.post(
        "/api/workflows/9/cancel",
        json={"currentUserId": 1, "cancellationReason": "No longer needed"},
    )
    assert response.status_code == 200
    assert seen["name"] == "sp_cancel_workflow"
    assert seen["args"] == [9, 1, "No longer needed"]


def test_initiate_translates_steps_to_database_json(monkeypatch):
    seen = {}

    def fake_call(name, args, actor_user_id=None):
        seen["name"] = name
        seen["args"] = args
        return [{"WorkflowID": 321}]

    monkeypatch.setattr(main.db, "call_procedure", fake_call)

    response = client.post(
        "/api/workflows",
        json={
            "ownerUserId": 1,
            "documentId": 2,
            "documentVersionId": 3,
            "workflowPurposeCode": "FULL_REVIEW_APPROVAL_SIGNATURE",
            "expirationDateTime": "2026-12-31T17:00:00",
            "steps": [
                {
                    "sequenceNumber": 1,
                    "stepType": "REVIEW",
                    "dueDate": "2026-12-10T17:00:00",
                    "participants": [
                        {
                            "userId": 4,
                            "roleId": 2,
                            "action": "REVIEW",
                            "required": True,
                        }
                    ],
                }
            ],
        },
    )
    assert response.status_code == 201
    assert response.json()["workflowId"] == 321
    assert seen["name"] == "sp_initiate_workflow"
    assert '"sequence_number": 1' in seen["args"][5]
    assert '"user_id": 4' in seen["args"][5]


def test_mysql_signal_becomes_400(monkeypatch):
    err = mysql.connector.Error(msg="Business rule rejected.")
    err.errno = 1644

    def fail(sql, params):
        raise err

    monkeypatch.setattr(main.db, "query", fail)
    response = client.get("/api/health")
    assert response.status_code == 400
    assert response.json()["detail"] == "Business rule rejected."

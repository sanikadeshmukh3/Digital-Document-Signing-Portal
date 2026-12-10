"""Audit trail tests (docs/Audit_Trail_Design.md).

Unit tests (no database): audit.py query building, the cursor, and
that every write passes the acting user down to db.call_procedure,
which sets @audit_user_id before the CALL.

Integration tests (built database + app/.env): the /api/audit grid,
paging, the as-of snapshot, ChangedByUserID captured end to end, and
that the application login cannot change history.
"""
from datetime import datetime

import mysql.connector
import pytest
from fastapi.testclient import TestClient

from app import audit, db, main
from app.grid import GridRequestError

unit_client = TestClient(main.app)


# ============================================================
# Unit: query building
# ============================================================

def test_default_page_is_newest_first_with_one_extra_row():
    q = audit.build_page_query({})
    assert q.sort == "newest"
    assert "FROM vw_AuditGrid" in q.sql
    assert "WHERE" not in q.sql
    assert ("ORDER BY EventDateTime DESC, EntityName DESC, "
            "HistoryID DESC, AttributeName DESC") in q.sql
    assert q.params == [51]  # default page size 50, plus one "is there more?" row


def test_filters_are_bound_parameters_on_whitelisted_columns():
    q = audit.build_page_query({
        "entity": "workflow", "entityId": "42", "workflowId": "42",
        "documentId": "7", "changedBy": "3",
        "from": "2026-11-01", "to": "2026-12-01",
    })
    for clause in ("EntityName = %s", "EntityID = %s", "WorkflowID = %s",
                   "DocumentID = %s", "ChangedByUserID = %s",
                   "EventDateTime >= %s", "EventDateTime < %s"):
        assert clause in q.sql
    assert q.params[:7] == ["WORKFLOW", 42, 42, 7, 3,
                            datetime(2026, 11, 1), datetime(2026, 12, 1)]
    # No value is ever pasted into the SQL text.
    assert "42" not in q.sql and "WORKFLOW'" not in q.sql


@pytest.mark.parametrize("params, message", [
    ({"tableName": "Workflow"}, "Unknown filter"),
    ({"entity": "ORDERS"}, "entity must be one of"),
    ({"entityId": "abc"}, "whole number"),
    ({"from": "yesterday"}, "date like"),
    ({"sort": "random"}, "sort must be one of"),
    ({"cursor": "not-a-cursor"}, "cursor is not valid"),
])
def test_bad_requests_are_rejected(params, message):
    with pytest.raises(GridRequestError, match=message):
        audit.build_page_query(params)


def test_limit_is_capped():
    assert audit.build_page_query({"limit": "5000"}).limit == 200


def test_cursor_round_trip_and_direction():
    row = {"EventDateTime": datetime(2026, 12, 1, 9, 31, 0, 123456),
           "EntityName": "WORKFLOW", "HistoryID": 17, "AttributeName": "WorkflowStatus"}
    cursor = audit.encode_cursor(row)
    assert audit.decode_cursor(cursor) == [row["EventDateTime"], "WORKFLOW", 17, "WorkflowStatus"]

    newest = audit.build_page_query({"cursor": cursor})
    assert "(EventDateTime, EntityName, HistoryID, AttributeName) < (%s, %s, %s, %s)" in newest.sql

    oldest = audit.build_page_query({"cursor": cursor, "sort": "oldest"})
    assert "(EventDateTime, EntityName, HistoryID, AttributeName) > (%s, %s, %s, %s)" in oldest.sql
    assert "EventDateTime ASC" in oldest.sql


def test_as_of_query_reads_the_right_history_table():
    sql, params = audit.build_as_of_query("workflow_step", 9, "2026-11-03T23:59:00")
    assert "FROM WorkflowStepHistory" in sql
    assert "WHERE WorkflowStepID = %s AND ValidFrom <= %s" in sql
    assert "(ValidTo IS NULL OR ValidTo > %s)" in sql
    at = datetime(2026, 11, 3, 23, 59)
    assert params == [9, at, at]


def test_as_of_rejects_unknown_entity():
    with pytest.raises(GridRequestError):
        audit.build_as_of_query("Orders", 1, "2026-11-03")


# ============================================================
# Unit: who made the change
# ============================================================

def test_call_procedure_sets_audit_user_before_the_call(monkeypatch):
    log = []

    class FakeCursor:
        def execute(self, sql, params=None):
            log.append(("execute", sql, params))

        def callproc(self, name, args):
            log.append(("callproc", name, args))

        def stored_results(self):
            return []

        def close(self):
            pass

    class FakeConn:
        def cursor(self, dictionary=False):
            return FakeCursor()

        def close(self):
            pass

    monkeypatch.setattr(db, "get_connection", lambda: FakeConn())
    db.call_procedure("sp_cancel_workflow", [5, 3, "x"], actor_user_id=3)

    assert log == [
        ("execute", "SET @audit_user_id = %s", (3,)),
        ("callproc", "sp_cancel_workflow", [5, 3, "x"]),
    ]


def test_write_endpoints_pass_the_acting_user(monkeypatch):
    actors = {}

    def fake_call(name, args, actor_user_id=None):
        actors[name] = actor_user_id
        return []

    monkeypatch.setattr(main.db, "call_procedure", fake_call)

    unit_client.post("/api/workflows/5/cancel",
                     json={"currentUserId": 3, "cancellationReason": "dup"})
    unit_client.post("/api/assignments/77/complete", json={"currentUserId": 4})
    unit_client.post("/api/documents/1/versions",
                     json={"ownerUserId": 2, "versionNumber": 9})

    assert actors["sp_cancel_workflow"] == 3
    assert actors["sp_complete_review_acknowledgement"] == 4
    assert actors["sp_create_document_version"] == 2


def test_audit_endpoint_returns_next_cursor_only_when_more(monkeypatch):
    rows = [
        {"EventDateTime": datetime(2026, 12, 1, 9, 0, 0, i), "EntityName": "WORKFLOW",
         "HistoryID": i, "AttributeName": "WorkflowStatus"}
        for i in range(3)
    ]
    monkeypatch.setattr(main.db, "query", lambda sql, params: rows)

    body = unit_client.get("/api/audit?limit=2").json()
    assert len(body["items"]) == 2 and body["hasMore"] is True
    assert audit.decode_cursor(body["nextCursor"])[2] == 1

    body = unit_client.get("/api/audit?limit=5").json()
    assert body["hasMore"] is False and body["nextCursor"] is None


def test_audit_endpoint_rejects_unknown_filter_with_400():
    response = unit_client.get("/api/audit?tableName=Workflow")
    assert response.status_code == 400
    assert "Unknown filter" in response.json()["detail"]


# ============================================================
# Integration (built database)
# ============================================================

def _admin_one(admin_conn, sql, params=()):
    cur = admin_conn.cursor(dictionary=True)
    cur.execute(sql, params)
    row = cur.fetchone()
    cur.fetchall()
    cur.close()
    return row


def test_grid_for_one_workflow_spans_its_tables(client):
    body = client.get("/api/audit?workflowId=1&sort=oldest&limit=200").json()
    items = body["items"]
    assert items, "baseline should give every workflow a history"
    assert {i["WorkflowID"] for i in items} == {1}
    assert {"WORKFLOW", "WORKFLOW_STEP", "WORKFLOW_PARTICIPANT"} <= {i["EntityName"] for i in items}
    times = [i["EventDateTime"] for i in items]
    assert times == sorted(times)


def test_paging_walks_every_row_once(client):
    full = client.get("/api/audit?workflowId=1&limit=200").json()["items"]
    seen, cursor = [], None
    while True:
        url = "/api/audit?workflowId=1&limit=3" + (f"&cursor={cursor}" if cursor else "")
        page = client.get(url).json()
        seen += page["items"]
        cursor = page["nextCursor"]
        if not page["hasMore"]:
            break
    key = lambda r: (r["EntityName"], r["HistoryID"], r["AttributeName"])  # noqa: E731
    assert [key(r) for r in seen] == [key(r) for r in full]
    assert len(set(map(key, seen))) == len(seen)


def test_write_through_api_records_the_portal_user(client, admin_conn):
    """End to end: API write -> trigger -> history row -> grid -> as-of."""
    # A fresh document with no versions (sp_create_document_version only
    # allows a new version when there is no CURRENT one), so the test can
    # be re-run.
    ref = _admin_one(admin_conn,
                     "SELECT OwnerUserID, ClassificationID, LifecycleStatusID"
                     " FROM Document ORDER BY DocumentID LIMIT 1")
    cur = admin_conn.cursor()
    cur.execute(
        "INSERT INTO Document (Title, OwnerUserID, ClassificationID, LifecycleStatusID)"
        " VALUES ('AUDIT-TEST document', %s, %s, %s)",
        (ref["OwnerUserID"], ref["ClassificationID"], ref["LifecycleStatusID"]),
    )
    doc = {"DocumentID": cur.lastrowid, "OwnerUserID": ref["OwnerUserID"]}
    cur.close()
    nxt = {"n": 1}
    # Times come from the database clock, like the history timestamps.
    before = _admin_one(admin_conn, "SELECT NOW(6) AS t")["t"]

    response = client.post(
        f"/api/documents/{doc['DocumentID']}/versions",
        json={"ownerUserId": doc["OwnerUserID"], "versionNumber": nxt["n"],
              "effectiveInformation": "AUDIT-TEST version"},
    )
    assert response.status_code == 201, response.text
    version_id = response.json()["documentVersionId"]

    hist = _admin_one(admin_conn,
                      "SELECT ChangeType, ChangedByUserID, ChangedByDbLogin"
                      " FROM DocumentVersionHistory WHERE DocumentVersionID = %s"
                      " ORDER BY HistoryID LIMIT 1", (version_id,))
    assert hist["ChangeType"] == "INSERT"
    assert hist["ChangedByUserID"] == doc["OwnerUserID"]
    from dotenv import dotenv_values
    import os
    app_user = dotenv_values(os.path.join(os.path.dirname(os.path.dirname(
        os.path.abspath(__file__))), "app", ".env"))["APP_DB_USER"]
    assert hist["ChangedByDbLogin"].startswith(app_user + "@")

    grid = client.get(f"/api/audit?entity=DOCUMENT_VERSION&entityId={version_id}").json()
    info = [i for i in grid["items"] if i["AttributeName"] == "EffectiveInformation"]
    assert info and info[0]["NewValue"] == "AUDIT-TEST version"
    assert info[0]["ChangedByUserID"] == doc["OwnerUserID"]

    after = _admin_one(admin_conn, "SELECT NOW(6) AS t")["t"]
    now = client.get(f"/api/audit/document_version/{version_id}/as-of",
                     params={"at": after.isoformat()}).json()
    assert now["snapshot"]["VersionNumber"] == nxt["n"]

    earlier = client.get(f"/api/audit/document_version/{version_id}/as-of",
                         params={"at": before.isoformat()}).json()
    assert earlier["snapshot"] is None


def test_as_of_bad_input_is_400(client):
    assert client.get("/api/audit/orders/1/as-of?at=2026-11-03").status_code == 400
    assert client.get("/api/audit/workflow/1/as-of?at=tuesday").status_code == 400


@pytest.mark.parametrize("statement", [
    "UPDATE WorkflowHistory SET ChangedByUserID = 999 WHERE HistoryID = 1",
    "DELETE FROM WorkflowHistory WHERE HistoryID = 1",
    "INSERT INTO WorkflowHistory (WorkflowID) VALUES (1)",
])
def test_application_login_cannot_change_history(app_conn, statement):
    cur = app_conn.cursor()
    with pytest.raises(mysql.connector.Error) as err:
        cur.execute(statement)
    cur.close()
    app_conn.rollback()
    assert err.value.errno == 1142  # command denied

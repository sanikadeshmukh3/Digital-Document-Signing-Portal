"""Integration tests: the real service against a built database.

Run (WSL, project folder, venv active):
    pytest -v
"""
import mysql.connector
import pytest

from app import grid


# ============================================================
# Helpers
# ============================================================

def walk_all_pages(client, page_size, **filters):
    """Follow nextCursor until the last page; return every row."""
    rows, cursor, pages = [], None, 0
    while True:
        params = {"limit": page_size, **filters}
        if cursor:
            params["cursor"] = cursor
        body = client.get("/api/workflows", params=params).json()
        rows.extend(body["items"])
        pages += 1
        assert pages < 10_000, "paging did not terminate"
        if not body["hasMore"]:
            assert body["nextCursor"] is None
            return rows
        cursor = body["nextCursor"]


def count(client, **filters):
    response = client.get("/api/workflows/count", params=filters)
    assert response.status_code == 200, response.text
    return response.json()["count"]


# ============================================================
# Health
# ============================================================

def test_health(client):
    assert client.get("/api/health").json() == {"status": "ok"}


# ============================================================
# 1. Indicators
# ============================================================

def test_indicator_returns_code_and_label(client):
    body = client.get("/api/indicators/SIGNATURE_METHOD").json()
    assert {"code": "TYPED_NAME", "label": "Typed Name"}.items() <= body["values"][0].items()


def test_unknown_indicator_is_400(client):
    response = client.get("/api/indicators/NO_SUCH_LIST")
    assert response.status_code == 400
    assert "Unknown indicator" in response.json()["detail"]


def test_new_indicator_value_appears_without_code_change(client, admin_conn):
    """The lecture demo: one INSERT, call again, the option is there."""
    cur = admin_conn.cursor()
    cur.execute("DELETE FROM ReferenceData WHERE Description = 'API-TEST'")
    try:
        before = client.get("/api/indicators/SIGNATURE_METHOD").json()["values"]
        assert "API_TEST_METHOD" not in {v["code"] for v in before}

        cur.execute(
            "INSERT INTO ReferenceData (DomainName, Code, DisplayName, Description, DisplayOrder)"
            " VALUES ('SIGNATURE_METHOD', 'API_TEST_METHOD', 'API Test Method', 'API-TEST', 99)")

        after = client.get("/api/indicators/SIGNATURE_METHOD").json()["values"]
        assert "API_TEST_METHOD" in {v["code"] for v in after}
        assert len(after) == len(before) + 1
    finally:
        cur.execute("DELETE FROM ReferenceData WHERE Description = 'API-TEST'")


# ============================================================
# 2-3. Screens
# ============================================================

def test_screen_definition(client):
    body = client.get("/api/screens/RECORD_SIGNATURE").json()
    assert body["title"] == "Sign Document"
    assert [f["fieldCode"] for f in body["fields"]] == ["signatureMethod", "signatureReference"]
    method = body["fields"][0]
    assert method["inputType"] == "SELECT"
    assert method["indicatorName"] == "SIGNATURE_METHOD"
    assert method["required"] is True


def test_unknown_screen_is_400(client):
    response = client.get("/api/screens/NO_SUCH_SCREEN")
    assert response.status_code == 400
    assert "Unknown screen" in response.json()["detail"]


def test_validate_catches_missing_required_fields(client):
    body = client.post("/api/screens/RECORD_SIGNATURE/validate", json={}).json()
    assert body["valid"] is False
    assert set(body["errors"]) == {"signatureMethod", "signatureReference"}


def test_validate_accepts_good_values(client):
    body = client.post("/api/screens/RECORD_SIGNATURE/validate", json={
        "signatureMethod": "TYPED_NAME",
        "signatureReference": "Olivia Brooks",
    }).json()
    assert body == {"screenCode": "RECORD_SIGNATURE", "valid": True, "errors": {}}


def test_validate_rejects_bad_choice_short_text_and_unknown_field(client):
    body = client.post("/api/screens/RECORD_SIGNATURE/validate", json={
        "signatureMethod": "FINGERPRINT",
        "signatureReference": "A",
        "favouriteColour": "blue",
    }).json()
    assert body["valid"] is False
    assert "not a valid choice" in body["errors"]["signatureMethod"]
    assert "at least 2" in body["errors"]["signatureReference"]
    assert body["errors"]["favouriteColour"] == "Unknown field."


# ============================================================
# 4. Workflow actions
# ============================================================

def test_actions_for_a_workflow(client):
    rows = client.get("/api/workflows", params={"limit": 1, "status": "ACTIVE"}).json()["items"]
    if not rows:
        pytest.skip("no ACTIVE workflow in this database")
    workflow = rows[0]
    response = client.get(f"/api/workflows/{workflow['WorkflowID']}/actions",
                          params={"userId": workflow["OwnerUserID"]})
    assert response.status_code == 200, response.text
    for action in response.json()["actions"]:
        assert action["currentStatusCode"] == "ACTIVE"


def test_actions_for_missing_workflow_is_400(client):
    response = client.get("/api/workflows/999999999/actions", params={"userId": 1})
    assert response.status_code == 400
    assert "does not exist" in response.json()["detail"]


def test_actions_requires_user_id(client):
    assert client.get("/api/workflows/1/actions").status_code == 422


# ============================================================
# 5-6. Grid
# ============================================================

def test_grid_default_page(client):
    body = client.get("/api/workflows").json()
    assert body["limit"] == 50
    assert len(body["items"]) <= 50
    if body["items"]:
        assert set(body["items"][0]) == set(grid.GRID_COLUMNS)


def test_grid_page_size_is_capped(client):
    body = client.get("/api/workflows", params={"limit": 5000}).json()
    assert body["limit"] == 200
    assert len(body["items"]) <= 200


def test_paging_returns_every_row_exactly_once(client):
    total = count(client)
    rows = walk_all_pages(client, page_size=7)
    ids = [r["WorkflowID"] for r in rows]
    assert len(ids) == len(set(ids)), "a row appeared on two pages"
    assert len(ids) == total, "paging missed rows (count and pages disagree)"


def test_paging_order_is_newest_first_with_unstarted_last(client):
    rows = walk_all_pages(client, page_size=7)
    keys = [(r["StartDateTime"] is not None, r["StartDateTime"] or "", r["WorkflowID"])
            for r in rows]
    assert keys == sorted(keys, reverse=True)


def test_ascending_sort_returns_every_row(client):
    rows = walk_all_pages(client, page_size=7, sort="startAsc")
    assert len({r["WorkflowID"] for r in rows}) == count(client)


def test_status_filter(client):
    rows = walk_all_pages(client, page_size=50, status="COMPLETED")
    assert all(r["WorkflowStatusCode"] == "COMPLETED" for r in rows)
    assert len(rows) == count(client, status="COMPLETED")


def test_title_filter_is_a_contains_search(client):
    first = client.get("/api/workflows", params={"limit": 1}).json()["items"]
    if not first:
        pytest.skip("no workflows")
    word = first[0]["DocumentTitle"].split()[0]
    rows = client.get("/api/workflows", params={"title": word, "limit": 200}).json()["items"]
    assert rows and all(word.lower() in r["DocumentTitle"].lower() for r in rows)


def test_unknown_filter_is_400(client):
    response = client.get("/api/workflows", params={"colour": "red"})
    assert response.status_code == 400
    assert "Unknown filter" in response.json()["detail"]


def test_bad_cursor_is_400(client):
    assert client.get("/api/workflows", params={"cursor": "garbage"}).status_code == 400


def test_bad_sort_is_400(client):
    assert client.get("/api/workflows", params={"sort": "DocumentTitle"}).status_code == 400


def test_sql_injection_in_a_filter_finds_nothing(client):
    body = client.get("/api/workflows", params={"status": "ACTIVE' OR '1'='1"}).json()
    assert body["items"] == []
    assert count(client, status="ACTIVE' OR '1'='1") == 0


# ============================================================
# 7. Dashboard + drill-down
# ============================================================

def test_dashboard_has_metrics(client):
    metrics = client.get("/api/dashboard/daily").json()["metrics"]
    codes = {m["code"] for m in metrics}
    assert {"ACTIVE_WORKFLOWS", "STARTED_TODAY", "COMPLETED_TODAY"} <= codes


def test_every_tile_drills_down_to_the_same_number(client):
    """Dashboard (aggregate) and grid (detail) agree on every tile."""
    for metric in client.get("/api/dashboard/daily").json()["metrics"]:
        assert count(client, **metric["drilldown"]) == metric["value"], metric["code"]


# ============================================================
# Security: the service login holds only document_portal_app
# ============================================================

DENIED = 1142   # ER_TABLEACCESS_DENIED_ERROR


@pytest.mark.parametrize("statement", [
    "INSERT INTO ReferenceData (DomainName, Code, DisplayName) VALUES ('X', 'X', 'X')",
    "DELETE FROM AuditLog",
    "UPDATE ScreenFieldMetadata SET FieldLabel = 'hacked'",
    "DROP TABLE Workflow",
])
def test_app_login_cannot_change_protected_data(app_conn, statement):
    cur = app_conn.cursor()
    with pytest.raises(mysql.connector.Error) as error:
        cur.execute(statement)
    app_conn.rollback()
    assert error.value.errno == DENIED, error.value.msg

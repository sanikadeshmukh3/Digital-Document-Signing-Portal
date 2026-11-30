"""Application service: the only thing the GUI talks to.

    GUI  ->  this service (HTTP/JSON)  ->  db.py  ->  MySQL

Run (WSL, project folder, venv active):
    uvicorn app.main:app --reload
Then open http://127.0.0.1:8000/docs
"""
from typing import Any, Optional
from urllib.parse import urlencode

import mysql.connector
from fastapi import Body, FastAPI, HTTPException, Query, Request

from app import db, grid

app = FastAPI(title="Document Signing Portal API", version="1.0.0")

# MySQL error numbers
SIGNAL_ERRNO = 1644                       # our SIGNAL SQLSTATE '45000'
CONNECTION_ERRNOS = {1045, 2003, 2005, 2013}


def run(fn, *args):
    """Call the data layer and turn MySQL errors into HTTP errors."""
    try:
        return fn(*args)
    except mysql.connector.Error as e:
        if e.errno == SIGNAL_ERRNO:
            # Business-rule message from a procedure, e.g. "Unknown screen: X"
            raise HTTPException(400, e.msg)
        if e.errno in CONNECTION_ERRNOS:
            raise HTTPException(503, "Database unavailable.")
        raise HTTPException(500, "Database error.")


def grid_request(builder, query_params):
    try:
        return builder(dict(query_params))
    except grid.GridRequestError as e:
        raise HTTPException(400, str(e))


# ============================================================
# Health
# ============================================================

@app.get("/api/health")
def health():
    run(db.query, "SELECT 1 AS ok", [])
    return {"status": "ok"}


# ============================================================
# Metadata
# ============================================================

# 1. Drop-down options for any indicator
@app.get("/api/indicators/{indicator_name}")
def get_indicator_values(indicator_name: str):
    rows = run(db.call_procedure, "sp_get_indicator_values", [indicator_name])
    return {
        "indicatorName": indicator_name,
        # The GUI shows `label` and submits `code`.
        "values": [
            {
                "code": r["IndicatorValue"],
                "label": r["DisplayName"],
                "description": r["Description"],
                "displayOrder": r["DisplayOrder"],
            }
            for r in rows
        ],
    }


# 2. Form definition for one screen
@app.get("/api/screens/{screen_code}")
def get_screen(screen_code: str):
    rows = run(db.call_procedure, "sp_get_screen_fields", [screen_code])
    return {
        "screenCode": screen_code,
        "title": rows[0]["ScreenTitle"] if rows else None,
        "fields": [
            {
                "fieldCode": r["FieldCode"],
                "label": r["FieldLabel"],
                "inputType": r["InputType"],
                "indicatorName": r["IndicatorName"],
                "required": bool(r["RequiredFlag"]),
                "readOnly": bool(r["ReadOnlyFlag"]),
                "minLength": r["MinLength"],
                "maxLength": r["MaxLength"],
                "helpText": r["HelpText"],
                "displayOrder": r["DisplayOrder"],
            }
            for r in rows
        ],
    }


# 3. Validate a submitted form against the screen's metadata
@app.post("/api/screens/{screen_code}/validate")
def validate_screen(screen_code: str, values: dict[str, Any] = Body(...)):
    fields = run(db.call_procedure, "sp_get_screen_fields", [screen_code])
    known = {f["FieldCode"] for f in fields}

    errors = {code: "Unknown field." for code in values if code not in known}

    # Every field on the screen is checked, including ones not sent,
    # so a missing required field is caught.
    for f in fields:
        code = f["FieldCode"]
        value = values.get(code)
        value = None if value is None else str(value)
        rows = run(
            db.query,
            "SELECT fn_validate_screen_field(%s, %s, %s) AS Error",
            [screen_code, code, value],
        )
        if rows and rows[0]["Error"]:
            errors[code] = rows[0]["Error"]

    return {"screenCode": screen_code, "valid": not errors, "errors": errors}


# 4. Actions this user may take on this workflow right now
@app.get("/api/workflows/{workflow_id}/actions")
def get_workflow_actions(workflow_id: int, userId: int = Query(..., ge=1)):
    rows = run(db.call_procedure, "sp_get_allowed_workflow_transitions",
               [workflow_id, userId])
    return {
        "workflowId": workflow_id,
        "userId": userId,
        "actions": [
            {
                "transitionCode": r["TransitionCode"],
                "currentStatusCode": r["CurrentStatusCode"],
                "targetStatusCode": r["TargetStatusCode"],
                "targetStatusLabel": r["TargetStatusDisplayName"],
                "authorizedRole": r["AuthorizedRole"],
                "requiresReason": bool(r["RequiresReasonFlag"]),
                "description": r["Description"],
            }
            for r in rows
        ],
    }


# ============================================================
# Operational grid
# ============================================================

# 5. One page of workflows (keyset paging)
@app.get("/api/workflows")
def list_workflows(
    request: Request,
    # Declared so they appear on /docs. The whitelist in grid.py is
    # what actually decides which parameters are allowed.
    limit: Optional[int] = Query(None, description="Page size, default 50, max 200"),
    cursor: Optional[str] = Query(None, description="nextCursor from the previous page"),
    sort: Optional[str] = Query(None, description="startDesc (default) or startAsc"),
    status: Optional[str] = None,
    purpose: Optional[str] = None,
    ownerId: Optional[int] = None,
    initiatorId: Optional[int] = None,
    title: Optional[str] = Query(None, description="Contains this text"),
    startFrom: Optional[str] = Query(None, description="e.g. 2026-11-01"),
    startTo: Optional[str] = Query(None, description="e.g. 2026-12-01"),
    dateField: Optional[str] = Query(None, description="Dashboard drill-down"),
    dateMode: Optional[str] = Query(None, description="TODAY or BEFORE_NOW"),
):
    q = grid_request(grid.build_page_query, request.query_params)
    rows = run(db.query, q.sql, q.params)

    has_more = len(rows) > q.limit
    rows = rows[:q.limit]
    next_cursor = (
        grid.encode_cursor(rows[-1]["StartDateTime"], rows[-1]["WorkflowID"])
        if has_more else None
    )
    return {
        "items": rows,
        "limit": q.limit,
        "sort": q.sort,
        "hasMore": has_more,
        "nextCursor": next_cursor,
    }


# 6. Total for the same filters (call when filters change, not per page)
@app.get("/api/workflows/count")
def count_workflows(
    request: Request,
    status: Optional[str] = None,
    purpose: Optional[str] = None,
    ownerId: Optional[int] = None,
    initiatorId: Optional[int] = None,
    title: Optional[str] = None,
    startFrom: Optional[str] = None,
    startTo: Optional[str] = None,
    dateField: Optional[str] = None,
    dateMode: Optional[str] = None,
):
    sql, params = grid_request(grid.build_count_query, request.query_params)
    rows = run(db.query, sql, params)
    return {"count": int(rows[0]["Total"])}


# ============================================================
# Dashboard
# ============================================================

# 7. Daily metrics; each tile carries the grid filters for drill-down
@app.get("/api/dashboard/daily")
def daily_dashboard():
    rows = run(
        db.query,
        "SELECT MetricCode, MetricLabel, MetricValue, DrilldownStatusCode,"
        " DrilldownDateField, DrilldownDateMode"
        " FROM vw_WorkflowDashboardMetrics",
        [],
    )
    metrics = []
    for r in rows:
        drilldown = {
            key: value
            for key, value in (
                ("status", r["DrilldownStatusCode"]),
                ("dateField", r["DrilldownDateField"]),
                ("dateMode", r["DrilldownDateMode"]),
            )
            if value
        }
        metrics.append({
            "code": r["MetricCode"],
            "label": r["MetricLabel"],
            "value": int(r["MetricValue"]),
            "drilldown": drilldown,
            "gridUrl": "/api/workflows?" + urlencode(drilldown),
        })
    return {"metrics": metrics}

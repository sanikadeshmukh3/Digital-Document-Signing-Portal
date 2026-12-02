"""Application service: the only thing the GUI talks to.

    GUI  ->  this service (HTTP/JSON)  ->  db.py  ->  MySQL

Run from the project root:
    uvicorn app.main:app --reload
Then open:
    http://127.0.0.1:8000/docs

Authentication is intentionally out of scope for this course project.
`userId` / `currentUserId` represents the simulated authenticated actor.
"""
import json
from datetime import datetime
from typing import Any, Optional
from urllib.parse import urlencode

import mysql.connector
from fastapi import Body, FastAPI, HTTPException, Query, Request, status
from pydantic import BaseModel, Field
from fastapi.middleware.cors import CORSMiddleware

from app import db, grid

app = FastAPI(title="Document Signing Portal API", version="1.1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "http://127.0.0.1:5173",
        "http://localhost:5173",
    ],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# MySQL error numbers
SIGNAL_ERRNO = 1644                       # our SIGNAL SQLSTATE '45000'
CONNECTION_ERRNOS = {1045, 2003, 2005, 2013}
CONFLICT_ERRNOS = {1062}
BAD_REQUEST_ERRNOS = {1048, 1265, 1406, 1452}


def run(fn, *args):
    """Call the data layer and map MySQL failures to HTTP semantics."""
    try:
        return fn(*args)
    except mysql.connector.Error as e:
        if e.errno == SIGNAL_ERRNO:
            raise HTTPException(status_code=400, detail=e.msg)
        if e.errno in CONFLICT_ERRNOS:
            raise HTTPException(status_code=409, detail="Request conflicts with existing data.")
        if e.errno in BAD_REQUEST_ERRNOS:
            raise HTTPException(status_code=400, detail="Request violates database validation.")
        if e.errno in CONNECTION_ERRNOS:
            raise HTTPException(status_code=503, detail="Database unavailable.")
        raise HTTPException(status_code=500, detail="Database error.")


def grid_request(builder, query_params):
    try:
        return builder(dict(query_params))
    except grid.GridRequestError as e:
        raise HTTPException(status_code=400, detail=str(e))

def validate_screen_values(screen_code: str, values: dict[str, Any]):
    """Validate a payload against active ScreenFieldMetadata."""
    fields = run(db.call_procedure, "sp_get_screen_fields", [screen_code])
    known = {f["FieldCode"] for f in fields}

    errors = {code: "Unknown field." for code in values if code not in known}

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

    return fields, errors

# --------------------------------------------
# Request Models
# --------------------------------------------

class WorkflowParticipantInput(BaseModel):
    userId: int = Field(ge=1)
    roleId: int = Field(ge=1)
    action: str = Field(min_length=1, max_length=50)
    required: bool = True


class WorkflowStepInput(BaseModel):
    sequenceNumber: int = Field(ge=1)
    stepType: str = Field(min_length=1, max_length=50)
    dueDate: Optional[datetime] = None
    participants: list[WorkflowParticipantInput] = Field(min_length=1)


class InitiateWorkflowRequest(BaseModel):
    ownerUserId: int = Field(ge=1)
    documentId: int = Field(ge=1)
    documentVersionId: int = Field(ge=1)
    workflowPurposeCode: str = Field(min_length=1, max_length=50)
    expirationDateTime: Optional[datetime] = None
    steps: list[WorkflowStepInput] = Field(min_length=1)


class CompleteAssignmentRequest(BaseModel):
    currentUserId: int = Field(ge=1)


class ApprovalRequest(BaseModel):
    currentUserId: int = Field(ge=1)
    decisionCode: str = Field(min_length=1, max_length=50)
    comments: Optional[str] = None
    rejectionReason: Optional[str] = Field(default=None, max_length=500)


class SignatureRequest(BaseModel):
    currentUserId: int = Field(ge=1)
    documentVersionId: int = Field(ge=1)
    signatureStatusCode: str = Field(min_length=1, max_length=50)
    signatureMethod: str = Field(min_length=1, max_length=100)
    signatureReference: str = Field(min_length=1, max_length=255)


class CancelWorkflowRequest(BaseModel):
    currentUserId: int = Field(ge=1)
    cancellationReason: str = Field(min_length=1, max_length=500)


class CreateDocumentVersionRequest(BaseModel):
    ownerUserId: int = Field(ge=1)
    versionNumber: int = Field(ge=1)
    effectiveInformation: Optional[str] = Field(default=None, max_length=255)


def _steps_json(steps: list[WorkflowStepInput]) -> str:
    """Translate HTTP camelCase into the stored procedure's JSON contract."""
    payload = []
    for step in steps:
        payload.append(
            {
                "sequence_number": step.sequenceNumber,
                "step_type": step.stepType,
                "due_date": (
                    step.dueDate.strftime("%Y-%m-%d %H:%M:%S")
                    if step.dueDate is not None
                    else None
                ),
                "participants": [
                    {
                        "user_id": p.userId,
                        "role_id": p.roleId,
                        "action": p.action,
                        "required": 1 if p.required else 0,
                    }
                    for p in step.participants
                ],
            }
        )
    return json.dumps(payload)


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
    _, errors = validate_screen_values(screen_code, values)
    return {"screenCode": screen_code, "valid": not errors, "errors": errors}


# 4. Actions this user may take on this workflow right now
@app.get("/api/workflows/{workflow_id}/actions")
def get_workflow_actions(workflow_id: int, userId: int = Query(..., ge=1)):
    rows = run(
        db.call_procedure,
        "sp_get_allowed_workflow_transitions",
        [workflow_id, userId],
    )

    return {
        "workflowId": workflow_id,
        "userId": userId,
        "actions": [
            {
                "transitionCode": r["TransitionCode"],
                # Newer metadata-aware procedure versions expose these fields.
                # .get() preserves compatibility if an older result shape is used.
                "label": r.get("ActionDisplayName") or r["TransitionCode"],
                "currentStatusCode": r["CurrentStatusCode"],
                "targetStatusCode": r["TargetStatusCode"],
                "targetStatusLabel": r["TargetStatusDisplayName"],
                "authorizedRole": r["AuthorizedRole"],
                "requiresReason": bool(r["RequiresReasonFlag"]),
                "reasonLabel": r.get("ReasonLabel"),
                "confirmationRequired": bool(r.get("ConfirmationRequiredFlag", False)),
                "displayOrder": r.get("DisplayOrder", 0),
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
    limit: Optional[int] = Query(None, description="Default 50; max 200"),
    cursor: Optional[str] = Query(None, description="nextCursor from previous page"),
    sort: Optional[str] = Query(None, description="startDesc or startAsc"),
    status: Optional[str] = None,
    purpose: Optional[str] = None,
    ownerId: Optional[int] = None,
    initiatorId: Optional[int] = None,
    title: Optional[str] = Query(None, description="Contains this literal text"),
    startFrom: Optional[str] = Query(None, description="e.g. 2026-11-01"),
    startTo: Optional[str] = Query(None, description="exclusive upper bound"),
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

@app.get("/api/workflows/{workflow_id}/detail")
def workflow_detail(workflow_id: int):
    rows = run(
        db.query,
        """
        SELECT
            WorkflowID,
            DocumentID,
            Title,
            DocumentVersionID,
            VersionNumber,
            WorkflowStatus,
            InitiatorUserID,
            StartDateTime,
            CompletionDateTime,
            CancellationDateTime,
            CancellationReason,
            ExpirationDateTime,
            WorkflowStepID,
            SequenceNumber,
            StepType,
            StepStatus,
            RequiredPolicy,
            StepActivationDateTime,
            StepCompletionDateTime,
            StepDueDateTime,
            WorkflowParticipantID,
            UserID,
            ParticipantName,
            RoleName,
            AssignedAction,
            AssignmentStatus,
            RequiredFlag,
            ParticipantActivationDateTime,
            ParticipantCompletionDateTime,
            ApprovalID,
            ApprovalDecision,
            DecisionDateTime,
            ApprovalComments,
            RejectionReason,
            SignatureID,
            SigningDateTime,
            SignatureStatus,
            SignatureMethod,
            SignatureReference,
            RequiredPolicyName,
            SignatureMethodName
        FROM vw_WorkflowDetail
        WHERE WorkflowID = %s
        ORDER BY SequenceNumber, WorkflowParticipantID
        """,
        [workflow_id],
    )
    if not rows:
        raise HTTPException(status_code=404, detail="Workflow not found.")
    return {"workflowId": workflow_id, "rows": rows}


# ============================================================
# Protected workflow writes
# ============================================================

@app.post("/api/workflows", status_code=status.HTTP_201_CREATED)
def initiate_workflow(body: InitiateWorkflowRequest):
    rows = run(
        db.call_procedure,
        "sp_initiate_workflow",
        [
            body.ownerUserId,
            body.documentId,
            body.documentVersionId,
            body.workflowPurposeCode,
            body.expirationDateTime,
            _steps_json(body.steps),
        ],
    )
    workflow_id = rows[0]["WorkflowID"] if rows else None
    return {"created": True, "workflowId": workflow_id}


@app.post("/api/assignments/{workflow_participant_id}/complete")
def complete_review_acknowledgement(
    workflow_participant_id: int,
    body: CompleteAssignmentRequest,
):
    run(
        db.call_procedure,
        "sp_complete_review_acknowledgement",
        [workflow_participant_id, body.currentUserId],
    )
    return {
        "completed": True,
        "workflowParticipantId": workflow_participant_id,
    }


@app.post("/api/assignments/{workflow_participant_id}/approval")
def record_approval(
    workflow_participant_id: int,
    body: ApprovalRequest,
):
    run(
        db.call_procedure,
        "sp_record_approval_decision",
        [
            workflow_participant_id,
            body.currentUserId,
            body.decisionCode,
            body.comments,
            body.rejectionReason,
        ],
    )
    return {
        "recorded": True,
        "workflowParticipantId": workflow_participant_id,
        "decisionCode": body.decisionCode,
    }


@app.post("/api/assignments/{workflow_participant_id}/signature")
def record_signature(
    workflow_participant_id: int,
    body: SignatureRequest,
):
    # This is the screen currently confirmed in the metadata seed/validation.
    _, errors = validate_screen_values(
        "RECORD_SIGNATURE",
        {
            "signatureMethod": body.signatureMethod,
            "signatureReference": body.signatureReference,
        },
    )
    if errors:
        raise HTTPException(status_code=400, detail={"fieldErrors": errors})

    run(
        db.call_procedure,
        "sp_record_signature",
        [
            workflow_participant_id,
            body.currentUserId,
            body.documentVersionId,
            body.signatureStatusCode,
            body.signatureMethod,
            body.signatureReference,
        ],
    )
    return {
        "recorded": True,
        "workflowParticipantId": workflow_participant_id,
        "documentVersionId": body.documentVersionId,
    }


@app.post("/api/workflows/{workflow_id}/cancel")
def cancel_workflow(workflow_id: int, body: CancelWorkflowRequest):
    run(
        db.call_procedure,
        "sp_cancel_workflow",
        [workflow_id, body.currentUserId, body.cancellationReason],
    )
    return {"cancelled": True, "workflowId": workflow_id}


@app.post(
    "/api/documents/{document_id}/versions",
    status_code=status.HTTP_201_CREATED,
)
def create_document_version(
    document_id: int,
    body: CreateDocumentVersionRequest,
):
    rows = run(
        db.call_procedure,
        "sp_create_document_version",
        [
            body.ownerUserId,
            document_id,
            body.versionNumber,
            body.effectiveInformation,
        ],
    )
    result = rows[0] if rows else {}
    return {
        "created": True,
        "documentId": result.get("DocumentID", document_id),
        "documentVersionId": result.get("DocumentVersionID"),
        "versionNumber": result.get("VersionNumber", body.versionNumber),
        "versionStatus": result.get("VersionStatus"),
    }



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

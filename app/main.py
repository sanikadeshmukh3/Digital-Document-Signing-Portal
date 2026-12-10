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

from app import audit, db, grid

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
    # Executing a signature always records SIGNED; the GUI does not
    # need to know the code.
    signatureStatusCode: str = Field(default="SIGNED", min_length=1, max_length=50)
    signatureMethod: str = Field(min_length=1, max_length=100)
    signatureReference: str = Field(min_length=1, max_length=255)


class CancelWorkflowRequest(BaseModel):
    currentUserId: int = Field(ge=1)
    cancellationReason: str = Field(min_length=1, max_length=500)


class WorkflowActionRequest(BaseModel):
    currentUserId: int = Field(ge=1)
    reason: Optional[str] = Field(default=None, max_length=500)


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
#
# Which transition codes this service can execute. The DATABASE decides
# whether an action is allowed and how it is presented (label, reason,
# confirmation, order); the service only knows which protected
# procedure carries out each one. Transitions without a handler are
# still returned (executable = false) so the GUI can show them.
WORKFLOW_ACTION_HANDLERS = {"CANCEL_WORKFLOW", "REJECT_WORKFLOW"}


def _allowed_actions(workflow_id: int, user_id: int) -> list[dict]:
    rows = run(
        db.call_procedure,
        "sp_get_allowed_workflow_transitions",
        [workflow_id, user_id],
    )

    # The procedure returns one row per authorizing role; the GUI needs
    # one button per transition.
    actions: dict[str, dict] = {}
    for r in rows:
        code = r["TransitionCode"]
        if code in actions:
            actions[code]["authorizedRoles"].append(r["AuthorizedRole"])
            continue
        actions[code] = {
            "transitionCode": code,
            "label": r.get("ActionDisplayName") or code,
            "currentStatusCode": r["CurrentStatusCode"],
            "targetStatusCode": r["TargetStatusCode"],
            "targetStatusLabel": r["TargetStatusDisplayName"],
            "authorizedRole": r["AuthorizedRole"],
            "authorizedRoles": [r["AuthorizedRole"]],
            "requiresReason": bool(r["RequiresReasonFlag"]),
            "reasonLabel": r.get("ReasonLabel"),
            "confirmationRequired": bool(r.get("ConfirmationRequiredFlag", False)),
            "displayOrder": r.get("DisplayOrder", 0),
            "description": r["Description"],
            "executable": code in WORKFLOW_ACTION_HANDLERS,
        }
    return sorted(
        actions.values(),
        key=lambda a: (a["displayOrder"] or 0, a["transitionCode"]),
    )


@app.get("/api/workflows/{workflow_id}/actions")
def get_workflow_actions(workflow_id: int, userId: int = Query(..., ge=1)):
    return {
        "workflowId": workflow_id,
        "userId": userId,
        "actions": _allowed_actions(workflow_id, userId),
    }


# 4b. Execute one of those actions
@app.post("/api/workflows/{workflow_id}/actions/{transition_code}")
def execute_workflow_action(
    workflow_id: int,
    transition_code: str,
    body: WorkflowActionRequest,
):
    # Re-check against the same metadata the GUI rendered from, so a
    # client cannot run an action that was never offered to this user.
    actions = {
        a["transitionCode"]: a
        for a in _allowed_actions(workflow_id, body.currentUserId)
    }
    action = actions.get(transition_code)
    if action is None:
        raise HTTPException(
            status_code=403,
            detail=f"{transition_code} is not available to this user for this workflow.",
        )
    if not action["executable"]:
        raise HTTPException(
            status_code=400,
            detail=f"{action['label']} is not available through the application service.",
        )

    reason = (body.reason or "").strip() or None
    if action["requiresReason"] and reason is None:
        label = action["reasonLabel"] or "Reason"
        raise HTTPException(
            status_code=400,
            detail={"fieldErrors": {"reason": f"{label} is required."}},
        )

    if transition_code == "CANCEL_WORKFLOW":
        run(
            db.call_procedure,
            "sp_cancel_workflow",
            [workflow_id, body.currentUserId, reason],
            body.currentUserId,
        )
    elif transition_code == "REJECT_WORKFLOW":
        # Rejecting the workflow = recording a REJECTED decision on this
        # user's active approval assignment; the approval procedure
        # performs the governed transition.
        assignment = _active_assignment(workflow_id, body.currentUserId, "APPROVAL")
        if assignment is None:
            raise HTTPException(
                status_code=409,
                detail="No active approval assignment found for this user.",
            )
        run(
            db.call_procedure,
            "sp_record_approval_decision",
            [
                assignment["WorkflowParticipantID"],
                body.currentUserId,
                "REJECTED",
                None,
                reason,
            ],
            body.currentUserId,
        )

    return {
        "executed": True,
        "workflowId": workflow_id,
        "transitionCode": transition_code,
        "targetStatusCode": action["targetStatusCode"],
    }


# 4c. This user's open assignments on one workflow
#
# Which metadata screen collects the input for each assigned action.
# Actions not listed here (REVIEW, ACKNOWLEDGEMENT) need no input and
# are completed with a single confirmation.
ASSIGNMENT_SCREENS = {
    "APPROVAL": "RECORD_APPROVAL",
    "SIGNATURE": "RECORD_SIGNATURE",
}

_ASSIGNMENTS_SQL = """
    SELECT
        oa.WorkflowParticipantID,
        oa.WorkflowID,
        oa.WorkflowStepID,
        oa.SequenceNumber,
        oa.AssignedAction,
        oa.AssignedActionName,
        oa.AssignmentStatus,
        oa.WorkflowStatus,
        oa.RequiredFlag,
        oa.DueDateTime,
        w.DocumentVersionID
    FROM vw_OutstandingActions oa
    JOIN Workflow w
        ON w.WorkflowID = oa.WorkflowID
    WHERE oa.WorkflowID = %s
      AND oa.UserID = %s
    ORDER BY oa.SequenceNumber, oa.WorkflowParticipantID
"""


def _active_assignment(workflow_id: int, user_id: int, action_code: str):
    rows = run(db.query, _ASSIGNMENTS_SQL, [workflow_id, user_id])
    for r in rows:
        if r["AssignedAction"] == action_code and r["AssignmentStatus"] == "ACTIVE":
            return r
    return None


@app.get("/api/workflows/{workflow_id}/assignments")
def get_workflow_assignments(workflow_id: int, userId: int = Query(..., ge=1)):
    rows = run(db.query, _ASSIGNMENTS_SQL, [workflow_id, userId])
    return {
        "workflowId": workflow_id,
        "userId": userId,
        "assignments": [
            {
                "workflowParticipantId": r["WorkflowParticipantID"],
                "workflowStepId": r["WorkflowStepID"],
                "sequenceNumber": r["SequenceNumber"],
                "assignedAction": r["AssignedAction"],
                "assignedActionLabel": r["AssignedActionName"],
                "assignmentStatus": r["AssignmentStatus"],
                "required": bool(r["RequiredFlag"]),
                "dueDateTime": r["DueDateTime"],
                "documentVersionId": r["DocumentVersionID"],
                # Only an ACTIVE assignment on an ACTIVE workflow can be
                # worked; PENDING ones wait for their step.
                "actionable": (
                    r["AssignmentStatus"] == "ACTIVE"
                    and r["WorkflowStatus"] == "ACTIVE"
                ),
                "screenCode": ASSIGNMENT_SCREENS.get(r["AssignedAction"]),
            }
            for r in rows
        ],
    }


# 4d. The simulated signed-in user (authentication is out of scope)
@app.get("/api/users/{user_id}")
def get_user(user_id: int):
    rows = run(
        db.query,
        """
        SELECT
            u.UserID,
            CONCAT(u.FirstName, ' ', u.LastName) AS FullName,
            acct.Code AS AccountStatus,
            GROUP_CONCAT(r.RoleName ORDER BY r.RoleName SEPARATOR '|') AS Roles
        FROM `User` u
        JOIN ReferenceData acct
            ON acct.ReferenceDataID = u.AccountStatusID
        LEFT JOIN UserRole ur
            ON ur.UserID = u.UserID
        LEFT JOIN Role r
            ON r.RoleID = ur.RoleID
           AND r.ActiveStatus = TRUE
        WHERE u.UserID = %s
        GROUP BY u.UserID, u.FirstName, u.LastName, acct.Code
        """,
        [user_id],
    )
    if not rows:
        raise HTTPException(status_code=404, detail="User not found.")
    r = rows[0]
    return {
        "userId": r["UserID"],
        "name": r["FullName"],
        "accountStatus": r["AccountStatus"],
        "roles": r["Roles"].split("|") if r["Roles"] else [],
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

    # The document owner is not a step participant, so vw_WorkflowDetail
    # does not carry them; vw_WorkflowGrid does.
    owner_rows = run(
        db.query,
        "SELECT OwnerUserID, OwnerName FROM vw_WorkflowGrid WHERE WorkflowID = %s",
        [workflow_id],
    )
    owner = (
        {"userId": owner_rows[0]["OwnerUserID"], "name": owner_rows[0]["OwnerName"]}
        if owner_rows else None
    )
    return {"workflowId": workflow_id, "owner": owner, "rows": rows}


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
        body.ownerUserId,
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
        body.currentUserId,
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
    # Same metadata the RECORD_APPROVAL form was rendered from.
    _, errors = validate_screen_values(
        "RECORD_APPROVAL",
        {
            "decision": body.decisionCode,
            "comments": body.comments,
            "rejectionReason": body.rejectionReason,
        },
    )
    if errors:
        raise HTTPException(status_code=400, detail={"fieldErrors": errors})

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
        body.currentUserId,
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
        body.currentUserId,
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
        body.currentUserId,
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
        body.ownerUserId,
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


# ============================================================
# Audit trail (docs/Audit_Trail_Design.md)
# ============================================================

# 8. Audit grid: one row per attribute change, across all history tables
@app.get("/api/audit")
def list_audit_changes(
    request: Request,
    # Declared so they appear on /docs. The whitelist in audit.py is
    # what actually decides which parameters are allowed.
    limit: Optional[int] = Query(None, description="Default 50; max 200"),
    cursor: Optional[str] = Query(None, description="nextCursor from previous page"),
    sort: Optional[str] = Query(None, description="newest (default) or oldest"),
    entity: Optional[str] = Query(None, description="DOCUMENT, DOCUMENT_VERSION, WORKFLOW, WORKFLOW_STEP, WORKFLOW_PARTICIPANT"),
    entityId: Optional[int] = Query(None, description="ID of the changed record"),
    workflowId: Optional[int] = Query(None, description="A workflow and its steps/participants"),
    documentId: Optional[int] = Query(None, description="A document and its versions/workflows"),
    changedBy: Optional[int] = Query(None, description="Portal user ID"),
    from_: Optional[str] = Query(None, alias="from", description="e.g. 2026-11-01"),
    to: Optional[str] = Query(None, description="exclusive upper bound"),
):
    q = grid_request(audit.build_page_query, request.query_params)
    rows = run(db.query, q.sql, q.params)

    has_more = len(rows) > q.limit
    rows = rows[:q.limit]
    return {
        "items": rows,
        "limit": q.limit,
        "sort": q.sort,
        "hasMore": has_more,
        "nextCursor": audit.encode_cursor(rows[-1]) if has_more else None,
    }


# 9. Snapshot: the full record as it was at one moment (as-of query)
@app.get("/api/audit/{entity}/{entity_id}/as-of")
def audit_as_of(
    entity: str,
    entity_id: int,
    at: str = Query(..., description="e.g. 2026-11-03T23:59:00"),
):
    try:
        sql, params = audit.build_as_of_query(entity, entity_id, at)
    except grid.GridRequestError as e:
        raise HTTPException(status_code=400, detail=str(e))
    rows = run(db.query, sql, params)
    return {
        "entity": entity.upper(),
        "entityId": entity_id,
        "at": at,
        # None = the record did not exist at that moment (or was deleted).
        "snapshot": rows[0] if rows else None,
    }

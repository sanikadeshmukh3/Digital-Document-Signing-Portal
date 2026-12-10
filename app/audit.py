"""Audit trail: query building for vw_AuditGrid and the history tables.

Same rules as grid.py:
  - only whitelisted filter names reach the SQL
  - every value is a bound parameter (%s)
  - page size is capped; paging is keyset (cursor), never OFFSET
  - table and column names come from constants here, never the client

Design: docs/Audit_Trail_Design.md
No database access here, so everything can be unit tested without MySQL.
"""
import base64
import binascii
import json
from dataclasses import dataclass
from datetime import datetime

from app.grid import GridRequestError, clamp_limit

AUDIT_VIEW = "vw_AuditGrid"

AUDIT_COLUMNS = (
    "EventDateTime",
    "EntityName",
    "EntityID",
    "WorkflowID",
    "DocumentID",
    "HistoryID",
    "AttributeName",
    "OldValue",
    "NewValue",
    "ChangeType",
    "ChangedByUserID",
    "ChangedByName",
    "ChangedByDbLogin",
)

# Entity code (as in vw_AuditGrid.EntityName) -> history table, key column,
# and the mirrored columns returned by the as-of snapshot.
ENTITIES = {
    "DOCUMENT": ("DocumentHistory", "DocumentID", (
        "DocumentID", "Title", "BusinessDescription", "OwnerUserID",
        "ClassificationID", "LifecycleStatusID", "CreatedDateTime",
        "UpdatedDateTime")),
    "DOCUMENT_VERSION": ("DocumentVersionHistory", "DocumentVersionID", (
        "DocumentVersionID", "DocumentID", "VersionNumber",
        "EffectiveInformation", "CreatedDateTime", "CreatedByUserID",
        "CurrentVersionStatusID", "LockedDateTime")),
    "WORKFLOW": ("WorkflowHistory", "WorkflowID", (
        "WorkflowID", "DocumentID", "DocumentVersionID", "InitiatorUserID",
        "WorkflowPurposeTypeID", "WorkflowStatusID", "StartDateTime",
        "CompletionDateTime", "CancellationDateTime", "CancellationReason",
        "ExpirationDateTime")),
    "WORKFLOW_STEP": ("WorkflowStepHistory", "WorkflowStepID", (
        "WorkflowStepID", "WorkflowID", "SequenceNumber", "StepTypeID",
        "RequiredPolicy", "StepStatusID", "ActivationDateTime",
        "CompletionDateTime", "DueDateTime")),
    "WORKFLOW_PARTICIPANT": ("WorkflowParticipantHistory", "WorkflowParticipantID", (
        "WorkflowParticipantID", "WorkflowStepID", "UserID", "RoleID",
        "AssignedActionID", "AssignmentStatusID", "RequiredFlag",
        "ActivationDateTime", "CompletionDateTime", "DueDateTime")),
}

# Temporal metadata returned with every snapshot.
HISTORY_META = ("HistoryID", "ValidFrom", "ValidTo", "ChangeType",
                "ChangedByUserID", "ChangedByDbLogin")

# Public filter name -> (view column, operator, value type).
# Nothing outside this dict can reach the WHERE clause.
FILTERS = {
    "entity": ("EntityName", "=", "entity"),
    "entityId": ("EntityID", "=", int),
    "workflowId": ("WorkflowID", "=", int),
    "documentId": ("DocumentID", "=", int),
    "changedBy": ("ChangedByUserID", "=", int),
    "from": ("EventDateTime", ">=", datetime),
    "to": ("EventDateTime", "<", datetime),
}

# newest = audit search (latest first); oldest = record timeline.
SORTS = {"newest": "DESC", "oldest": "ASC"}
DEFAULT_SORT = "newest"

# Unique row order: a version can change several attributes, and
# HistoryID is only unique within one history table.
ORDER_KEY = ("EventDateTime", "EntityName", "HistoryID", "AttributeName")

CONTROL_PARAMS = {"limit", "cursor", "sort"}


@dataclass
class AuditQuery:
    sql: str
    params: list
    limit: int
    sort: str


# ------------------------------------------------------------
# Cursor = ORDER_KEY values of the last row on the previous page
# ------------------------------------------------------------

def encode_cursor(row):
    payload = [
        row["EventDateTime"].isoformat(),
        row["EntityName"],
        int(row["HistoryID"]),
        row["AttributeName"],
    ]
    raw = json.dumps(payload, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def decode_cursor(cursor):
    try:
        padded = cursor + "=" * (-len(cursor) % 4)
        event_time, entity, history_id, attribute = json.loads(
            base64.urlsafe_b64decode(padded.encode()))
        return [datetime.fromisoformat(event_time), str(entity),
                int(history_id), str(attribute)]
    except (binascii.Error, json.JSONDecodeError, ValueError, TypeError,
            UnicodeDecodeError):
        raise GridRequestError("cursor is not valid.")


# ------------------------------------------------------------
# Filters
# ------------------------------------------------------------

def parse_entity(raw):
    entity = str(raw).upper()
    if entity not in ENTITIES:
        raise GridRequestError(
            "entity must be one of: " + ", ".join(ENTITIES) + ".")
    return entity


def parse_datetime(name, raw):
    try:
        return datetime.fromisoformat(raw)
    except (TypeError, ValueError):
        raise GridRequestError(f"{name} must be a date like 2026-11-30 or 2026-11-30T14:05.")


def _convert(name, raw, kind):
    if kind == "entity":
        return parse_entity(raw)
    if kind is int:
        try:
            return int(raw)
        except (TypeError, ValueError):
            raise GridRequestError(f"{name} must be a whole number.")
    return parse_datetime(name, raw)


def build_where(query_params):
    unknown = sorted(set(query_params) - set(FILTERS) - CONTROL_PARAMS)
    if unknown:
        raise GridRequestError(
            "Unknown filter(s): " + ", ".join(unknown)
            + ". Allowed: " + ", ".join(sorted(FILTERS)) + "."
        )

    clauses, params = [], []
    for name, (column, operator, kind) in FILTERS.items():
        raw = query_params.get(name)
        if raw in (None, ""):
            continue
        clauses.append(f"{column} {operator} %s")
        params.append(_convert(name, raw, kind))
    return clauses, params


# ------------------------------------------------------------
# Queries
# ------------------------------------------------------------

def build_page_query(query_params):
    """One page of audit-grid rows: filters + cursor + fixed order + LIMIT n+1."""
    clauses, params = build_where(query_params)

    sort = query_params.get("sort") or DEFAULT_SORT
    if sort not in SORTS:
        raise GridRequestError("sort must be one of: " + ", ".join(SORTS) + ".")
    direction = SORTS[sort]

    limit = clamp_limit(query_params.get("limit"))

    cursor = query_params.get("cursor")
    if cursor:
        # Row comparison: "after the cursor" in the sort direction.
        op = "<" if direction == "DESC" else ">"
        clauses.append(f"({', '.join(ORDER_KEY)}) {op} (%s, %s, %s, %s)")
        params.extend(decode_cursor(cursor))

    where_sql = " WHERE " + " AND ".join(clauses) if clauses else ""
    order_sql = ", ".join(f"{c} {direction}" for c in ORDER_KEY)

    sql = (
        f"SELECT {', '.join(AUDIT_COLUMNS)} FROM {AUDIT_VIEW}"
        f"{where_sql} ORDER BY {order_sql} LIMIT %s"
    )
    params.append(limit + 1)
    return AuditQuery(sql=sql, params=params, limit=limit, sort=sort)


def build_as_of_query(entity, entity_id, at):
    """The full snapshot of one record as it was at moment `at`.

    valid_from <= at < valid_to (or still current). A DELETE tombstone
    has ValidFrom = ValidTo, so it never matches: after a delete there
    is no snapshot, which is correct.
    """
    entity = parse_entity(entity)
    at = parse_datetime("at", at) if isinstance(at, str) else at
    table, key, columns = ENTITIES[entity]
    sql = (
        f"SELECT {', '.join(columns + HISTORY_META)} FROM {table}"
        f" WHERE {key} = %s AND ValidFrom <= %s"
        " AND (ValidTo IS NULL OR ValidTo > %s)"
        " ORDER BY HistoryID DESC LIMIT 1"
    )
    return sql, [int(entity_id), at, at]

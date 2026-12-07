"""Workflow grid: filter whitelist, page limits, keyset cursor, SQL.

The service (not the GUI) owns SQL construction:
  - only whitelisted filter names reach the SQL, mapped to real columns
  - every value is a bound parameter (%s)
  - page size is capped
  - sort order comes from a whitelist
  - paging is keyset (cursor), never OFFSET

These are plain functions with no database access, so they can be
unit tested without MySQL.
"""
import base64
import binascii
import json
from dataclasses import dataclass
from datetime import datetime

GRID_VIEW = "vw_WorkflowGrid"

DEFAULT_LIMIT = 50
MAX_LIMIT = 200

# Columns returned to the GUI (no SELECT *).
GRID_COLUMNS = (
    "WorkflowID",
    "DocumentID",
    "DocumentTitle",
    "OwnerUserID",
    "OwnerName",
    "InitiatorUserID",
    "InitiatorName",
    "WorkflowPurposeCode",
    "WorkflowPurposeName",
    "WorkflowStatusCode",
    "WorkflowStatusName",
    "StartDateTime",
    "ExpirationDateTime",
    "CompletionDateTime",
    "CancellationDateTime",
)

# Coded filters: the client sends a code (e.g. 'ACTIVE'); the service
# filters on the indexed ID column, resolving the code with an
# uncorrelated subquery that MySQL evaluates once.
#
# Why not "WorkflowStatusCode = %s"? That column comes from the joined
# ReferenceData row, so MySQL cannot use the Workflow index on
# (WorkflowStatusID, StartDateTime, WorkflowID): it reads every
# workflow and sorts them. Measured in
# docs/demo_evidence/performance/ (Phase 7).
CODED = "CODE"

# Public filter name -> (view column, operator, value type or, for
# CODED filters, the ReferenceData domain).
# Nothing outside this dict can reach the WHERE clause.
FILTERS = {
    "status": ("WorkflowStatusID", CODED, "WORKFLOW_STATUS"),
    "purpose": ("WorkflowPurposeTypeID", CODED, "WORKFLOW_PURPOSE_TYPE"),
    "ownerId": ("OwnerUserID", "=", int),
    "initiatorId": ("InitiatorUserID", "=", int),
    "title": ("DocumentTitle", "LIKE", str),
    "startFrom": ("StartDateTime", ">=", datetime),
    "startTo": ("StartDateTime", "<", datetime),
}

# Dashboard drill-down (vw_WorkflowDashboardMetrics gives these).
DATE_FIELDS = {"StartDateTime", "CompletionDateTime", "ExpirationDateTime"}
DATE_MODES = {
    "TODAY": "{col} >= CURRENT_DATE AND {col} < CURRENT_DATE + INTERVAL 1 DAY",
    "BEFORE_NOW": "{col} < CURRENT_TIMESTAMP",
}

# Sort whitelist: public name -> SQL direction.
SORTS = {"startDesc": "DESC", "startAsc": "ASC"}
DEFAULT_SORT = "startDesc"

CONTROL_PARAMS = {"limit", "cursor", "sort", "dateField", "dateMode"}


class GridRequestError(ValueError):
    """Bad grid request from the client (becomes HTTP 400)."""


@dataclass
class GridQuery:
    sql: str
    params: list
    limit: int
    sort: str


# ------------------------------------------------------------
# Limits
# ------------------------------------------------------------

def clamp_limit(raw):
    """Default 50, never more than 200, never less than 1."""
    if raw in (None, ""):
        return DEFAULT_LIMIT
    try:
        value = int(raw)
    except (TypeError, ValueError):
        raise GridRequestError("limit must be a whole number.")
    return max(1, min(value, MAX_LIMIT))


# ------------------------------------------------------------
# Cursor = position of the last row on the previous page
# ------------------------------------------------------------

def encode_cursor(start_datetime, workflow_id):
    payload = {
        "s": start_datetime.isoformat() if start_datetime is not None else None,
        "id": int(workflow_id),
    }
    raw = json.dumps(payload, separators=(",", ":")).encode()
    return base64.urlsafe_b64encode(raw).decode().rstrip("=")


def decode_cursor(cursor):
    try:
        padded = cursor + "=" * (-len(cursor) % 4)
        payload = json.loads(base64.urlsafe_b64decode(padded.encode()))
        start = payload["s"]
        start = datetime.fromisoformat(start) if start is not None else None
        workflow_id = int(payload["id"])
    except (binascii.Error, json.JSONDecodeError, ValueError, KeyError, TypeError, UnicodeDecodeError):
        raise GridRequestError("cursor is not valid.")
    return start, workflow_id


def keyset_clause(direction, cursor):
    """WHERE fragment for 'rows after the cursor' in the grid order.

    StartDateTime is NULL for workflows that have not started. MySQL
    sorts NULL lowest: last in DESC order, first in ASC order. The
    clauses below follow that so no row is skipped or repeated.
    """
    start, workflow_id = decode_cursor(cursor)

    if direction == "DESC":
        if start is None:
            return "(StartDateTime IS NULL AND WorkflowID < %s)", [workflow_id]
        return (
            "(StartDateTime < %s"
            " OR (StartDateTime = %s AND WorkflowID < %s)"
            " OR StartDateTime IS NULL)",
            [start, start, workflow_id],
        )

    if start is None:
        return (
            "((StartDateTime IS NULL AND WorkflowID > %s)"
            " OR StartDateTime IS NOT NULL)",
            [workflow_id],
        )
    return (
        "(StartDateTime > %s OR (StartDateTime = %s AND WorkflowID > %s))",
        [start, start, workflow_id],
    )


# ------------------------------------------------------------
# Filters
# ------------------------------------------------------------

def _escape_like(value):
    return value.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")


def _convert(name, raw, kind):
    if kind is int:
        try:
            return int(raw)
        except (TypeError, ValueError):
            raise GridRequestError(f"{name} must be a whole number.")
    if kind is datetime:
        try:
            return datetime.fromisoformat(raw)
        except (TypeError, ValueError):
            raise GridRequestError(f"{name} must be a date like 2026-11-30.")
    return raw


def build_where(query_params):
    """Turn request parameters into (where_sql, params).

    Rejects any parameter that is not a whitelisted filter or a
    known control parameter.
    """
    unknown = sorted(set(query_params) - set(FILTERS) - CONTROL_PARAMS)
    if unknown:
        raise GridRequestError(
            "Unknown filter(s): " + ", ".join(unknown)
            + ". Allowed: " + ", ".join(sorted(FILTERS)) + "."
        )

    clauses = []
    params = []

    for name, (column, operator, kind) in FILTERS.items():
        raw = query_params.get(name)
        if raw in (None, ""):
            continue
        if operator == CODED:
            # `kind` is the domain constant from FILTERS, never client
            # input; the code itself is bound. An unknown code makes the
            # subquery NULL, so no rows match (same as before).
            clauses.append(
                f"{column} = (SELECT ReferenceDataID FROM ReferenceData"
                f" WHERE DomainName = '{kind}' AND Code = %s)"
            )
            params.append(str(raw))
            continue
        value = _convert(name, raw, kind)
        if operator == "LIKE":
            # ESCAPE is explicit so literal %, _, and \ remain literal even
            # if SQL mode differs between environments.
            clauses.append(f"{column} LIKE %s ESCAPE '\\\\'")
            params.append(f"%{_escape_like(value)}%")
        else:
            clauses.append(f"{column} {operator} %s")
            params.append(value)

    date_field = query_params.get("dateField")
    date_mode = query_params.get("dateMode")
    if bool(date_field) != bool(date_mode):
        raise GridRequestError("dateField and dateMode must be supplied together.")

    if date_field:
        if date_field not in DATE_FIELDS:
            raise GridRequestError(
                "dateField must be one of: " + ", ".join(sorted(DATE_FIELDS)) + "."
            )
        if date_mode not in DATE_MODES:
            raise GridRequestError(
                "dateMode must be one of: " + ", ".join(sorted(DATE_MODES)) + "."
            )
        clauses.append("(" + DATE_MODES[date_mode].format(col=date_field) + ")")

    return clauses, params


# ------------------------------------------------------------
# Full queries
# ------------------------------------------------------------

def build_page_query(query_params):
    """One page of rows: filters + cursor + fixed order + LIMIT n+1."""
    clauses, params = build_where(query_params)

    sort = query_params.get("sort") or DEFAULT_SORT
    if sort not in SORTS:
        raise GridRequestError("sort must be one of: " + ", ".join(SORTS) + ".")
    direction = SORTS[sort]

    limit = clamp_limit(query_params.get("limit"))

    cursor = query_params.get("cursor")
    if cursor:
        keyset_sql, keyset_params = keyset_clause(direction, cursor)
        clauses.append(keyset_sql)
        params.extend(keyset_params)

    where_sql = " WHERE " + " AND ".join(clauses) if clauses else ""

    sql = (
        f"SELECT {', '.join(GRID_COLUMNS)} FROM {GRID_VIEW}"
        f"{where_sql}"
        f" ORDER BY StartDateTime {direction}, WorkflowID {direction}"
        " LIMIT %s"
    )
    # One extra row tells us whether another page exists.
    params.append(limit + 1)

    return GridQuery(sql=sql, params=params, limit=limit, sort=sort)


def build_count_query(query_params):
    """COUNT(*) for the same filters (no cursor, no limit)."""
    filters_only = {k: v for k, v in query_params.items()
                    if k not in ("limit", "cursor", "sort")}
    clauses, params = build_where(filters_only)
    where_sql = " WHERE " + " AND ".join(clauses) if clauses else ""
    return f"SELECT COUNT(*) AS Total FROM {GRID_VIEW}{where_sql}", params

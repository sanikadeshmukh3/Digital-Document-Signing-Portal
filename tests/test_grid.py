"""Unit tests for app/grid.py - no database needed.

Prove the service, not the client, controls the SQL:
whitelisted filters, bound values, capped pages, safe cursors.
"""
from datetime import datetime

import pytest

from app import grid
from app.grid import GridRequestError


# ------------------------------------------------------------
# Page limits
# ------------------------------------------------------------

def test_default_limit_is_50():
    assert grid.clamp_limit(None) == 50


def test_limit_is_capped_at_200():
    assert grid.clamp_limit("5000") == 200


def test_limit_has_a_floor_of_1():
    assert grid.clamp_limit("0") == 1


def test_non_numeric_limit_is_rejected():
    with pytest.raises(GridRequestError):
        grid.clamp_limit("lots")


def test_query_fetches_one_extra_row():
    q = grid.build_page_query({"limit": "50"})
    assert q.limit == 50
    assert q.params[-1] == 51


# ------------------------------------------------------------
# Filter whitelist and bound parameters
# ------------------------------------------------------------

def test_unknown_filter_is_rejected():
    with pytest.raises(GridRequestError, match="Unknown filter"):
        grid.build_where({"colour": "red"})


def test_client_cannot_name_a_column():
    with pytest.raises(GridRequestError):
        grid.build_where({"WorkflowStatusCode": "ACTIVE"})


def test_filter_values_are_bound_not_pasted():
    attack = "ACTIVE' OR '1'='1"
    q = grid.build_page_query({"status": attack})
    assert attack not in q.sql
    assert "WORKFLOW_STATUS' AND Code = %s)" in q.sql
    assert attack in q.params


def test_like_wildcards_in_user_text_are_escaped():
    clauses, params = grid.build_where({"title": "50%_off"})

    assert clauses == ["DocumentTitle LIKE %s ESCAPE '\\\\'"]
    assert params == [r"%50\%\_off%"]


def test_numeric_filter_must_be_a_number():
    with pytest.raises(GridRequestError):
        grid.build_where({"ownerId": "1 OR 1=1"})


def test_date_filter_must_be_a_date():
    with pytest.raises(GridRequestError):
        grid.build_where({"startFrom": "yesterday"})


def test_sort_must_be_whitelisted():
    with pytest.raises(GridRequestError):
        grid.build_page_query({"sort": "WorkflowID; DROP TABLE Workflow"})


def test_select_lists_columns_not_star():
    q = grid.build_page_query({})
    assert "SELECT *" not in q.sql
    assert "FROM vw_WorkflowGrid" in q.sql


# ------------------------------------------------------------
# Dashboard drill-down parameters
# ------------------------------------------------------------

def test_drilldown_date_filter_uses_fixed_sql():
    clauses, params = grid.build_where(
        {"dateField": "CompletionDateTime", "dateMode": "TODAY"})
    assert "CompletionDateTime >= CURRENT_DATE" in clauses[0]
    assert params == []


def test_drilldown_date_field_must_be_whitelisted():
    with pytest.raises(GridRequestError):
        grid.build_where({"dateField": "Password", "dateMode": "TODAY"})


def test_drilldown_date_mode_must_be_whitelisted():
    with pytest.raises(GridRequestError):
        grid.build_where({"dateField": "StartDateTime", "dateMode": "ALWAYS"})


def test_drilldown_needs_both_parts():
    with pytest.raises(GridRequestError):
        grid.build_where({"dateField": "StartDateTime"})


# ------------------------------------------------------------
# Keyset cursor
# ------------------------------------------------------------

def test_cursor_round_trip():
    start = datetime(2026, 11, 30, 9, 15, 0)
    assert grid.decode_cursor(grid.encode_cursor(start, 42)) == (start, 42)


def test_cursor_round_trip_for_unstarted_workflow():
    assert grid.decode_cursor(grid.encode_cursor(None, 7)) == (None, 7)


def test_tampered_cursor_is_rejected():
    with pytest.raises(GridRequestError):
        grid.decode_cursor("not-a-real-cursor")


def test_cursor_values_are_bound():
    cursor = grid.encode_cursor(datetime(2026, 11, 30, 9, 0), 42)
    q = grid.build_page_query({"cursor": cursor})
    assert "StartDateTime < %s" in q.sql
    assert 42 in q.params


def test_desc_cursor_still_reaches_unstarted_workflows():
    # NULL StartDateTime sorts last in DESC, so they come after any date.
    sql, _ = grid.keyset_clause("DESC", grid.encode_cursor(datetime(2026, 1, 1), 1))
    assert "StartDateTime IS NULL" in sql


def test_no_offset_paging():
    cursor = grid.encode_cursor(datetime(2026, 1, 1), 1)
    q = grid.build_page_query({"cursor": cursor, "limit": "10"})
    assert "OFFSET" not in q.sql.upper()


# ------------------------------------------------------------
# Count query
# ------------------------------------------------------------

def test_count_uses_same_filters_without_paging():
    sql, params = grid.build_count_query(
        {"status": "ACTIVE", "limit": "10", "cursor": "x", "sort": "startAsc"})
    assert sql == ("SELECT COUNT(*) AS Total FROM vw_WorkflowGrid"
                   " WHERE WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData"
                   " WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s)")
    assert params == ["ACTIVE"]


# ------------------------------------------------------------
# Coded filters use the indexed ID column (Phase 7)
# ------------------------------------------------------------

def test_status_filter_uses_indexed_id_column_not_joined_code():
    clauses, params = grid.build_where({"status": "ACTIVE"})
    assert clauses == [
        "WorkflowStatusID = (SELECT ReferenceDataID FROM ReferenceData"
        " WHERE DomainName = 'WORKFLOW_STATUS' AND Code = %s)"
    ]
    assert params == ["ACTIVE"]
    assert "WorkflowStatusCode" not in clauses[0]


def test_purpose_filter_uses_indexed_id_column():
    clauses, params = grid.build_where({"purpose": "REVIEW"})
    assert clauses == [
        "WorkflowPurposeTypeID = (SELECT ReferenceDataID FROM ReferenceData"
        " WHERE DomainName = 'WORKFLOW_PURPOSE_TYPE' AND Code = %s)"
    ]
    assert params == ["REVIEW"]


def test_coded_filter_domain_is_never_client_input():
    attack = "X' OR DomainName = 'ACCOUNT_STATUS"
    clauses, params = grid.build_where({"status": attack})
    assert attack not in clauses[0]
    assert params == [attack]

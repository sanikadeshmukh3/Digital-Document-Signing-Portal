from datetime import datetime

import pytest

from app import grid


def test_limit_defaults_caps_and_clamps():
    assert grid.clamp_limit(None) == 50
    assert grid.clamp_limit("500") == 200
    assert grid.clamp_limit("0") == 1
    assert grid.clamp_limit("-10") == 1


def test_invalid_limit_rejected():
    with pytest.raises(grid.GridRequestError):
        grid.clamp_limit("abc")


def test_unknown_filter_rejected():
    with pytest.raises(grid.GridRequestError, match="Unknown filter"):
        grid.build_where({"notAllowed": "x"})


def test_combined_filters_use_fixed_columns_and_bound_values():
    clauses, params = grid.build_where(
        {
            "status": "ACTIVE",
            "ownerId": "5",
            "startFrom": "2026-11-01",
        }
    )
    text = " ".join(clauses)
    assert "WORKFLOW_STATUS' AND Code = %s)" in text
    assert "OwnerUserID = %s" in text
    assert "StartDateTime >= %s" in text
    assert params[0] == "ACTIVE"
    assert params[1] == 5
    assert params[2] == datetime(2026, 11, 1)


def test_title_like_escapes_wildcards():
    clauses, params = grid.build_where({"title": r"100%_done"})
    assert "ESCAPE" in clauses[0]
    assert params == [r"%100\%\_done%"]


def test_date_field_and_mode_must_be_paired():
    with pytest.raises(grid.GridRequestError, match="supplied together"):
        grid.build_where({"dateField": "ExpirationDateTime"})


def test_dashboard_date_whitelist():
    clauses, params = grid.build_where(
        {"dateField": "ExpirationDateTime", "dateMode": "BEFORE_NOW"}
    )
    assert params == []
    assert "ExpirationDateTime < CURRENT_TIMESTAMP" in clauses[0]


def test_invalid_dashboard_date_field_rejected():
    with pytest.raises(grid.GridRequestError):
        grid.build_where({"dateField": "DROP TABLE X", "dateMode": "TODAY"})


def test_invalid_sort_rejected():
    with pytest.raises(grid.GridRequestError):
        grid.build_page_query({"sort": "whatever"})


def test_page_query_fetches_one_extra():
    q = grid.build_page_query({"limit": "50", "status": "ACTIVE"})
    assert q.limit == 50
    assert q.params[-1] == 51
    assert "ORDER BY StartDateTime DESC, WorkflowID DESC" in q.sql


def test_cursor_round_trip():
    start = datetime(2026, 11, 30, 12, 0, 0)
    cursor = grid.encode_cursor(start, 123)
    decoded_start, decoded_id = grid.decode_cursor(cursor)
    assert decoded_start == start
    assert decoded_id == 123


def test_invalid_cursor_rejected():
    with pytest.raises(grid.GridRequestError, match="cursor is not valid"):
        grid.decode_cursor("not-a-real-cursor")


def test_desc_cursor_clause():
    cursor = grid.encode_cursor(datetime(2026, 11, 30, 12, 0), 25)
    sql, params = grid.keyset_clause("DESC", cursor)
    assert "StartDateTime < %s" in sql
    assert "WorkflowID < %s" in sql
    assert params[-1] == 25


def test_count_ignores_cursor_limit_and_sort():
    cursor = grid.encode_cursor(datetime(2026, 11, 30, 12, 0), 25)
    sql, params = grid.build_count_query(
        {
            "status": "ACTIVE",
            "limit": "10",
            "cursor": cursor,
            "sort": "startAsc",
        }
    )
    assert "COUNT(*)" in sql
    assert "LIMIT" not in sql
    assert "WorkflowID <" not in sql
    assert params == ["ACTIVE"]

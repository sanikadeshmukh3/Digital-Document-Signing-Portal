#!/usr/bin/env python3
# ============================================================
# File: database/07_scale_tests/explain_gui_queries.py
# Project: Document Workflow and E-signing Portal
#
# Phase 7 performance evidence.
#
# Runs EXPLAIN, EXPLAIN ANALYZE and a timed execution for the EXACT
# queries the GUI sends. Grid SQL is built by app/grid.py (the same
# code the API uses), so the evidence matches production behaviour.
#
# Scenarios:
#   - grid first page, deep page via keyset cursor, status / owner /
#     title filters, dashboard drill-downs
#   - the separate COUNT(*) queries
#   - the dashboard aggregate view
#   - OFFSET paging at the same depth, for comparison with keyset
#
# Optional --compare-without-indexes makes the two grid paging
# indexes INVISIBLE, re-measures, and ALWAYS makes them visible
# again (finally block). Use only on a development database.
#
# Output: a Markdown report under docs/demo_evidence/performance/.
#
# Usage (repo root, venv active, database built + scale data loaded):
#   python database/07_scale_tests/explain_gui_queries.py --database document_portal
#   python database/07_scale_tests/explain_gui_queries.py --database document_portal \
#       --compare-without-indexes
# ============================================================

import argparse
import os
import statistics
import sys
import time
from datetime import datetime
from pathlib import Path

import mysql.connector
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from app import grid  # noqa: E402  (the API's own query builder)

REPORT_DIR = ROOT / "docs" / "demo_evidence" / "performance"
TIMING_RUNS = 5

# Indexes that exist specifically for the grid and its drill-downs.
GRID_INDEXES = [
    ("Workflow", "idx_Workflow_StartDate_ID"),
    ("Workflow", "idx_Workflow_Status_StartDate_ID"),
    ("Workflow", "idx_Workflow_Status_Completion"),
]


def connect(database):
    load_dotenv(ROOT / "build" / ".env")
    user = os.getenv("DB_ADMIN_USER")
    password = os.getenv("DB_ADMIN_PASSWORD")
    if not user or not password:
        sys.exit("ERROR: DB_ADMIN_USER / DB_ADMIN_PASSWORD not found in build/.env")
    return mysql.connector.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "3306")),
        user=user, password=password, database=database,
    )


def scalar(cur, sql, params=()):
    cur.execute(sql, params)
    row = cur.fetchone()
    return row[0] if row else None


# ------------------------------------------------------------
# Scenarios: (name, purpose, sql, params)
# ------------------------------------------------------------

def page(params):
    q = grid.build_page_query(params)
    return q.sql, q.params


def count(params):
    return grid.build_count_query(params)


def build_scenarios(cur):
    total = scalar(cur, "SELECT COUNT(*) FROM vw_WorkflowGrid")
    depth = max(total // 2, 1)

    # Cursor for the middle of the grid, exactly as the API would
    # encode it after the user scrolled `depth` rows.
    cur.execute(
        "SELECT StartDateTime, WorkflowID FROM vw_WorkflowGrid "
        "ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT 1 OFFSET %s",
        (depth - 1,),
    )
    mid_start, mid_id = cur.fetchone()
    mid_cursor = grid.encode_cursor(mid_start, mid_id)

    busiest_owner = scalar(
        cur,
        "SELECT OwnerUserID FROM vw_WorkflowGrid "
        "GROUP BY OwnerUserID ORDER BY COUNT(*) DESC LIMIT 1",
    )

    offset_sql = (
        f"SELECT {', '.join(grid.GRID_COLUMNS)} FROM {grid.GRID_VIEW}"
        " ORDER BY StartDateTime DESC, WorkflowID DESC LIMIT %s OFFSET %s"
    )

    return total, depth, [
        ("Grid: first page", "Default grid load (no filters)",
         *page({})),
        (f"Grid: page at row {depth:,} (keyset cursor)", "Scrolling deep into the grid",
         *page({"cursor": mid_cursor})),
        (f"Grid: page at row {depth:,} (OFFSET, NOT used by the app)",
         "Comparison only: what OFFSET paging would cost",
         offset_sql, [grid.DEFAULT_LIMIT + 1, depth]),
        ("Grid: status = ACTIVE", "Status filter / Active Workflows drill-down",
         *page({"status": "ACTIVE"})),
        ("Grid: status = COMPLETED", "Status filter (large result set)",
         *page({"status": "COMPLETED"})),
        (f"Grid: ownerId = {busiest_owner}", "Owner filter (busiest owner)",
         *page({"ownerId": str(busiest_owner)})),
        ("Grid: title contains 'Contract'", "Free-text title search",
         *page({"title": "Contract"})),
        ("Drill-down: Completed Today", "Dashboard tile drill-down",
         *page({"status": "COMPLETED", "dateField": "CompletionDateTime",
                "dateMode": "TODAY"})),
        ("Drill-down: Overdue Active", "Dashboard tile drill-down",
         *page({"status": "ACTIVE", "dateField": "ExpirationDateTime",
                "dateMode": "BEFORE_NOW"})),
        ("Count: all workflows", "Grid total (run once per filter change)",
         *count({})),
        ("Count: status = ACTIVE", "Grid total with a filter",
         *count({"status": "ACTIVE"})),
        ("Dashboard: daily metrics", "All dashboard tiles in one query",
         "SELECT * FROM vw_WorkflowDashboardMetrics", []),
    ]


# ------------------------------------------------------------
# Measurement
# ------------------------------------------------------------

def explain(cur, sql, params):
    cur.execute("EXPLAIN " + sql, params)
    cols = [d[0] for d in cur.description]
    return cols, cur.fetchall()


def explain_analyze(cur, sql, params):
    try:
        cur.execute("EXPLAIN ANALYZE " + sql, params)
        return "\n".join(str(r[0]) for r in cur.fetchall())
    except mysql.connector.Error as e:  # MySQL < 8.0.18
        return f"(EXPLAIN ANALYZE not available: {e.msg})"


def timed(cur, sql, params):
    samples = []
    rows = 0
    for _ in range(TIMING_RUNS):
        t0 = time.perf_counter()
        cur.execute(sql, params)
        rows = len(cur.fetchall())
        samples.append((time.perf_counter() - t0) * 1000)
    return statistics.median(samples), rows


def summarize_plan(cols, rows):
    """Workflow table access: type, key, and the optimizer's estimate
    of Workflow rows read (summed over UNION parts for the dashboard)."""
    idx = {c: i for i, c in enumerate(cols)}
    out = []
    est_total = 0
    for r in rows:
        # Workflow is aliased `w` in vw_WorkflowGrid and the dashboard view.
        if r[idx["table"]] in ("w", "Workflow"):
            est = r[idx["rows"]] or 0
            est_total += int(est) if str(est).isdigit() else 0
            out.append(f"{r[idx['type']]} / {r[idx['key']] or 'NO INDEX'}")
    return "; ".join(out) or "-", est_total


def measure(cur, scenarios):
    results = []
    for name, purpose, sql, params in scenarios:
        cols, plan = explain(cur, sql, params)
        access, est_rows = summarize_plan(cols, plan)
        ms, returned = timed(cur, sql, params)
        results.append({
            "name": name, "purpose": purpose, "sql": sql, "params": params,
            "plan_cols": cols, "plan": plan, "access": access,
            "est_rows": est_rows, "analyze": explain_analyze(cur, sql, params),
            "ms": ms, "returned": returned,
        })
        print(f"  {ms:8.2f} ms  {returned:5} rows  {name}")
    return results


def existing_grid_indexes(cur):
    """GRID_INDEXES that exist in this database (older builds may lack some)."""
    found = []
    for table, index in GRID_INDEXES:
        if scalar(cur,
                  "SELECT COUNT(*) FROM information_schema.STATISTICS"
                  " WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = %s"
                  " AND INDEX_NAME = %s", (table, index)):
            found.append((table, index))
    return found


def set_grid_indexes_visible(cur, indexes, visible):
    word = "VISIBLE" if visible else "INVISIBLE"
    for table, index in indexes:
        cur.execute(f"ALTER TABLE {table} ALTER INDEX {index} {word}")


# ------------------------------------------------------------
# Report
# ------------------------------------------------------------

def md_table(cols, rows):
    head = "| " + " | ".join(cols) + " |\n|" + "---|" * len(cols) + "\n"
    body = "".join(
        "| " + " | ".join("" if v is None else str(v).replace("|", "\\|") for v in r) + " |\n"
        for r in rows
    )
    return head + body


def write_report(database, server, counts, total, depth, results, without, hidden=()):
    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    stamp = datetime.now().strftime("%Y%m%dT%H%M%S")
    path = REPORT_DIR / f"explain_gui_queries_{stamp}.md"

    lines = [
        "# Phase 7: GUI query performance evidence\n",
        f"- Generated: {datetime.now():%Y-%m-%d %H:%M:%S}",
        f"- Database: `{database}` on MySQL {server}",
        f"- Grid rows (vw_WorkflowGrid): **{total:,}**; deep-page tests at row **{depth:,}**",
        f"- Timings: median of {TIMING_RUNS} runs, client-side, including fetch",
        "- Grid SQL built by `app/grid.py` (the API's own builder)\n",
        "## Table sizes\n",
        md_table(["Table", "Rows"], counts.items()),
        "\n## Summary\n",
        md_table(
            ["Query", "Median ms", "Rows returned", "Workflow access (type / index)",
             "Est. Workflow rows read"],
            [(r["name"], f"{r['ms']:.2f}", r["returned"], r["access"], f"{r['est_rows']:,}")
             for r in results],
        ),
    ]

    if without:
        lines += [
            "\n## With vs. without the grid indexes\n",
            "Indexes made INVISIBLE for the second column: "
            + ", ".join(f"`{i}`" for _, i in hidden)
            + ". They were made visible again afterwards.\n",
            md_table(
                ["Query", "With indexes (ms)", "Without (ms)", "Speed-up",
                 "Est. Workflow rows with", "Est. Workflow rows without", "Access without"],
                [(a["name"], f"{a['ms']:.2f}", f"{b['ms']:.2f}",
                  f"{b['ms'] / a['ms']:.1f}x" if a["ms"] else "-",
                  f"{a['est_rows']:,}", f"{b['est_rows']:,}", b["access"])
                 for a, b in zip(results, without)],
            ),
        ]

    lines.append("\n## Details\n")
    for r in results:
        lines += [
            f"### {r['name']}\n",
            f"_{r['purpose']}_\n",
            "```sql", r["sql"], "```",
            f"Parameters: `{r['params']}`\n",
            "**EXPLAIN**\n",
            md_table(r["plan_cols"], r["plan"]),
            "\n**EXPLAIN ANALYZE**\n",
            "```", r["analyze"], "```\n",
        ]

    path.write_text("\n".join(lines), encoding="utf-8")
    return path


def main():
    parser = argparse.ArgumentParser(description="EXPLAIN the GUI's real queries.")
    parser.add_argument("--database", required=True)
    parser.add_argument(
        "--compare-without-indexes", action="store_true",
        help="Also measure with the grid paging indexes made INVISIBLE "
             "(restored afterwards). Development databases only.",
    )
    args = parser.parse_args()

    conn = connect(args.database)
    cur = conn.cursor()
    server = scalar(cur, "SELECT VERSION()")

    counts = {}
    for table in ("Workflow", "WorkflowStep", "WorkflowParticipant",
                  "Document", "AuditLog", "User"):
        counts[table] = f"{scalar(cur, f'SELECT COUNT(*) FROM `{table}`'):,}"
    cur.execute("ANALYZE TABLE Workflow, WorkflowStep, WorkflowParticipant, "
                "Document, DocumentVersion, `User`, ReferenceData")
    cur.fetchall()

    total, depth, scenarios = build_scenarios(cur)
    print(f"Grid rows: {total:,}. Measuring with indexes...")
    results = measure(cur, scenarios)

    without = None
    if args.compare_without_indexes:
        indexes = existing_grid_indexes(cur)
        print("Measuring with these indexes INVISIBLE: "
              + ", ".join(i for _, i in indexes))
        try:
            set_grid_indexes_visible(cur, indexes, False)
            without = measure(cur, scenarios)
        finally:
            set_grid_indexes_visible(cur, indexes, True)
            print("Indexes restored to VISIBLE.")

    hidden = existing_grid_indexes(cur) if without else []
    path = write_report(args.database, server, counts, total, depth, results, without, hidden)
    conn.close()
    print(f"\nReport: {path}")


if __name__ == "__main__":
    main()

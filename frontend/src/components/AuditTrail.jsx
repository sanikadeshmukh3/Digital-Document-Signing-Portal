import { useCallback, useEffect, useState } from "react";
import { getAuditChanges } from "../api";
import AuditRecordDetail from "./AuditRecordDetail";

// The query screen on vw_AuditGrid (docs/Audit_Trail_Design.md, section 10).
// Each filter maps to one /api/audit parameter, which maps to one WHERE
// condition on the grid view. One screen audits every history table.

const DEFAULT_PAGE_SIZE = 25;
const PAGE_SIZE_OPTIONS = [25, 50, 100, 200];

export const ENTITY_LABELS = {
  DOCUMENT: "Document",
  DOCUMENT_VERSION: "Document version",
  WORKFLOW: "Workflow",
  WORKFLOW_STEP: "Workflow step",
  WORKFLOW_PARTICIPANT: "Participant",
};

export function formatDate(value) {
  if (!value) return "—";
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? value : d.toLocaleString();
}

export function ChangeValue({ change }) {
  const empty = (text) => <span className="change-empty">{text}</span>;

  const oldValue = change.OldValue ?? empty(
    change.ChangeType === "INSERT" || change.ChangeType === "BASELINE"
      ? "(new)"
      : "(none)"
  );

  const newValue =
    change.NewValue ??
    empty(change.ChangeType === "DELETE" ? "(deleted)" : "(none)");

  return (
    <span className="change">
      <span className="change-old">{oldValue}</span>
      <span className="change-arrow" aria-hidden="true">
        →
      </span>
      <span className="change-new">{newValue}</span>
    </span>
  );
}

export function changedByLabel(change) {
  if (change.ChangedByName) {
    return `${change.ChangedByName} (#${change.ChangedByUserID})`;
  }

  if (change.ChangedByUserID) {
    return `User #${change.ChangedByUserID}`;
  }

  return change.ChangedByDbLogin || "—";
}

function describeFilters(f) {
  const parts = [];

  if (f.entity) {
    parts.push(
      f.entityId
        ? `${f.entity} ${f.entityId}`
        : `${ENTITY_LABELS[f.entity]} records`
    );
  } else if (f.entityId) {
    parts.push(`record ${f.entityId}`);
  }

  if (f.workflowId) {
    parts.push(`workflow ${f.workflowId}`);
  }

  if (f.documentId) {
    parts.push(`document ${f.documentId}`);
  }

  if (f.changedBy) {
    parts.push(`user ${f.changedBy}`);
  }

  return parts.length ? parts.join(", ") : "any record";
}

export default function AuditTrail() {
  const [draft, setDraft] = useState({});
  const [applied, setApplied] = useState({});
  const [rows, setRows] = useState([]);

  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);

  // Cursor representing the page currently being displayed.
  // null means page 1.
  const [currentCursor, setCurrentCursor] = useState(null);

  // Cursor returned by the backend for the next page.
  const [nextCursor, setNextCursor] = useState(null);

  // Stores cursors for prior pages so Previous works even though
  // the backend uses keyset/cursor pagination rather than page numbers.
  const [cursorHistory, setCursorHistory] = useState([]);

  const [loading, setLoading] = useState(false);
  const [error, setError] = useState("");
  const [selected, setSelected] = useState(null);

  const loadPage = useCallback(
    async (filters, limit, cursor = null) => {
      try {
        setLoading(true);
        setError("");

        const page = await getAuditChanges({
          ...filters,
          limit,
          ...(cursor ? { cursor } : {}),
        });

        setRows(page.items || []);
        setCurrentCursor(cursor);
        setNextCursor(page.nextCursor || null);
      } catch (e) {
        setError(e.message);
        setRows([]);
        setCurrentCursor(null);
        setNextCursor(null);
        setCursorHistory([]);
      } finally {
        setLoading(false);
      }
    },
    []
  );

  // Whenever filters or page size change, restart at page 1.
  useEffect(() => {
    setCursorHistory([]);
    loadPage(applied, pageSize, null);
  }, [applied, pageSize, loadPage]);

  async function goNext() {
    if (!nextCursor || loading) {
      return;
    }

    // Remember the cursor for the page we're leaving.
    setCursorHistory((history) => [...history, currentCursor]);

    await loadPage(applied, pageSize, nextCursor);
  }

  async function goPrevious() {
    if (cursorHistory.length === 0 || loading) {
      return;
    }

    const previousCursor = cursorHistory[cursorHistory.length - 1];

    setCursorHistory((history) => history.slice(0, -1));

    await loadPage(applied, pageSize, previousCursor);
  }

  const update = (name, value) => {
    setDraft((d) => ({
      ...d,
      [name]: value,
    }));
  };

  const pageNumber = cursorHistory.length + 1;

  return (
    <div className="dashboard">
      <section>
        <div className="section-heading">
          <div>
            <h2>Search Changes</h2>

            <p>
              Pick a record to see every change to it. A workflow ID also
              covers its steps and participants.
            </p>
          </div>
        </div>

        <form
          className="filters audit-filters"
          onSubmit={(e) => {
            e.preventDefault();
            setApplied({ ...draft });
          }}
        >
          <div className="filter-field">
            <label htmlFor="audit-entity">Table</label>

            <select
              id="audit-entity"
              value={draft.entity || ""}
              onChange={(e) => update("entity", e.target.value)}
            >
              <option value="">All tables</option>

              {Object.entries(ENTITY_LABELS).map(([code, label]) => (
                <option key={code} value={code}>
                  {label}
                </option>
              ))}
            </select>
          </div>

          <div className="filter-field">
            <label htmlFor="audit-entity-id">Record ID</label>

            <input
              id="audit-entity-id"
              type="number"
              min="1"
              value={draft.entityId || ""}
              onChange={(e) => update("entityId", e.target.value)}
              placeholder="e.g. 42"
            />
          </div>

          <div className="filter-field">
            <label htmlFor="audit-workflow">Workflow ID</label>

            <input
              id="audit-workflow"
              type="number"
              min="1"
              value={draft.workflowId || ""}
              onChange={(e) => update("workflowId", e.target.value)}
              placeholder="incl. steps"
            />
          </div>

          <div className="filter-field">
            <label htmlFor="audit-user">Changed by (user ID)</label>

            <input
              id="audit-user"
              type="number"
              min="1"
              value={draft.changedBy || ""}
              onChange={(e) => update("changedBy", e.target.value)}
              placeholder="Any user"
            />
          </div>

          <div className="filter-field">
            <label htmlFor="audit-from">From</label>

            <input
              id="audit-from"
              type="date"
              value={draft.from || ""}
              onChange={(e) => update("from", e.target.value)}
            />
          </div>

          <div className="filter-field">
            <label htmlFor="audit-to">Before</label>

            <input
              id="audit-to"
              type="date"
              value={draft.to || ""}
              onChange={(e) => update("to", e.target.value)}
            />
          </div>

          <div className="filter-actions">
            <button className="button button--primary" type="submit">
              Search
            </button>

            <button
              className="button"
              type="button"
              onClick={() => {
                setDraft({});
                setApplied({});
              }}
            >
              Reset
            </button>
          </div>
        </form>
      </section>

      {error && (
        <div className="state state--error">
          {error}
        </div>
      )}

      {!error && !loading && rows.length === 0 && (
        <div className="state">
          No changes found for {describeFilters(applied)} in this range.
        </div>
      )}

      {!error && rows.length > 0 && (
        <section className="grid-panel">
          <div className="grid-heading">
            <div>
              <h2>Change History</h2>

              <p>
                Newest first. One row per changed attribute. Select a row to
                open that record's timeline and snapshot.
              </p>
            </div>
          </div>

          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Time</th>
                  <th>Record</th>
                  <th>Attribute</th>
                  <th>Change</th>
                  <th>Type</th>
                  <th>Changed by</th>
                </tr>
              </thead>

              <tbody>
                {rows.map((row) => (
                  <tr
                    key={`${row.EntityName}-${row.HistoryID}-${row.AttributeName}`}
                    className="workflow-row"
                    onClick={() =>
                      setSelected({
                        entity: row.EntityName,
                        id: row.EntityID,
                      })
                    }
                  >
                    <td>{formatDate(row.EventDateTime)}</td>

                    <td>
                      {ENTITY_LABELS[row.EntityName] || row.EntityName} #
                      {row.EntityID}
                    </td>

                    <td>{row.AttributeName}</td>

                    <td>
                      <ChangeValue change={row} />
                    </td>

                    <td>
                      <span className="status-pill">
                        {row.ChangeType}
                      </span>
                    </td>

                    <td>{changedByLabel(row)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="grid-footer">
            <span>
              Page {pageNumber} · Showing {rows.length} change
              {rows.length === 1 ? "" : "s"}
            </span>

            <div className="pagination-controls">
              <label htmlFor="audit-page-size">
                Rows per page{" "}

                <select
                  id="audit-page-size"
                  value={pageSize}
                  onChange={(e) =>
                    setPageSize(Number(e.target.value))
                  }
                  disabled={loading}
                >
                  {PAGE_SIZE_OPTIONS.map((size) => (
                    <option key={size} value={size}>
                      {size}
                    </option>
                  ))}
                </select>
              </label>

              <button
                type="button"
                className="button"
                onClick={goPrevious}
                disabled={loading || cursorHistory.length === 0}
              >
                Previous
              </button>

              <button
                type="button"
                className="button button--primary"
                onClick={goNext}
                disabled={loading || !nextCursor}
              >
                {loading ? "Loading..." : "Next"}
              </button>
            </div>
          </div>
        </section>
      )}

      <AuditRecordDetail
        record={selected}
        onClose={() => setSelected(null)}
      />
    </div>
  );
}
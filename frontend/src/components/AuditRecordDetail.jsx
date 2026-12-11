import { useCallback, useEffect, useState } from "react";
import { getAuditChanges, getAuditSnapshot } from "../api";
import {
  ChangeValue,
  ENTITY_LABELS,
  changedByLabel,
  formatDate,
} from "./AuditTrail";

// Record detail: two views of the truth (docs/Audit_Trail_Design.md, section 10).
//
// Timeline
//   from vw_AuditGrid: what changed, when, and who changed it.
//
// Snapshot
//   from the history table (as-of query): the whole record
//   exactly as it was at a chosen moment.

const DEFAULT_TIMELINE_PAGE_SIZE = 25;
const TIMELINE_PAGE_SIZE_OPTIONS = [25, 50, 100, 200];

const META_FIELDS = new Set([
  "HistoryID",
  "ValidFrom",
  "ValidTo",
  "ChangeType",
  "ChangedByUserID",
  "ChangedByDbLogin",
]);

// One event = one history version, which can change several attributes.
function groupIntoEvents(changes) {
  const events = [];

  for (const change of changes) {
    const last = events[events.length - 1];

    if (last && last.historyId === change.HistoryID) {
      last.changes.push(change);
    } else {
      events.push({
        historyId: change.HistoryID,
        time: change.EventDateTime,
        first: change,
        changes: [change],
      });
    }
  }

  return events;
}

export default function AuditRecordDetail({ record, onClose }) {
  const [events, setEvents] = useState([]);

  const [timelinePageSize, setTimelinePageSize] = useState(
    DEFAULT_TIMELINE_PAGE_SIZE
  );

  const [currentCursor, setCurrentCursor] = useState(null);
  const [nextCursor, setNextCursor] = useState(null);
  const [cursorHistory, setCursorHistory] = useState([]);

  const [timelineError, setTimelineError] = useState("");
  const [loading, setLoading] = useState(false);

  const [at, setAt] = useState("");
  const [snapshot, setSnapshot] = useState(undefined);
  const [snapshotError, setSnapshotError] = useState("");

  const loadTimelinePage = useCallback(
    async (targetRecord, limit, cursor = null) => {
      if (!targetRecord) {
        return;
      }

      try {
        setLoading(true);
        setTimelineError("");

        const page = await getAuditChanges({
          entity: targetRecord.entity,
          entityId: targetRecord.id,
          sort: "oldest",
          limit,
          ...(cursor ? { cursor } : {}),
        });

        const grouped = groupIntoEvents(page.items || []);

        setEvents(grouped);
        setCurrentCursor(cursor);
        setNextCursor(page.nextCursor || null);

        // When first opening the timeline, point the snapshot
        // at the latest event shown on this page.
        setAt((current) => {
          if (current || grouped.length === 0) {
            return current;
          }

          return grouped[grouped.length - 1].time;
        });
      } catch (e) {
        setTimelineError(e.message);
        setEvents([]);
        setCurrentCursor(null);
        setNextCursor(null);
        setCursorHistory([]);
      } finally {
        setLoading(false);
      }
    },
    []
  );

  // Opening another record or changing page size always
  // restarts the timeline at page 1.
  useEffect(() => {
    if (!record) {
      return;
    }

    setEvents([]);
    setSnapshot(undefined);
    setAt("");
    setTimelineError("");
    setSnapshotError("");
    setCursorHistory([]);

    loadTimelinePage(
      record,
      timelinePageSize,
      null
    );
  }, [
    record,
    timelinePageSize,
    loadTimelinePage,
  ]);

  async function goNextTimelinePage() {
    if (!record || !nextCursor || loading) {
      return;
    }

    setCursorHistory((history) => [
      ...history,
      currentCursor,
    ]);

    await loadTimelinePage(
      record,
      timelinePageSize,
      nextCursor
    );
  }

  async function goPreviousTimelinePage() {
    if (
      !record ||
      cursorHistory.length === 0 ||
      loading
    ) {
      return;
    }

    const previousCursor =
      cursorHistory[cursorHistory.length - 1];

    setCursorHistory((history) =>
      history.slice(0, -1)
    );

    await loadTimelinePage(
      record,
      timelinePageSize,
      previousCursor
    );
  }

  const timelinePageNumber =
    cursorHistory.length + 1;

  // Snapshot as of `at`.
  useEffect(() => {
    if (!record || !at) {
      return;
    }

    let cancelled = false;

    setSnapshotError("");

    getAuditSnapshot(
      record.entity,
      record.id,
      at
    )
      .then((data) => {
        if (!cancelled) {
          setSnapshot(data.snapshot);
        }
      })
      .catch((e) => {
        if (!cancelled) {
          setSnapshot(undefined);
          setSnapshotError(e.message);
        }
      });

    return () => {
      cancelled = true;
    };
  }, [record, at]);

  if (!record) {
    return null;
  }

  const label =
    `${ENTITY_LABELS[record.entity] || record.entity} #${record.id}`;

  return (
    <div
      className="detail-overlay"
      onClick={onClose}
    >
      <aside
        className="detail-drawer detail-drawer--wide"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="detail-header">
          <div>
            <p className="eyebrow">
              Audit trail
            </p>

            <h2>{label}</h2>
          </div>

          <button
            type="button"
            className="detail-close"
            onClick={onClose}
            aria-label="Close audit detail"
          >
            ×
          </button>
        </div>

        <section className="detail-section">
          <h3>Timeline</h3>

          {loading && (
            <div className="state">
              Loading timeline...
            </div>
          )}

          {timelineError && (
            <div className="state state--error">
              {timelineError}
            </div>
          )}

          {!loading &&
            !timelineError &&
            events.length === 0 && (
              <div className="state">
                No changes found for {label}.
              </div>
            )}

          <ol className="timeline">
            {events.map((event) => (
              <li
                key={event.historyId}
                className={`timeline-event ${
                  event.time === at
                    ? "timeline-event--selected"
                    : ""
                }`}
              >
                <div className="timeline-heading">
                  <strong>
                    {formatDate(event.time)}
                  </strong>

                  <span className="status-pill">
                    {event.first.ChangeType}
                  </span>
                </div>

                <p className="muted">
                  {changedByLabel(event.first)}
                </p>

                <ul className="timeline-changes">
                  {event.changes.map((change) => (
                    <li key={change.AttributeName}>
                      <span className="timeline-attr">
                        {change.AttributeName}
                      </span>{" "}

                      <ChangeValue
                        change={change}
                      />
                    </li>
                  ))}
                </ul>

                <button
                  type="button"
                  className="link-button"
                  onClick={() =>
                    setAt(event.time)
                  }
                >
                  View record as of this change
                </button>
              </li>
            ))}
          </ol>

          {!timelineError &&
            events.length > 0 && (
              <div className="grid-footer">
                <span>
                  Timeline page{" "}
                  {timelinePageNumber} ·{" "}
                  {events.length} event
                  {events.length === 1
                    ? ""
                    : "s"}
                </span>

                <div className="pagination-controls">
                  <label htmlFor="audit-timeline-page-size">
                    Rows per page{" "}

                    <select
                      id="audit-timeline-page-size"
                      value={timelinePageSize}
                      onChange={(e) =>
                        setTimelinePageSize(
                          Number(e.target.value)
                        )
                      }
                      disabled={loading}
                    >
                      {TIMELINE_PAGE_SIZE_OPTIONS.map(
                        (size) => (
                          <option
                            key={size}
                            value={size}
                          >
                            {size}
                          </option>
                        )
                      )}
                    </select>
                  </label>

                  <button
                    type="button"
                    className="button"
                    onClick={
                      goPreviousTimelinePage
                    }
                    disabled={
                      loading ||
                      cursorHistory.length === 0
                    }
                  >
                    Previous
                  </button>

                  <button
                    type="button"
                    className="button button--primary"
                    onClick={
                      goNextTimelinePage
                    }
                    disabled={
                      loading ||
                      !nextCursor
                    }
                  >
                    {loading
                      ? "Loading..."
                      : "Next"}
                  </button>
                </div>
              </div>
            )}
        </section>

        <section className="detail-section">
          <h3>Snapshot</h3>

          <div className="form-field">
            <label htmlFor="audit-at">
              As of
            </label>

            <input
              id="audit-at"
              type="datetime-local"
              step="1"
              value={
                at
                  ? at.slice(0, 19)
                  : ""
              }
              onChange={(e) =>
                setAt(e.target.value)
              }
            />
          </div>

          {snapshotError && (
            <div className="state state--error">
              {snapshotError}
            </div>
          )}

          {at &&
            !snapshotError &&
            snapshot === null && (
              <div className="state">
                {label} did not exist at{" "}
                {formatDate(at)} (not yet
                created, or deleted).
              </div>
            )}

          {snapshot && (
            <>
              <p className="muted">
                Version valid from{" "}
                {formatDate(
                  snapshot.ValidFrom
                )}{" "}
                to{" "}
                {snapshot.ValidTo
                  ? formatDate(
                      snapshot.ValidTo
                    )
                  : "now (current)"}{" "}
                · {snapshot.ChangeType} by{" "}
                {snapshot.ChangedByUserID
                  ? `user #${snapshot.ChangedByUserID}`
                  : snapshot.ChangedByDbLogin}
              </p>

              <table className="snapshot-table">
                <tbody>
                  {Object.entries(snapshot)
                    .filter(
                      ([field]) =>
                        !META_FIELDS.has(field)
                    )
                    .map(([field, value]) => (
                      <tr key={field}>
                        <th>{field}</th>

                        <td>
                          {value === null ||
                          value === "" ? (
                            <span className="change-empty">
                              (none)
                            </span>
                          ) : (
                            String(value)
                          )}
                        </td>
                      </tr>
                    ))}
                </tbody>
              </table>
            </>
          )}
        </section>
      </aside>
    </div>
  );
}
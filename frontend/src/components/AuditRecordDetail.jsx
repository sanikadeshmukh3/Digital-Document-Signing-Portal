import { useEffect, useState } from "react";
import { getAuditChanges, getAuditSnapshot } from "../api";
import { ChangeValue, ENTITY_LABELS, changedByLabel, formatDate } from "./AuditTrail";

// Record detail: two views of the truth (docs/Audit_Trail_Design.md, section 10).
//   Timeline  - from vw_AuditGrid: what changed, when, and who changed it.
//   Snapshot  - from the history table (as-of query): the whole record
//               exactly as it was at a chosen moment.

const TIMELINE_LIMIT = 200;
const META_FIELDS = new Set(["HistoryID", "ValidFrom", "ValidTo", "ChangeType", "ChangedByUserID", "ChangedByDbLogin"]);

// One event = one history version, which can change several attributes.
function groupIntoEvents(changes) {
  const events = [];
  for (const change of changes) {
    const last = events[events.length - 1];
    if (last && last.historyId === change.HistoryID) last.changes.push(change);
    else events.push({ historyId: change.HistoryID, time: change.EventDateTime, first: change, changes: [change] });
  }
  return events;
}

export default function AuditRecordDetail({ record, onClose }) {
  const [events, setEvents] = useState([]);
  const [truncated, setTruncated] = useState(false);
  const [timelineError, setTimelineError] = useState("");
  const [loading, setLoading] = useState(false);

  const [at, setAt] = useState("");
  const [snapshot, setSnapshot] = useState(undefined);
  const [snapshotError, setSnapshotError] = useState("");

  // Timeline, oldest first.
  useEffect(() => {
    if (!record) return;
    let cancelled = false;
    setLoading(true); setTimelineError(""); setEvents([]); setSnapshot(undefined); setAt("");
    getAuditChanges({ entity: record.entity, entityId: record.id, sort: "oldest", limit: TIMELINE_LIMIT })
      .then((page) => {
        if (cancelled) return;
        const grouped = groupIntoEvents(page.items || []);
        setEvents(grouped);
        setTruncated(Boolean(page.hasMore));
        // Start the snapshot at the latest change.
        if (grouped.length) setAt(grouped[grouped.length - 1].time);
      })
      .catch((e) => { if (!cancelled) setTimelineError(e.message); })
      .finally(() => { if (!cancelled) setLoading(false); });
    return () => { cancelled = true; };
  }, [record]);

  // Snapshot as of `at`.
  useEffect(() => {
    if (!record || !at) return;
    let cancelled = false;
    setSnapshotError("");
    getAuditSnapshot(record.entity, record.id, at)
      .then((data) => { if (!cancelled) setSnapshot(data.snapshot); })
      .catch((e) => { if (!cancelled) { setSnapshot(undefined); setSnapshotError(e.message); } });
    return () => { cancelled = true; };
  }, [record, at]);

  if (!record) return null;
  const label = `${ENTITY_LABELS[record.entity] || record.entity} #${record.id}`;

  return (
    <div className="detail-overlay" onClick={onClose}>
      <aside className="detail-drawer detail-drawer--wide" onClick={(e) => e.stopPropagation()}>
        <div className="detail-header">
          <div>
            <p className="eyebrow">Audit trail</p>
            <h2>{label}</h2>
          </div>
          <button type="button" className="detail-close" onClick={onClose} aria-label="Close audit detail">×</button>
        </div>

        <section className="detail-section">
          <h3>Timeline</h3>
          {loading && <div className="state">Loading timeline...</div>}
          {timelineError && <div className="state state--error">{timelineError}</div>}
          {!loading && !timelineError && events.length === 0 && (
            <div className="state">No changes found for {label}.</div>
          )}
          <ol className="timeline">
            {events.map((event) => (
              <li key={event.historyId} className={`timeline-event ${event.time === at ? "timeline-event--selected" : ""}`}>
                <div className="timeline-heading">
                  <strong>{formatDate(event.time)}</strong>
                  <span className="status-pill">{event.first.ChangeType}</span>
                </div>
                <p className="muted">{changedByLabel(event.first)}</p>
                <ul className="timeline-changes">
                  {event.changes.map((c) => (
                    <li key={c.AttributeName}><span className="timeline-attr">{c.AttributeName}</span> <ChangeValue change={c} /></li>
                  ))}
                </ul>
                <button type="button" className="link-button" onClick={() => setAt(event.time)}>
                  View record as of this change
                </button>
              </li>
            ))}
          </ol>
          {truncated && <p className="muted">Showing the first {TIMELINE_LIMIT} changes.</p>}
        </section>

        <section className="detail-section">
          <h3>Snapshot</h3>
          <div className="form-field">
            <label htmlFor="audit-at">As of</label>
            <input
              id="audit-at"
              type="datetime-local"
              step="1"
              value={at ? at.slice(0, 19) : ""}
              onChange={(e) => setAt(e.target.value)}
            />
          </div>
          {snapshotError && <div className="state state--error">{snapshotError}</div>}
          {at && !snapshotError && snapshot === null && (
            <div className="state">{label} did not exist at {formatDate(at)} (not yet created, or deleted).</div>
          )}
          {snapshot && (
            <>
              <p className="muted">
                Version valid from {formatDate(snapshot.ValidFrom)} to{" "}
                {snapshot.ValidTo ? formatDate(snapshot.ValidTo) : "now (current)"} · {snapshot.ChangeType} by{" "}
                {snapshot.ChangedByUserID ? `user #${snapshot.ChangedByUserID}` : snapshot.ChangedByDbLogin}
              </p>
              <table className="snapshot-table">
                <tbody>
                  {Object.entries(snapshot)
                    .filter(([field]) => !META_FIELDS.has(field))
                    .map(([field, value]) => (
                      <tr key={field}>
                        <th>{field}</th>
                        <td>{value === null || value === "" ? <span className="change-empty">(none)</span> : String(value)}</td>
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

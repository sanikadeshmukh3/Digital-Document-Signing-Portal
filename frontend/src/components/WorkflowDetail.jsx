function formatDate(value) {
  if (!value) return "—";

  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return value;

  return date.toLocaleString();
}

export default function WorkflowDetail({
  workflowId,
  rows,
  loading,
  error,
  onClose,
}) {
  if (!workflowId) return null;

  const workflow = rows?.[0];

  return (
    <div className="detail-overlay" onClick={onClose}>
      <aside
        className="detail-drawer"
        onClick={(event) => event.stopPropagation()}
      >
        <div className="detail-header">
          <div>
            <p className="eyebrow">Workflow #{workflowId}</p>
            <h2>{workflow?.Title || "Workflow Detail"}</h2>
          </div>

          <button
            type="button"
            className="detail-close"
            onClick={onClose}
            aria-label="Close workflow detail"
          >
            ×
          </button>
        </div>

        {loading && (
          <div className="state">
            Loading workflow detail...
          </div>
        )}

        {error && (
          <div className="state state--error">
            {error}
          </div>
        )}

        {!loading && !error && workflow && (
          <>
            <section className="detail-summary">
              <div>
                <span className="detail-label">Status</span>
                <strong>{workflow.WorkflowStatus || "—"}</strong>
              </div>

              <div>
                <span className="detail-label">Document version</span>
                <strong>
                  {workflow.VersionNumber
                    ? `Version ${workflow.VersionNumber}`
                    : "—"}
                </strong>
              </div>

              <div>
                <span className="detail-label">Started</span>
                <strong>{formatDate(workflow.StartDateTime)}</strong>
              </div>

              <div>
                <span className="detail-label">Expiration</span>
                <strong>{formatDate(workflow.ExpirationDateTime)}</strong>
              </div>
            </section>

            <section className="detail-section">
              <h3>Workflow Steps</h3>

              <div className="detail-step-list">
                {rows.map((row) => (
                  <div
                    className="detail-step"
                    key={`${row.WorkflowStepID}-${row.WorkflowParticipantID}`}
                  >
                    <div className="detail-step-heading">
                      <strong>
                        Step {row.SequenceNumber}: {row.StepType}
                      </strong>

                      <span className="status-pill">
                        {row.StepStatus}
                      </span>
                    </div>

                    <div className="detail-step-meta">
                      <span>
                        Participant: {row.ParticipantName || "—"}
                      </span>

                      <span>
                        Role: {row.RoleName || "—"}
                      </span>

                      <span>
                        Action: {row.AssignedAction || "—"}
                      </span>

                      <span>
                        Assignment: {row.AssignmentStatus || "—"}
                      </span>
                    </div>
                  </div>
                ))}
              </div>
            </section>
          </>
        )}
      </aside>
    </div>
  );
}
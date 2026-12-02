function formatDate(value) {
  if (!value) return "—";
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? value : d.toLocaleString();
}

export default function WorkflowGrid({ rows, total, loading, error, hasMore, onLoadMore, onSelectWorkflow }) {
  if (error) return <div className="state state--error">{error}</div>;
  if (!loading && rows.length === 0) return <div className="state">No workflows matched the current filters.</div>;

  return (
    <section className="grid-panel">
      <div className="grid-heading">
        <div>
          <h2>Workflow Detail Grid</h2>
          <p>{total === null ? "Loading total..." : `${total.toLocaleString()} matching workflow${total === 1 ? "" : "s"}`}</p>
        </div>
      </div>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Workflow</th><th>Document</th><th>Status</th><th>Purpose</th><th>Owner</th><th>Started</th><th>Expiration</th></tr>
          </thead>
          <tbody>
            {rows.map((row) => (
              <tr key={row.WorkflowID} className="workflow-row" onClick={() => onSelectWorkflow(row.WorkflowID)}>
                <td>#{row.WorkflowID}</td>
                <td>{row.DocumentTitle}</td>
                <td><span className="status-pill">{row.WorkflowStatusName || row.WorkflowStatusCode}</span></td>
                <td>{row.WorkflowPurposeName || row.WorkflowPurposeCode || "—"}</td>
                <td>{row.OwnerName || `User ${row.OwnerUserID}`}</td>
                <td>{formatDate(row.StartDateTime)}</td>
                <td>{formatDate(row.ExpirationDateTime)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="grid-footer">
        <span>Showing {rows.length}{total !== null ? ` of ${total}` : ""}</span>
        {hasMore && <button className="button button--primary" disabled={loading} onClick={onLoadMore}>{loading ? "Loading..." : "Load more"}</button>}
      </div>
    </section>
  );
}

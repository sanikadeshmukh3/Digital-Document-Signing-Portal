export default function WorkflowFilters({ filters, onChange, onApply, onReset }) {
  const update = (name, value) => onChange({ ...filters, [name]: value });
  return (
    <form className="filters" onSubmit={(e) => { e.preventDefault(); onApply(); }}>
      <div className="filter-field">
        <label>Status</label>
        <select value={filters.status || ""} onChange={(e) => update("status", e.target.value)}>
          <option value="">All statuses</option>
          <option value="ACTIVE">Active</option>
          <option value="COMPLETED">Completed</option>
          <option value="REJECTED">Rejected</option>
          <option value="CANCELLED">Cancelled</option>
          <option value="EXPIRED">Expired</option>
        </select>
      </div>
      <div className="filter-field filter-field--wide">
        <label>Document title</label>
        <input value={filters.title || ""} onChange={(e) => update("title", e.target.value)} placeholder="Search title..." />
      </div>
      <div className="filter-field">
        <label>Owner ID</label>
        <input type="number" min="1" value={filters.ownerId || ""} onChange={(e) => update("ownerId", e.target.value)} placeholder="e.g. 1" />
      </div>
      <div className="filter-field">
        <label>Started from</label>
        <input type="date" value={filters.startFrom || ""} onChange={(e) => update("startFrom", e.target.value)} />
      </div>
      <div className="filter-actions">
        <button className="button button--primary" type="submit">Apply</button>
        <button className="button" type="button" onClick={onReset}>Reset</button>
      </div>
    </form>
  );
}

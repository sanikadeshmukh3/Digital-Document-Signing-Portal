import IndicatorSelect from "./IndicatorSelect";

// Status and purpose options come from the indicator tables, not from
// this file: a new WORKFLOW_STATUS or WORKFLOW_PURPOSE_TYPE value shows
// up here after a browser refresh.
export default function WorkflowFilters({ filters, onChange, onApply, onReset }) {
  const update = (name, value) => onChange({ ...filters, [name]: value });
  return (
    <form className="filters" onSubmit={(e) => { e.preventDefault(); onApply(); }}>
      <div className="filter-field">
        <label htmlFor="filter-status">Status</label>
        <IndicatorSelect
          id="filter-status"
          indicatorName="WORKFLOW_STATUS"
          value={filters.status || ""}
          onChange={(v) => update("status", v)}
          placeholder="All statuses"
        />
      </div>
      <div className="filter-field">
        <label htmlFor="filter-purpose">Purpose</label>
        <IndicatorSelect
          id="filter-purpose"
          indicatorName="WORKFLOW_PURPOSE_TYPE"
          value={filters.purpose || ""}
          onChange={(v) => update("purpose", v)}
          placeholder="All purposes"
        />
      </div>
      <div className="filter-field filter-field--wide">
        <label htmlFor="filter-title">Document title</label>
        <input id="filter-title" value={filters.title || ""} onChange={(e) => update("title", e.target.value)} placeholder="Search title..." />
      </div>
      <div className="filter-field">
        <label htmlFor="filter-owner">Owner ID</label>
        <input id="filter-owner" type="number" min="1" value={filters.ownerId || ""} onChange={(e) => update("ownerId", e.target.value)} placeholder="e.g. 1" />
      </div>
      <div className="filter-field">
        <label htmlFor="filter-start">Started from</label>
        <input id="filter-start" type="date" value={filters.startFrom || ""} onChange={(e) => update("startFrom", e.target.value)} />
      </div>
      <div className="filter-actions">
        <button className="button button--primary" type="submit">Apply</button>
        <button className="button" type="button" onClick={onReset}>Reset</button>
      </div>
    </form>
  );
}

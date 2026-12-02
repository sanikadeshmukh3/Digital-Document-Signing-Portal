export default function MetricCard({ metric, active, onClick }) {
  return (
    <button className={`metric-card ${active ? "metric-card--active" : ""}`} onClick={() => onClick(metric)}>
      <span className="metric-label">{metric.label}</span>
      <strong className="metric-value">{metric.value}</strong>
      <span className="metric-action">View workflows →</span>
    </button>
  );
}

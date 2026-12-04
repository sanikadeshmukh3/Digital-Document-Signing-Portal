import { useEffect, useState } from "react";
import { getIndicatorValues } from "../api";

// One request per indicator per page load. A browser refresh re-reads
// the table, so a newly inserted indicator value appears with no code change.
const cache = new Map();

function loadIndicator(indicatorName) {
  if (!cache.has(indicatorName)) {
    const pending = getIndicatorValues(indicatorName)
      .then((data) => data.values || [])
      .catch((error) => {
        cache.delete(indicatorName);
        throw error;
      });
    cache.set(indicatorName, pending);
  }
  return cache.get(indicatorName);
}

/**
 * Drop-down whose options come from GET /api/indicators/:indicatorName.
 * Shows each value's label; submits its code.
 */
export default function IndicatorSelect({
  indicatorName,
  value,
  onChange,
  placeholder = "Select...",
  id,
  required = false,
  disabled = false,
  invalid = false,
}) {
  const [options, setOptions] = useState([]);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    let alive = true;
    setLoading(true);
    loadIndicator(indicatorName)
      .then((values) => { if (alive) { setOptions(values); setError(""); } })
      .catch((e) => { if (alive) setError(e.message); })
      .finally(() => { if (alive) setLoading(false); });
    return () => { alive = false; };
  }, [indicatorName]);

  return (
    <select
      id={id}
      value={value ?? ""}
      onChange={(e) => onChange(e.target.value)}
      required={required}
      disabled={disabled || loading}
      aria-invalid={invalid || Boolean(error)}
      title={error || undefined}
    >
      <option value="">{loading ? "Loading..." : error ? "Options unavailable" : placeholder}</option>
      {options.map((o) => (
        <option key={o.code} value={o.code} title={o.description || undefined}>
          {o.label}
        </option>
      ))}
    </select>
  );
}

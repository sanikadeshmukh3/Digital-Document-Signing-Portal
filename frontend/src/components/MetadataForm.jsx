import { useEffect, useState } from "react";
import { getScreen, validateScreen } from "../api";
import IndicatorSelect from "./IndicatorSelect";

/**
 * A form generated entirely from ScreenFieldMetadata.
 *
 *   GET  /api/screens/:screenCode            -> fields, labels, input types, limits
 *   GET  /api/indicators/:indicatorName      -> options for SELECT fields
 *   POST /api/screens/:screenCode/validate   -> per-field messages from the database
 *
 * There is no per-screen code here: adding a field, relabelling it,
 * making it required or changing its length limit is a metadata change.
 *
 * onSubmit(values) is called only once the database has validated the
 * values. It may throw an ApiError with fieldErrors, which are shown
 * against the matching fields.
 */
export default function MetadataForm({ screenCode, submitLabel = "Submit", onSubmit, onCancel }) {
  const [screen, setScreen] = useState(null);
  const [values, setValues] = useState({});
  const [errors, setErrors] = useState({});
  const [formError, setFormError] = useState("");
  const [loadError, setLoadError] = useState("");
  const [submitting, setSubmitting] = useState(false);

  useEffect(() => {
    let alive = true;
    setScreen(null);
    setLoadError("");
    getScreen(screenCode)
      .then((data) => {
        if (!alive) return;
        setScreen(data);
        setValues(Object.fromEntries(data.fields.map((f) => [f.fieldCode, ""])));
        setErrors({});
      })
      .catch((e) => { if (alive) setLoadError(e.message); });
    return () => { alive = false; };
  }, [screenCode]);

  function update(fieldCode, value) {
    setValues((current) => ({ ...current, [fieldCode]: value }));
    setErrors((current) => {
      if (!current[fieldCode]) return current;
      const next = { ...current };
      delete next[fieldCode];
      return next;
    });
  }

  async function handleSubmit(event) {
    event.preventDefault();
    setFormError("");
    setSubmitting(true);
    try {
      // Blank inputs are sent as null so "required" is judged by the database.
      const payload = Object.fromEntries(
        Object.entries(values).map(([k, v]) => [k, typeof v === "string" && v.trim() === "" ? null : v]),
      );
      const result = await validateScreen(screenCode, payload);
      if (!result.valid) {
        setErrors(result.errors || {});
        return;
      }
      await onSubmit(payload);
    } catch (e) {
      if (e.fieldErrors) setErrors(e.fieldErrors);
      else setFormError(e.message);
    } finally {
      setSubmitting(false);
    }
  }

  if (loadError) return <div className="state state--error">{loadError}</div>;
  if (!screen) return <div className="state">Loading form...</div>;

  return (
    <form className="metadata-form" onSubmit={handleSubmit} noValidate>
      {screen.title && <h4>{screen.title}</h4>}

      {screen.fields.map((field) => (
        <MetadataField
          key={field.fieldCode}
          screenCode={screenCode}
          field={field}
          value={values[field.fieldCode]}
          error={errors[field.fieldCode]}
          onChange={(v) => update(field.fieldCode, v)}
        />
      ))}

      {/* Errors for fields the screen does not show (e.g. "Unknown field."). */}
      {Object.entries(errors)
        .filter(([code]) => !screen.fields.some((f) => f.fieldCode === code))
        .map(([code, message]) => (
          <div className="field-error" key={code}>{code}: {message}</div>
        ))}

      {formError && <div className="state state--error">{formError}</div>}

      <div className="form-actions">
        <button className="button button--primary" type="submit" disabled={submitting}>
          {submitting ? "Submitting..." : submitLabel}
        </button>
        {onCancel && (
          <button className="button" type="button" onClick={onCancel} disabled={submitting}>
            Cancel
          </button>
        )}
      </div>
    </form>
  );
}

function MetadataField({ screenCode, field, value, error, onChange }) {
  const id = `${screenCode}-${field.fieldCode}`;
  const common = {
    id,
    required: field.required,
    disabled: field.readOnly,
    "aria-invalid": Boolean(error),
  };
  const text = {
    ...common,
    value: value ?? "",
    onChange: (e) => onChange(e.target.value),
    minLength: field.minLength ?? undefined,
    maxLength: field.maxLength ?? undefined,
  };

  let control;
  switch (field.inputType) {
    case "SELECT":
      control = (
        <IndicatorSelect
          {...common}
          indicatorName={field.indicatorName}
          value={value}
          onChange={onChange}
          invalid={Boolean(error)}
        />
      );
      break;
    case "TEXTAREA":
      control = <textarea rows={3} {...text} />;
      break;
    case "DATE":
      control = <input type="date" {...text} />;
      break;
    default:
      // TEXT, and any input type added later that this GUI does not yet
      // know, still render as a usable text box.
      control = <input type="text" {...text} />;
  }

  return (
    <div className={`form-field${error ? " form-field--error" : ""}`}>
      <label htmlFor={id}>
        {field.label}
        {field.required && <span className="required-mark" aria-hidden="true"> *</span>}
      </label>
      {control}
      {field.helpText && !error && <small className="help-text">{field.helpText}</small>}
      {field.maxLength && field.inputType !== "SELECT" && (
        <small className="char-count">{(value || "").length}/{field.maxLength}</small>
      )}
      {error && <small className="field-error">{error}</small>}
    </div>
  );
}

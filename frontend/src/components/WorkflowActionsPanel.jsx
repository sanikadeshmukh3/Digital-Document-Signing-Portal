import { useCallback, useEffect, useState } from "react";
import {
  completeAssignment,
  executeWorkflowAction,
  getWorkflowActions,
  getWorkflowAssignments,
  recordApproval,
  recordSignature,
} from "../api";
import MetadataForm from "./MetadataForm";

/**
 * How a submitted metadata form reaches its protected procedure.
 * The form's fields, labels, options and validation all come from
 * ScreenFieldMetadata; this only routes the validated values.
 */
const SCREEN_SUBMIT = {
  RECORD_APPROVAL: (assignment, userId, v) =>
    recordApproval(assignment.workflowParticipantId, {
      currentUserId: userId,
      decisionCode: v.decision,
      comments: v.comments,
      rejectionReason: v.rejectionReason,
    }),
  RECORD_SIGNATURE: (assignment, userId, v) =>
    recordSignature(assignment.workflowParticipantId, {
      currentUserId: userId,
      documentVersionId: assignment.documentVersionId,
      signatureMethod: v.signatureMethod,
      signatureReference: v.signatureReference,
    }),
};

function formatDate(value) {
  if (!value) return null;
  const d = new Date(value);
  return Number.isNaN(d.getTime()) ? value : d.toLocaleString();
}

export default function WorkflowActionsPanel({ workflowId, currentUserId, onChanged }) {
  const [actions, setActions] = useState([]);
  const [assignments, setAssignments] = useState([]);
  const [loading, setLoading] = useState(false);
  const [loadError, setLoadError] = useState("");
  const [notice, setNotice] = useState("");
  const [openAssignmentId, setOpenAssignmentId] = useState(null);
  const [pendingAction, setPendingAction] = useState(null);

  const load = useCallback(async () => {
    if (!workflowId || !currentUserId) return;
    setLoading(true);
    setLoadError("");
    try {
      const [a, b] = await Promise.all([
        getWorkflowActions(workflowId, currentUserId),
        getWorkflowAssignments(workflowId, currentUserId),
      ]);
      setActions(a.actions || []);
      setAssignments(b.assignments || []);
    } catch (e) {
      setLoadError(e.message);
      setActions([]);
      setAssignments([]);
    } finally {
      setLoading(false);
    }
  }, [workflowId, currentUserId]);

  useEffect(() => {
    setNotice("");
    setOpenAssignmentId(null);
    setPendingAction(null);
    load();
  }, [load]);

  async function afterSuccess(message) {
    setNotice(message);
    setOpenAssignmentId(null);
    setPendingAction(null);
    await load();
    onChanged?.();
  }

  if (!currentUserId) {
    return (
      <section className="detail-section">
        <h3>Actions</h3>
        <div className="state">Enter an "Acting as" user at the top of the page to see the actions available to that user.</div>
      </section>
    );
  }

  return (
    <section className="detail-section actions-panel">
      <h3>Actions for user #{currentUserId}</h3>

      {notice && <div className="state state--success">{notice}</div>}
      {loadError && <div className="state state--error">{loadError}</div>}
      {loading && <div className="state">Loading available actions...</div>}

      {!loading && !loadError && (
        <>
          <h4 className="subheading">My assignments</h4>
          {assignments.length === 0 ? (
            <p className="muted">This user has no open assignments on this workflow.</p>
          ) : (
            <div className="assignment-list">
              {assignments.map((a) => (
                <AssignmentCard
                  key={a.workflowParticipantId}
                  assignment={a}
                  currentUserId={currentUserId}
                  open={openAssignmentId === a.workflowParticipantId}
                  onOpen={() => setOpenAssignmentId(a.workflowParticipantId)}
                  onClose={() => setOpenAssignmentId(null)}
                  onDone={afterSuccess}
                />
              ))}
            </div>
          )}

          <h4 className="subheading">Workflow actions</h4>
          {actions.length === 0 ? (
            <p className="muted">No workflow-level actions are available to this user right now.</p>
          ) : (
            <div className="action-buttons">
              {actions.map((action) => (
                <button
                  key={action.transitionCode}
                  type="button"
                  className={`button${pendingAction?.transitionCode === action.transitionCode ? " button--primary" : ""}`}
                  disabled={!action.executable}
                  title={action.executable ? action.description : `${action.description} (not available from this screen)`}
                  onClick={() => setPendingAction(action)}
                >
                  {action.label}
                </button>
              ))}
            </div>
          )}

          {pendingAction && (
            <ActionPrompt
              key={pendingAction.transitionCode}
              action={pendingAction}
              workflowId={workflowId}
              currentUserId={currentUserId}
              onCancel={() => setPendingAction(null)}
              onDone={afterSuccess}
            />
          )}
        </>
      )}
    </section>
  );
}

function AssignmentCard({ assignment, currentUserId, open, onOpen, onClose, onDone }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const submit = assignment.screenCode ? SCREEN_SUBMIT[assignment.screenCode] : null;

  async function complete() {
    const what = (assignment.assignedActionLabel || "assignment").toLowerCase();
    if (!window.confirm(`Mark this ${what} as complete?`)) return;
    setBusy(true);
    setError("");
    try {
      await completeAssignment(assignment.workflowParticipantId, currentUserId);
      await onDone(`${assignment.assignedActionLabel} completed.`);
    } catch (e) {
      setError(e.message);
    } finally {
      setBusy(false);
    }
  }

  const due = formatDate(assignment.dueDateTime);

  return (
    <div className="assignment-card">
      <div className="detail-step-heading">
        <strong>Step {assignment.sequenceNumber}: {assignment.assignedActionLabel}</strong>
        <span className="status-pill">{assignment.assignmentStatus}</span>
      </div>
      {due && <p className="muted">Due {due}</p>}

      {!assignment.actionable && (
        <p className="muted">Waiting: this assignment becomes available when its step is active.</p>
      )}

      {assignment.actionable && !open && (
        <div className="form-actions">
          {assignment.screenCode && submit ? (
            <button type="button" className="button button--primary" onClick={onOpen}>
              {assignment.assignedActionLabel}...
            </button>
          ) : (
            <button type="button" className="button button--primary" disabled={busy} onClick={complete}>
              {busy ? "Saving..." : `Complete ${assignment.assignedActionLabel}`}
            </button>
          )}
        </div>
      )}

      {open && submit && (
        <MetadataForm
          screenCode={assignment.screenCode}
          submitLabel="Submit"
          onCancel={onClose}
          onSubmit={async (values) => {
            await submit(assignment, currentUserId, values);
            await onDone(`${assignment.assignedActionLabel} recorded.`);
          }}
        />
      )}

      {error && <div className="state state--error">{error}</div>}
    </div>
  );
}

/**
 * Renders exactly what the transition metadata asks for:
 *   RequiresReasonFlag       -> a reason box labelled with ReasonLabel
 *   ConfirmationRequiredFlag -> an explicit confirm step
 */
function ActionPrompt({ action, workflowId, currentUserId, onCancel, onDone }) {
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  async function run(event) {
    event?.preventDefault();
    setError("");
    if (action.requiresReason && !reason.trim()) {
      setError(`${action.reasonLabel || "Reason"} is required.`);
      return;
    }
    setBusy(true);
    try {
      await executeWorkflowAction(workflowId, action.transitionCode, currentUserId, reason.trim() || null);
      await onDone(`${action.label}: workflow is now ${action.targetStatusLabel}.`);
    } catch (e) {
      setError(e.fieldErrors?.reason || e.message);
    } finally {
      setBusy(false);
    }
  }

  // Nothing to collect and nothing to confirm: run immediately.
  useEffect(() => {
    if (!action.requiresReason && !action.confirmationRequired) run();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  return (
    <form className="action-prompt" onSubmit={run} noValidate>
      <p>
        <strong>{action.label}</strong> - {action.description}
      </p>
      <p className="muted">
        Status will change from {action.currentStatusCode} to {action.targetStatusLabel}.
      </p>

      {action.requiresReason && (
        <div className={`form-field${error ? " form-field--error" : ""}`}>
          <label htmlFor={`reason-${action.transitionCode}`}>
            {action.reasonLabel || "Reason"}<span className="required-mark" aria-hidden="true"> *</span>
          </label>
          <textarea
            id={`reason-${action.transitionCode}`}
            rows={3}
            maxLength={500}
            value={reason}
            onChange={(e) => { setReason(e.target.value); setError(""); }}
          />
        </div>
      )}

      {error && <small className="field-error">{error}</small>}

      <div className="form-actions">
        <button type="submit" className="button button--danger" disabled={busy}>
          {busy ? "Working..." : action.confirmationRequired ? `Confirm ${action.label}` : action.label}
        </button>
        <button type="button" className="button" onClick={onCancel} disabled={busy}>Back</button>
      </div>
    </form>
  );
}

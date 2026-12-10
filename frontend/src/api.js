const API_BASE_URL = import.meta.env.VITE_API_BASE_URL || "http://127.0.0.1:8000";

/**
 * Error thrown for any non-2xx response.
 * `fieldErrors` is set when the service rejected specific form fields
 * (detail = { fieldErrors: { fieldCode: message } }).
 */
export class ApiError extends Error {
  constructor(message, status, fieldErrors = null) {
    super(message);
    this.status = status;
    this.fieldErrors = fieldErrors;
  }
}

async function request(path, options = {}) {
  const response = await fetch(`${API_BASE_URL}${path}`, options);
  if (!response.ok) {
    let message = `Request failed (${response.status})`;
    let fieldErrors = null;
    try {
      const body = await response.json();
      const detail = body?.detail;
      if (typeof detail === "string") {
        message = detail;
      } else if (detail?.fieldErrors) {
        fieldErrors = detail.fieldErrors;
        message = Object.values(fieldErrors).join(" ");
      } else if (Array.isArray(detail)) {
        // FastAPI request-model validation errors
        message = detail.map((d) => d.msg).join(" ");
      } else if (detail) {
        message = JSON.stringify(detail);
      }
    } catch {}
    throw new ApiError(message, response.status, fieldErrors);
  }
  return response.json();
}

function post(path, body) {
  return request(path, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
}

function qs(params = {}) {
  const search = new URLSearchParams();
  Object.entries(params).forEach(([key, value]) => {
    if (value !== undefined && value !== null && value !== "") search.set(key, value);
  });
  const s = search.toString();
  return s ? `?${s}` : "";
}

const enc = encodeURIComponent;

// Dashboard + grid
export const getDashboardMetrics = () => request("/api/dashboard/daily");
export const getWorkflows = (params = {}) => request(`/api/workflows${qs(params)}`);
export const getWorkflowCount = (params = {}) => request(`/api/workflows/count${qs(params)}`);
export const getWorkflowDetail = (workflowId) => request(`/api/workflows/${workflowId}/detail`);

// Metadata
export const getIndicatorValues = (indicatorName) => request(`/api/indicators/${enc(indicatorName)}`);
export const getScreen = (screenCode) => request(`/api/screens/${enc(screenCode)}`);
export const validateScreen = (screenCode, values) => post(`/api/screens/${enc(screenCode)}/validate`, values);

// Audit trail (vw_AuditGrid + history-table snapshots)
export const getAuditChanges = (params = {}) => request(`/api/audit${qs(params)}`);
export const getAuditSnapshot = (entity, entityId, at) =>
  request(`/api/audit/${enc(entity)}/${entityId}/as-of${qs({ at })}`);

// Simulated signed-in user
export const getUser = (userId) => request(`/api/users/${userId}`);

// Workflow actions (rendered from transition metadata)
export const getWorkflowActions = (workflowId, userId) =>
  request(`/api/workflows/${workflowId}/actions${qs({ userId })}`);
export const executeWorkflowAction = (workflowId, transitionCode, currentUserId, reason) =>
  post(`/api/workflows/${workflowId}/actions/${enc(transitionCode)}`, { currentUserId, reason });

// Participant assignments
export const getWorkflowAssignments = (workflowId, userId) =>
  request(`/api/workflows/${workflowId}/assignments${qs({ userId })}`);
export const completeAssignment = (participantId, currentUserId) =>
  post(`/api/assignments/${participantId}/complete`, { currentUserId });
export const recordApproval = (participantId, body) => post(`/api/assignments/${participantId}/approval`, body);
export const recordSignature = (participantId, body) => post(`/api/assignments/${participantId}/signature`, body);

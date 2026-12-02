const API_BASE_URL = import.meta.env.VITE_API_BASE_URL || "http://127.0.0.1:8000";

async function request(path) {
  const response = await fetch(`${API_BASE_URL}${path}`);
  if (!response.ok) {
    let message = `Request failed (${response.status})`;
    try {
      const body = await response.json();
      if (body?.detail) message = typeof body.detail === "string" ? body.detail : JSON.stringify(body.detail);
    } catch {}
    throw new Error(message);
  }
  return response.json();
}

function qs(params = {}) {
  const search = new URLSearchParams();
  Object.entries(params).forEach(([key, value]) => {
    if (value !== undefined && value !== null && value !== "") search.set(key, value);
  });
  return search.toString();
}

export const getDashboardMetrics = () => request("/api/dashboard/daily");
export const getWorkflows = (params = {}) => request(`/api/workflows${qs(params) ? `?${qs(params)}` : ""}`);
export const getWorkflowCount = (params = {}) => request(`/api/workflows/count${qs(params) ? `?${qs(params)}` : ""}`);

export function getWorkflowDetail(workflowId) {
  return request(`/api/workflows/${workflowId}/detail`);
}

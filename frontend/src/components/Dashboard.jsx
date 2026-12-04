import { useCallback, useEffect, useState } from "react";
import { getDashboardMetrics, getWorkflowCount, getWorkflows, getWorkflowDetail } from "../api";
import MetricCard from "./MetricCard";
import WorkflowFilters from "./WorkflowFilters";
import WorkflowGrid from "./WorkflowGrid";
import WorkflowDetail from "./WorkflowDetail";

const PAGE_SIZE = 20;

export default function Dashboard({ currentUserId, onActAs }) {
  const [metrics, setMetrics] = useState([]);
  const [metricsLoading, setMetricsLoading] = useState(true);
  const [metricsError, setMetricsError] = useState("");
  const [draftFilters, setDraftFilters] = useState({});
  const [appliedFilters, setAppliedFilters] = useState({});
  const [selectedMetricCode, setSelectedMetricCode] = useState(null);
  const [rows, setRows] = useState([]);
  const [total, setTotal] = useState(null);
  const [nextCursor, setNextCursor] = useState(null);
  const [hasMore, setHasMore] = useState(false);
  const [gridLoading, setGridLoading] = useState(false);
  const [gridError, setGridError] = useState("");
  const [selectedWorkflowId, setSelectedWorkflowId] = useState(null);
  const [workflowDetail, setWorkflowDetail] = useState([]);
  const [workflowOwner, setWorkflowOwner] = useState(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState("");

  const loadMetrics = useCallback(() => {
    return getDashboardMetrics()
      .then((data) => { setMetrics(data.metrics || []); setMetricsError(""); })
      .catch((e) => setMetricsError(e.message))
      .finally(() => setMetricsLoading(false));
  }, []);

  useEffect(() => { loadMetrics(); }, [loadMetrics]);

  const loadFirstPage = useCallback(async (filters) => {
    try {
      setGridLoading(true); setGridError("");
      const [page, count] = await Promise.all([
        getWorkflows({ ...filters, limit: PAGE_SIZE, sort: "startDesc" }),
        getWorkflowCount(filters),
      ]);
      setRows(page.items || []);
      setNextCursor(page.nextCursor || null);
      setHasMore(Boolean(page.hasMore));
      setTotal(count.count ?? 0);
    } catch (e) {
      setGridError(e.message); setRows([]); setTotal(null); setNextCursor(null); setHasMore(false);
    } finally { setGridLoading(false); }
  }, []);

  useEffect(() => { loadFirstPage(appliedFilters); }, [appliedFilters, loadFirstPage]);

  async function loadMore() {
    if (!nextCursor || gridLoading) return;
    try {
      setGridLoading(true); setGridError("");
      const page = await getWorkflows({ ...appliedFilters, limit: PAGE_SIZE, sort: "startDesc", cursor: nextCursor });
      setRows((current) => [...current, ...(page.items || [])]);
      setNextCursor(page.nextCursor || null);
      setHasMore(Boolean(page.hasMore));
    } catch (e) { setGridError(e.message); }
    finally { setGridLoading(false); }
  }

  async function openWorkflowDetail(workflowId, { quiet = false } = {}) {
    try {
      setSelectedWorkflowId(workflowId);
      if (!quiet) setDetailLoading(true);
      setDetailError("");

      const data = await getWorkflowDetail(workflowId);

      setWorkflowDetail(data.rows || []);
      setWorkflowOwner(data.owner || null);
    } catch (error) {
      setDetailError(error.message);
      setWorkflowDetail([]);
      setWorkflowOwner(null);
    } finally {
      setDetailLoading(false);
    }
  }

  // After a workflow action: the metrics, the grid and the open detail
  // are all re-read from the database rather than patched locally.
  function refreshAfterAction() {
    loadMetrics();
    loadFirstPage(appliedFilters);
    if (selectedWorkflowId) openWorkflowDetail(selectedWorkflowId, { quiet: true });
  }

  function closeWorkflowDetail() {
    setSelectedWorkflowId(null);
    setWorkflowDetail([]);
    setDetailError("");
  }

  function handleMetricClick(metric) {
    const drilldown = metric.drilldown || {};
    setSelectedMetricCode(metric.code);
    setDraftFilters(drilldown);
    setAppliedFilters(drilldown);
  }

  function applyManualFilters() {
    setSelectedMetricCode(null);
    setAppliedFilters({ ...draftFilters });
  }

  function resetFilters() {
    setSelectedMetricCode(null);
    setDraftFilters({});
    setAppliedFilters({});
  }

  return (
    <div className="dashboard">
      <section>
        <div className="section-heading"><div><h2>Daily Operations</h2><p>Select a metric to drill into its matching workflows.</p></div></div>
        {metricsError && <div className="state state--error">{metricsError}</div>}
        <div className="metrics-grid">
          {metricsLoading
            ? Array.from({ length: 6 }).map((_, i) => <div className="metric-card metric-card--skeleton" key={i} />)
            : metrics.map((metric) => <MetricCard key={metric.code} metric={metric} active={selectedMetricCode === metric.code} onClick={handleMetricClick} />)}
        </div>
      </section>
      <section>
        <div className="section-heading"><div><h2>Search Workflows</h2><p>Manual filters use the same paged endpoint as dashboard drill-down.</p></div></div>
        <WorkflowFilters filters={draftFilters} onChange={setDraftFilters} onApply={applyManualFilters} onReset={resetFilters} />
      </section>
      <WorkflowGrid rows={rows} total={total} loading={gridLoading} error={gridError} hasMore={hasMore} onLoadMore={loadMore} onSelectWorkflow={openWorkflowDetail} />
      <WorkflowDetail
        workflowId={selectedWorkflowId}
        rows={workflowDetail}
        owner={workflowOwner}
        loading={detailLoading}
        error={detailError}
        onClose={closeWorkflowDetail}
        currentUserId={currentUserId}
        onActAs={onActAs}
        onChanged={refreshAfterAction}
      />
    </div>
  );
}

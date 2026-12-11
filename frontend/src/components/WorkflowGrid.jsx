import { useEffect, useState } from "react";

const DEFAULT_PAGE_SIZE = 25;
const PAGE_SIZE_OPTIONS = [25, 50, 100, 200];

function formatDate(value) {
  if (!value) return "—";

  const d = new Date(value);

  return Number.isNaN(d.getTime())
    ? value
    : d.toLocaleString();
}

export default function WorkflowGrid({
  rows,
  total,
  loading,
  error,
  hasMore,
  onLoadMore,
  onSelectWorkflow,
}) {
  const [pageSize, setPageSize] =
    useState(DEFAULT_PAGE_SIZE);

  const [pageIndex, setPageIndex] =
    useState(0);

  // Whenever the result set changes substantially
  // (for example, filters are reapplied), make sure
  // the current page is still valid.
  useEffect(() => {
    const maxPage =
      Math.max(
        0,
        Math.ceil(rows.length / pageSize) - 1
      );

    if (pageIndex > maxPage) {
      setPageIndex(maxPage);
    }
  }, [rows.length, pageSize, pageIndex]);

  // Changing page size should restart at page 1.
  function handlePageSizeChange(event) {
    setPageSize(
      Number(event.target.value)
    );

    setPageIndex(0);
  }

  const startIndex =
    pageIndex * pageSize;

  const endIndex =
    startIndex + pageSize;

  const visibleRows =
    rows.slice(startIndex, endIndex);

  const hasLoadedNextPage =
    endIndex < rows.length;

  const canGoNext =
    hasLoadedNextPage || hasMore;

  async function goNext() {
    if (loading || !canGoNext) {
      return;
    }

    // We already have enough rows locally to show
    // the next UI page.
    if (hasLoadedNextPage) {
      setPageIndex(
        (current) => current + 1
      );

      return;
    }

    // We reached the end of the rows already loaded
    // by the frontend, but the backend says more exist.
    //
    // Reuse the existing cursor-based onLoadMore().
    if (hasMore && onLoadMore) {
      const previousLength =
        rows.length;

      await onLoadMore();

      /*
       * onLoadMore updates rows in the parent.
       *
       * Move to the next UI page. Once React receives
       * the newly appended rows, visibleRows will show
       * that next group.
       */
      if (
        total === null ||
        previousLength < total
      ) {
        setPageIndex(
          (current) => current + 1
        );
      }
    }
  }

  function goPrevious() {
    if (
      loading ||
      pageIndex === 0
    ) {
      return;
    }

    setPageIndex(
      (current) => current - 1
    );
  }

  if (error) {
    return (
      <div className="state state--error">
        {error}
      </div>
    );
  }

  if (
    !loading &&
    rows.length === 0
  ) {
    return (
      <div className="state">
        No workflows matched the current filters.
      </div>
    );
  }

  const firstShown =
    visibleRows.length > 0
      ? startIndex + 1
      : 0;

  const lastShown =
    startIndex + visibleRows.length;

  return (
    <section className="grid-panel">
      <div className="grid-heading">
        <div>
          <h2>
            Workflow Detail Grid
          </h2>

          <p>
            {total === null
              ? "Loading total..."
              : `${total.toLocaleString()} matching workflow${
                  total === 1
                    ? ""
                    : "s"
                }`}
          </p>
        </div>
      </div>

      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Workflow</th>
              <th>Document</th>
              <th>Status</th>
              <th>Purpose</th>
              <th>Owner</th>
              <th>Started</th>
              <th>Expiration</th>
            </tr>
          </thead>

          <tbody>
            {visibleRows.map(
              (row) => (
                <tr
                  key={row.WorkflowID}
                  className="workflow-row"
                  onClick={() =>
                    onSelectWorkflow(
                      row.WorkflowID
                    )
                  }
                >
                  <td>
                    #{row.WorkflowID}
                  </td>

                  <td>
                    {row.DocumentTitle}
                  </td>

                  <td>
                    <span className="status-pill">
                      {row.WorkflowStatusName ||
                        row.WorkflowStatusCode}
                    </span>
                  </td>

                  <td>
                    {row.WorkflowPurposeName ||
                      row.WorkflowPurposeCode ||
                      "—"}
                  </td>

                  <td>
                    {row.OwnerName ||
                      `User ${row.OwnerUserID}`}
                  </td>

                  <td>
                    {formatDate(
                      row.StartDateTime
                    )}
                  </td>

                  <td>
                    {formatDate(
                      row.ExpirationDateTime
                    )}
                  </td>
                </tr>
              )
            )}
          </tbody>
        </table>
      </div>

      <div className="grid-footer">
        <span>
          {visibleRows.length > 0
            ? `Showing ${firstShown}–${lastShown}`
            : "Showing 0"}

          {total !== null
            ? ` of ${total}`
            : ""}
        </span>

        <div className="pagination-controls">
          <label htmlFor="workflow-page-size">
            Rows per page{" "}

            <select
              id="workflow-page-size"
              value={pageSize}
              onChange={
                handlePageSizeChange
              }
              disabled={loading}
            >
              {PAGE_SIZE_OPTIONS.map(
                (size) => (
                  <option
                    key={size}
                    value={size}
                  >
                    {size}
                  </option>
                )
              )}
            </select>
          </label>

          <button
            type="button"
            className="button"
            onClick={goPrevious}
            disabled={
              loading ||
              pageIndex === 0
            }
          >
            Previous
          </button>

          <button
            type="button"
            className="button button--primary"
            onClick={goNext}
            disabled={
              loading ||
              !canGoNext
            }
          >
            {loading
              ? "Loading..."
              : "Next"}
          </button>
        </div>
      </div>
    </section>
  );
}
# Data Warehouse Design

## 1. Purpose

The Operational Data Store (ODS) is the portal's live MySQL database. It is normalized for transactions: creating documents, advancing workflow steps, and enforcing integrity rules on individual records. Running large historical aggregations against it would compete with the live application and require complex multi-table joins.

The data warehouse is a separate, read-only copy of the data reshaped for analysis. It answers questions such as:

* How many workflows were started, completed, rejected, cancelled, or expired per month?
* Which organizations have the highest completion rate or the longest cycle times?
* How many active workflows are overdue?

Data moves in one direction:

```
MySQL ODS -> ETL (Python) -> Parquet files + DuckDB (warehouse) -> MySQL reporting DB -> dashboard / BI queries
```

## 2. Technology

| Layer | Choice |
|---|---|
| Columnar storage | Apache Parquet files on local disk |
| Analytical query engine | DuckDB, with views defined over the Parquet files |
| ETL control and staging | MySQL database `document_portal_etl` |
| Reporting output | MySQL database `document_portal_reporting` |

**Why Parquet + DuckDB**

* **Columnar:** Parquet stores data by column, so an analytical query reads only the columns it needs and compresses well.
* **No infrastructure:** DuckDB runs inside the Python process and keeps its catalog in a single local file. Nothing to install on a server and no cost.
* **Standard SQL over files:** DuckDB queries Parquet directly, so no separate ingestion service is needed.

**Alternatives considered**

* **Snowflake / BigQuery:** true columnar warehouses, but they require cloud accounts, billing, and network access outside the course environment.
* **MySQL InnoDB:** already in use, but row-oriented and optimized for single-record lookups and updates rather than large column scans.

## 3. Fact Tables and Grain

The model is a star schema with two fact tables. Each has its own grain so that measures are never double-counted.

| Fact table | Grain (one row per...) | Answers |
|---|---|---|
| `fact_workflow_event` | `AuditLog` record | Activity over time: initiations, approvals, rejections, signatures, completions |
| `fact_workflow` | `Workflow` | Outcomes, end-to-end duration, overdue status |

**`fact_workflow_event` columns:** `EventKey`, `SourceAuditLogID`, `WorkflowID`, `DateKey`, `UserKey`, `DocumentKey`, `PurposeKey`, `EventTypeKey`, `EventDateTime`, `EventCount` (always 1).

**`fact_workflow` columns:** `WorkflowID`, `StartDateKey`, `CompletionDateKey`, `OwnerUserKey`, `DocumentKey`, `PurposeKey`, `StatusKey`, `IsCompleted`, `IsRejected`, `IsCancelled`, `IsExpired`, `IsOverdue`, `HoursToComplete`, `ParticipantCount`.

## 4. Dimensions

| Dimension | Describes | Key attributes |
|---|---|---|
| `dim_date` | Calendar day | `DateKey` (YYYYMMDD), date, year, quarter, month, day of week |
| `dim_user` | Portal user | `UserID`, full name, `Organization` |
| `dim_document` | Document | `DocumentID`, title, classification |
| `dim_workflow_purpose` | Workflow type | code, display name (e.g. Review, Approval, Signature, Full) |
| `dim_workflow_status` | Workflow lifecycle state | code, display name (Active, Completed, Rejected, Cancelled, Expired) |
| `dim_event_type` | Audit action | code (e.g. `WORKFLOW_INITIATED`, `APPROVAL_RECORDED`) |

`dim_user.Organization` (from `User.OrganizationalAffiliation`) is the main slicing attribute, playing the role that "region" plays in a sales warehouse. The sample data contains five organizations.

`fact_workflow` references `dim_date` twice (start date and completion date), a standard "role-playing" dimension.

## 5. Keys

* **Surrogate keys:** each dimension has its own warehouse-assigned integer key (e.g. `UserKey`). The original ODS ID (e.g. `UserID`) is kept as a separate column for lookups and traceability back to the source.
* **Unknown member (`-1`):** every dimension contains a row with key `-1` labeled "Unknown". When a source value is `NULL` or cannot be matched (for example, `AuditLog.ActorUserID` on a system-triggered event), the fact row points to `-1`. Fact foreign keys are therefore never `NULL`, and inner joins never silently drop rows.

## 6. Dimension History

All dimensions use **Slowly Changing Dimension (SCD) Type 1**: when a source attribute changes, the dimension row is overwritten with the current value.

* **Effect:** if a user moves from Organization A to Organization B, all of that user's past workflows and events are reported under Organization B.
* **Justification:** organization and document changes are rare in this domain, and Type 1 keeps key management and queries simple. Type 2 (versioned rows with effective dates) is the documented upgrade path if historical attribution becomes a requirement.

Because dimensions are small (hundreds to low thousands of rows), they are fully rebuilt on every ETL run.

## 7. Incremental Load

Facts are loaded incrementally during the day rather than rebuilt each run.

1. **Watermark:** the ETL stores the highest `AuditLogID` it has loaded in an `ETLRun` table in `document_portal_etl`. `AuditLog` is append-only, so any ID above the watermark is a new event.
2. **Overlap and de-duplication:** each run re-reads from `watermark - 500` to catch rows from transactions that committed late, then skips any `SourceAuditLogID` already in the warehouse. Re-running a load therefore never creates duplicates.
3. **Validation:** rows that fail checks (e.g. an unresolvable `WorkflowID`) are written to an `ETLReject` table with a reason instead of being loaded.
4. **Workflow facts:** any workflow that received new events is recomputed in `fact_workflow`, since its status, completion time, or overdue flag may have changed.
5. **Run record:** each run logs start/end time, rows read, loaded, and rejected, the new watermark, and success or failure in `ETLRun`.

## 8. Storage Layout

Fact data is written as Parquet, partitioned by year and month of the event date:

```
warehouse/data/
  warehouse.duckdb
  fact_workflow_event/year=2026/month=12/run_<RunID>.parquet
  fact_workflow/...
  dim_*.parquet
```

Each run writes new files and never modifies earlier ones. Queries filtered by date read only the matching folders. The `warehouse/data/` folder is generated output and is excluded from git.

## 9. Measures

| Measure | Definition |
|---|---|
| Workflows started | Count of `fact_workflow` rows by `StartDateKey` |
| Workflows completed / rejected / cancelled / expired | Sum of the matching `Is*` flag |
| Completion rate | Completed / (Completed + Rejected + Cancelled + Expired) |
| Average hours to complete | Average `HoursToComplete` over completed workflows |
| Overdue workflows | Sum of `IsOverdue` |
| Event volume | Sum of `EventCount` by month, organization, or event type |

## 10. Source-to-Target Mapping

| Target | Source | Rule |
|---|---|---|
| `dim_user.UserID` | `User.UserID` | Copy |
| `dim_user.FullName` | `User.FirstName`, `User.LastName` | `FirstName + ' ' + LastName` |
| `dim_user.Organization` | `User.OrganizationalAffiliation` | `NULL` becomes `'Unassigned'` |
| `dim_document.DocumentID`, `Title` | `Document.DocumentID`, `Document.Title` | Copy |
| `dim_document.Classification` | `Document.ClassificationID` | Look up `ReferenceData.DisplayName` |
| `dim_workflow_purpose`, `dim_workflow_status` | `ReferenceData` where `DomainName` is `WORKFLOW_PURPOSE_TYPE` / `WORKFLOW_STATUS` | Copy `Code` and `DisplayName` |
| `dim_event_type.EventType` | `AuditLog.EventType` | Distinct values (e.g. `WORKFLOW_INITIATED`, `APPROVAL_RECORDED`, `SIGNATURE_RECORDED`, `WORKFLOW_COMPLETED`) |
| `fact_workflow_event.SourceAuditLogID` | `AuditLog.AuditLogID` | Copy; drives the watermark |
| `fact_workflow_event.DateKey` | `AuditLog.EventDateTime` | Format as `YYYYMMDD` integer |
| `fact_workflow_event.UserKey` | `AuditLog.ActorUserID` | Look up in `dim_user`; `NULL` becomes `-1` |
| `fact_workflow_event.EventTypeKey` | `AuditLog.EventType` | Look up in `dim_event_type` |
| `fact_workflow_event.WorkflowID` | `AuditLog.AffectedRecordType` + `AffectedRecordID` | `Workflow`: the ID itself. `WorkflowParticipant`: participant -> `WorkflowStep.WorkflowID`. `ApprovalDecision` / `Signature`: decision or signature -> participant -> step -> workflow. Unresolvable rows go to `ETLReject` |
| `fact_workflow_event.DocumentKey`, `PurposeKey` | Resolved `Workflow.DocumentID`, `Workflow.WorkflowPurposeTypeID` | Look up in `dim_document` / `dim_workflow_purpose` |
| `fact_workflow.StartDateKey` / `CompletionDateKey` | `Workflow.StartDateTime` / `Workflow.CompletionDateTime` | Format as `YYYYMMDD`; `NULL` becomes `-1` |
| `fact_workflow.OwnerUserKey` | `Document.OwnerUserID` (via `Workflow.DocumentID`) | Look up in `dim_user`; missing becomes `-1` |
| `fact_workflow.StatusKey` | `Workflow.WorkflowStatusID` | Look up in `dim_workflow_status` |
| `fact_workflow.Is*` flags | `Workflow.WorkflowStatusID` | 1 when the status code matches (`COMPLETED`, `REJECTED`, `CANCELLED`, `EXPIRED`), else 0 |
| `fact_workflow.HoursToComplete` | `Workflow.CompletionDateTime - StartDateTime` | Elapsed hours; `NULL` if not completed |
| `fact_workflow.IsOverdue` | `Workflow.ExpirationDateTime`, status | 1 when status is `ACTIVE` and expiration is before the load time |
| `fact_workflow.ParticipantCount` | `WorkflowParticipant` via `WorkflowStep` | Count of participants on the workflow |

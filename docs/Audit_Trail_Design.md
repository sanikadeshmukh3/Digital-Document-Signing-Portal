# Audit Trail Design (Temporal History Tables)

## 1. Purpose

This document describes how the Digital Document Signing Portal meets the
Audit Trail requirement:

1. Each core table has a matching history table that stores every version of
   every record.
2. Each version carries its validity period (`ValidFrom` / `ValidTo`) and who
   made the change.
3. One denormalized grid view across the history tables returns one row per
   attribute-change event.
4. One query screen on that grid lets a user pick a record and see every
   change to it, across all of its tables, as one timeline.

The existing `AuditLog` table is not replaced. `AuditLog` records business
events (for example, "workflow cancelled"). The history tables record data
state (what each row looked like, and for which period).

## 2. Justification

The portal's main records change state many times during their lives. A
workflow moves from PENDING to ACTIVE to COMPLETED or CANCELLED, while its
steps and participants are activated, completed or cancelled. A document
version is locked and changes status when a workflow finalizes it. Disputes
and compliance questions in an e-signing system are about exactly these
states, for example "Was this version already locked when the participant
signed?" or "Who cancelled this workflow, and what did it look like before?".
A generic event log stores those facts as free text, so the state at a past
moment has to be pieced together by hand. A per-table history keeps typed
columns. Each table's history can be queried on its own with ordinary SQL, and
the as-of query rebuilds a record's exact state at any moment. The design
also grows one table at a time: auditing a new table means adding one history
table and its triggers, with no change to the others.

## 3. Scope: Which Tables Are Audited

| Table | Changes after insert? | History table |
|---|---|---|
| `Document` | Yes (title, description, owner, classification, lifecycle status) | `DocumentHistory` |
| `DocumentVersion` | Yes (version status, lock time) | `DocumentVersionHistory` |
| `Workflow` | Yes (status, start/completion/cancellation/expiration) | `WorkflowHistory` |
| `WorkflowStep` | Yes (status, activation/completion) | `WorkflowStepHistory` |
| `WorkflowParticipant` | Yes (assignment status, activation/completion) | `WorkflowParticipantHistory` |
| `Signature` | No | Not audited (see below) |
| `ApprovalDecision` | No | Not audited (see below) |

`Signature` and `ApprovalDecision` are immutable event records. The database
already blocks UPDATE and DELETE on them with the triggers
`trg_Signature_PreventUpdate`, `trg_Signature_PreventDelete`,
`trg_ApprovalDecision_PreventUpdate` and `trg_ApprovalDecision_PreventDelete`.
A record that can never change has only one version, which the table itself
already stores. Its creation also appears in the audit timeline through the
`WorkflowParticipant` status change that the same procedure makes.

Reference, security and configuration tables (`ReferenceData`, `User`,
`Role`, metadata tables) are not core business records and are out of scope.

## 4. History Table Structure

Each history table mirrors **every** column of its source table. It then adds
the temporal metadata columns:

| Column | Type | Meaning |
|---|---|---|
| `HistoryID` | `BIGINT UNSIGNED AUTO_INCREMENT` PK | Version sequence; breaks ties when timestamps are equal |
| *all source columns* | same types as the source | The full snapshot of the row for this version |
| `ValidFrom` | `DATETIME(6) NOT NULL` | When this version became true |
| `ValidTo` | `DATETIME(6) NULL` | When it stopped being true; `NULL` = current version |
| `ChangeType` | `VARCHAR(10) NOT NULL` | `INSERT`, `UPDATE`, `DELETE` or `BASELINE` (section 6) |
| `ChangedByUserID` | `BIGINT UNSIGNED NULL` | The portal user who caused the change |
| `ChangedByDbLogin` | `VARCHAR(288) NOT NULL` | The database login that ran the write (`USER()`) |

Rules:

- The mirrored columns have **no** foreign keys, UNIQUE constraints or CHECK
  constraints. History must keep any value that was ever valid, even if the
  rules or the referenced rows change later.
- `ValidFrom` uses microsecond precision (`DATETIME(6)`, `NOW(6)`), and the
  timestamp comes from the database clock. `HistoryID` gives a total order
  when two versions share a timestamp.
- Index: `(SourcePrimaryKey, ValidFrom, HistoryID)` supports the record
  timeline and the as-of query.
- A CHECK enforces `ValidTo IS NULL OR ValidTo >= ValidFrom` and the allowed
  `ChangeType` values.

## 5. Capture: Triggers

Every audited table gets three `AFTER` triggers. They run inside the same
statement, and therefore the same transaction, as the change itself. If the
change rolls back, so does its history. If the history write fails, the
change fails.

| Event | Trigger action |
|---|---|
| `AFTER INSERT` | Insert version 1: the `NEW` row, `ChangeType = 'INSERT'`, `ValidTo = NULL` |
| `AFTER UPDATE` | 1) Set `ValidTo = now` on the current version (`ValidTo IS NULL`). 2) Insert the `NEW` row as the new current version, `ChangeType = 'UPDATE'` |
| `AFTER DELETE` | 1) Close the current version. 2) Insert a tombstone: the `OLD` row, `ChangeType = 'DELETE'`, `ValidFrom = ValidTo = now` |

Notes:

- The tombstone's validity period is empty (`ValidFrom = ValidTo`), so an
  as-of query after the delete correctly finds no version. The timeline still
  shows who deleted the row. Deletes are rare in this system, because foreign
  keys are `ON DELETE RESTRICT` and finalized records are protected. The
  triggers still handle them, so a hard delete is never invisible.
- All foreign keys are `RESTRICT`, so there are no cascaded deletes. This
  matters because MySQL does not fire triggers for cascaded foreign-key
  actions.
- Changes that existing triggers make (for example,
  `trg_Workflow_TerminalCascade` cancelling steps and participants) are
  ordinary `UPDATE` statements. They fire the history triggers too, so they
  are captured.
- `AFTER UPDATE` writes a new version only if at least one mirrored column
  changed (null-safe comparison with `<=>`). A statement that touches a row
  without changing it adds no empty version.

### 5.1 Who made the change

MySQL only sees the connection's login (for example `portal_app_svc`), not
the portal user. The application passes the user in a session variable:

1. Every API write already goes through `db.call_procedure`. Before it calls
   the procedure, that function runs `SET @audit_user_id = <acting user id>`
   on the same connection. Each call opens its own connection, so the value
   cannot leak into another request.
2. The triggers store `@audit_user_id` in `ChangedByUserID` and `USER()`
   in `ChangedByDbLogin`. `USER()` is used rather than `CURRENT_USER()`,
   because inside a trigger `CURRENT_USER()` returns the trigger's definer
   (the build login), not the login that made the change.
3. SQL demo scripts and batch calls (for example `sp_expire_workflows`) set
   `@audit_user_id` themselves before they make changes.

Every version therefore records which login wrote it. When the write came
through the application, the version also records which portal user caused
it. `tests/test_audit.py` checks this end to end: a write through the API
produces a history row whose `ChangedByUserID` is the acting portal user
and whose `ChangedByDbLogin` is the application login.

### 5.2 Append-only protection

History is append-only, and the database enforces it:

- A `BEFORE UPDATE` trigger on each history table allows only one change:
  setting `ValidTo` on a version where it is still `NULL` (closing it). Any
  other update raises an error (`SIGNAL SQLSTATE '45000'`).
- A `BEFORE DELETE` trigger on each history table rejects every delete.
- No role is granted INSERT, UPDATE or DELETE on a history table. Only the
  capture triggers write to them.

## 6. Baseline for Existing Rows

The triggers only see changes made after they are created. Rows that already
exist (seed and scale data) get one starting version in a dedicated
migration:

- One row per existing record, copying its current values.
- `ChangeType = 'BASELINE'`, `ValidFrom` = the migration time,
  `ChangedByUserID = NULL`, and `ChangedByDbLogin` = the build login.
- The migration time is used, not `CreatedDateTime`. The current values were
  not necessarily the values at creation, so back-dating them would be false.
  `BASELINE` states honestly that history begins at this point.
- `INSERT … SELECT … WHERE NOT EXISTS (history row for this ID)` makes the
  step idempotent. Re-running it does not duplicate rows.

## 7. Temporal Queries

Demonstrated in the demo script for a single workflow:

```sql
-- Full life of one record
SELECT * FROM WorkflowHistory
WHERE WorkflowID = ? ORDER BY ValidFrom, HistoryID;

-- The record as of a past moment
SELECT * FROM WorkflowHistory
WHERE WorkflowID = ?
  AND ValidFrom <= ?
  AND (ValidTo IS NULL OR ValidTo > ?);

-- Current version only
SELECT * FROM WorkflowHistory
WHERE WorkflowID = ? AND ValidTo IS NULL;
```

## 8. The Audit Grid View: `vw_AuditGrid`

One view, one row per attribute change, across all five history tables.

### 8.1 How it is built

For each history table:

1. `LAG(column) OVER (PARTITION BY <PK> ORDER BY ValidFrom, HistoryID)`
   places each version's previous value beside its current value.
2. One `UNION ALL` branch per audited attribute keeps only the rows where the
   value changed: `NOT (old_value <=> new_value)`. MySQL's `<=>` is the
   null-safe comparison, so a change from or to `NULL` counts as a change.
3. The branches for all five tables are combined with `UNION ALL`.

`INSERT` and `BASELINE` versions have no previous version, so they show the
old value as `NULL` (displayed as "(new)"). Status and type columns that
store a `ReferenceData` ID are joined to `ReferenceData`, so the grid shows
`ACTIVE → COMPLETED` rather than `12 → 14`.

### 8.2 Audited attributes

The primary key, `CreatedDateTime` and `UpdatedDateTime` are excluded,
because they are identity or bookkeeping fields, not business changes.
Columns that never change after insert (for example
`Workflow.InitiatorUserID` and `WorkflowStep.SequenceNumber`) are also left
out of the grid. They are still kept in every history snapshot.

Names in the grid's `AttributeName` column (a name without "ID" is shown as
its `ReferenceData` code):

| Table | Attributes |
|---|---|
| Document | Title, BusinessDescription, OwnerUserID, Classification, LifecycleStatus |
| DocumentVersion | EffectiveInformation, VersionStatus, LockedDateTime |
| Workflow | DocumentVersionID, WorkflowStatus, StartDateTime, CompletionDateTime, CancellationDateTime, CancellationReason, ExpirationDateTime |
| WorkflowStep | StepStatus, ActivationDateTime, CompletionDateTime, DueDateTime |
| WorkflowParticipant | AssignmentStatus, ActivationDateTime, CompletionDateTime, DueDateTime |

In SQL, each table's attributes are listed once in a `JOIN LATERAL` block of
`UNION ALL` branches, one branch per attribute.

### 8.3 Columns

| Column | Meaning |
|---|---|
| `EventDateTime` | `ValidFrom` of the version that made the change |
| `HistoryID` | Points back to the full snapshot row |
| `EntityName` | `DOCUMENT`, `DOCUMENT_VERSION`, `WORKFLOW`, `WORKFLOW_STEP`, `WORKFLOW_PARTICIPANT` |
| `EntityID` | Primary key of the changed record |
| `WorkflowID` | The workflow the record belongs to (NULL for documents) |
| `DocumentID` | The document the record belongs to |
| `AttributeName` | The column that changed |
| `OldValue` / `NewValue` | Before and after, as text (codes, not IDs) |
| `ChangeType` | INSERT / UPDATE / DELETE / BASELINE |
| `ChangedByUserID`, `ChangedByName` | The portal user |
| `ChangedByDbLogin` | The database login |

`WorkflowID` and `DocumentID` make the cross-table timeline possible. A
search for workflow 42 returns the changes to the workflow and to its steps
and participants. A search for document 7 returns the changes to the
document, its versions, and its workflows with their steps and participants.

Default order: `EventDateTime, HistoryID, AttributeName`.

## 9. Application Service

| Endpoint | Returns |
|---|---|
| `GET /api/audit` | Grid rows. Filters: `entity`, `entityId`, `workflowId`, `documentId`, `changedBy`, `from`, `to`. Keyset paging, following the existing `/api/workflows` pattern |
| `GET /api/audit/{entity}/{id}/as-of?at=` | The full snapshot of one record at a moment (section 7, query 2) |

Both endpoints use whitelisted filters and bound parameters only. Unknown
filters return HTTP 400.

## 10. GUI: Audit Trail Screen

One screen, two parts:

- **Search:** table dropdown, record ID, date range and user filters. Each
  filter maps to one `WHERE` condition on `vw_AuditGrid`. The results are the
  grid rows: time, table, record, attribute, old → new, changed by. An empty
  result shows "No changes found for WORKFLOW 42 in this range."
- **Record detail:** selecting a row opens:
  - a *timeline* of that record's changes, from the grid
  - a *snapshot* of the full record at a chosen moment, from the history
    table through the as-of endpoint

## 11. Security

| Role | Access |
|---|---|
| `document_portal_app` | `SELECT` on `vw_AuditGrid` and the five history tables, used by the audit screen and the snapshot endpoint |
| `document_portal_auditor` | `SELECT` on `vw_AuditGrid` and the five history tables |
| `document_portal_admin` | `SELECT` only. No role can write history directly |

## 12. Verification

| Check | Where |
|---|---|
| The history tables, triggers and view exist | Validation SQL |
| Each history table has every column of its source table (detects a column added to a source but not to its history) | Validation SQL (`information_schema` comparison) |
| INSERT creates version 1; UPDATE closes the old version and opens a new one; DELETE writes a tombstone | Demo SQL |
| `ChangedByUserID` matches `@audit_user_id`; `ChangedByDbLogin` is set | Demo SQL |
| UPDATE (other than closing a version) and DELETE on a history table fail | Demo SQL |
| An unchanged update writes no version | Demo SQL |
| Every existing row has exactly one BASELINE version, and re-running the baseline adds none | Validation SQL |
| Exactly one current version (`ValidTo IS NULL`) per live record | Validation SQL |
| The grid shows one row per changed attribute, in time order; NULL → value counts as a change | Demo SQL |
| As-of returns the correct version at a past moment | Demo SQL + pytest |
| The app role cannot INSERT, UPDATE or DELETE history | Demo SQL (expects error 1142) |
| The API filters, paging, 400 on unknown filters, and as-of work | pytest |

### 12.1 Measured performance

`vw_AuditGrid` is a plain view, so `LAG` is computed when it is queried.
Measured on MySQL 8.0.46 with the scale data set (10,000 workflows, about
72,000 history rows):

| Query | Time |
|---|---|
| One record (`entity` + `entityId`), the main use of the screen | 3 ms |
| One workflow with its steps and participants (`workflowId`) | 0.7 s |
| Unfiltered first page (newest changes, all tables) | 1.8 s |

The single-record search is fast, because MySQL pushes the record filter
down into the window's partition. The wider searches compute the window over
every version first. If history grew much larger, the next step would be to
materialize the grid into a table maintained by the same triggers. That is
not needed at this project's volume.

## 13. Out of Scope

These ideas appeared in the course presentation but are not part of the
requirement checklist, and are not implemented:

- the full actor chain (acting system, on-behalf-of user, change source,
  correlation ID); `ChangedByDbLogin` covers the acting system
- generating history DDL automatically (`audit_history_sync.py`); a
  validation check that fails when columns drift is used instead
- two-point diff and whole-entity as-of reconstruction
- partitioning and archiving history; data volumes in this project do not
  need it

## 14. Implementation Files

| Part | File |
|---|---|
| History tables | `database/01_schema/120_document_history_tables.sql`, `130_workflow_history_tables.sql`, `140_workflow_participant_history_table.sql` |
| Capture + append-only triggers | `database/02_programability/170_document_history_triggers.sql`, `180_workflow_history_triggers.sql`, `190_workflow_participant_history_triggers.sql` |
| Baseline | `database/04_seed/060_audit_history_baseline.sql` |
| Grants | `database/03_security/090_audit_history_grants.sql`, `100_audit_grid_grants.sql` |
| Audit grid view | `database/02_programability/200_audit_grid_view.sql` |
| Build validation | `database/05_validation/120_audit_history_validation.sql` |
| Demo (temporal queries, capture, append-only) | `database/06_demo_tests/130_audit_history_demo.sql` |
| Application service | `app/audit.py`, `app/db.py` (`@audit_user_id`), `app/main.py` (`/api/audit`) |
| Tests | `tests/test_audit.py` |
| GUI | `frontend/src/components/AuditTrail.jsx`, `AuditRecordDetail.jsx` |

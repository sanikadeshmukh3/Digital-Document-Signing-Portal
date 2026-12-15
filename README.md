# Digital Document Workflow and E-Signing Portal

A full-stack database project for managing document versions, review/approval/signature workflows, participant assignments, lifecycle transitions, authorization rules, temporal audit history, operational dashboards, and analytical reporting.

The project uses:

- **MySQL** as the operational database (ODS)
- **FastAPI** as the application-service layer
- **React / Vite** as the demonstration GUI
- **Parquet** as the compressed columnar analytical landing layer
- **DuckDB** as the analytical warehouse/query engine
- A separate **MySQL reporting database** for BI-ready aggregate tables

The project intentionally models electronic signatures as internal business events tied to an exact immutable document version. Production identity infrastructure, external e-signature providers, and claims of legal enforceability are outside project scope.

---

# 1. Final Release

Repository:

`sanikadeshmukh3/Digital-Document-Signing-Portal`

Final release tag:

```text
v1.9.0
```

Final global database schema version:

```text
1.8.0
```

The Git release tag and schema version intentionally version different things:

- `v1.9.0` identifies the complete repository/project release.
- `1.8.0` identifies the current database schema generation.
- `SchemaMigration` records individual applied database migrations.
- `DatabaseObjectVersion` records version stamps for selected database objects.

The build resolves the requested Git tag to an exact commit SHA and records the release/build identity in `DatabaseBuild`.

---

# 2. Final Demonstration Baseline

The final scaled demonstration baseline uses:

```text
1,000 generated scale workflow bundles
```

The scale fixture is loaded on top of the curated sample data and is designed to exercise:

- cursor/keyset pagination
- dashboard aggregation
- dynamic filtering
- workflow drill-down
- temporal audit volume
- workflow lifecycle/status distribution
- multiple organizations
- multiple workflow purposes
- completed, active, rejected, cancelled, and expired outcomes
- incremental ETL
- warehouse/reporting aggregation

The scale generator spreads workflows over approximately two years and uses five fictional organizations:

- Initech
- Acme Corporation
- Globex
- Northwind Traders
- Contoso

It also uses all supported workflow purposes:

- `FULL_REVIEW_APPROVAL_SIGNATURE`
- `REVIEW`
- `APPROVAL`
- `SIGNATURE`

and a fixed random seed / anchor date so the fixture can be reproduced.

> The generator creates **1,000 scale workflows**. The total number of rows in `Workflow` may also include the curated hand-written sample workflows. Use `SELECT COUNT(*) FROM Workflow;` to report the exact total physical workflow count in a particular rebuilt database.

Recommended final scaled ODS name:

```text
document_portal_final_scale
```

The older smaller demonstration database can be retained as a fallback:

```text
document_portal_final_demo
```

---

# 3. Project Scope

The implementation supports:

- users, business roles, and role assignments
- document ownership and classifications
- document version history
- at-most-one `CURRENT` DocumentVersion per Document
- document-version locking
- sequential and parallel workflow steps
- participant assignment
- review and acknowledgement completion
- approval / rejection decisions
- simulated electronic-signature actions
- workflow initiation, progression, completion, rejection, cancellation, and expiration
- role-, assignment-, state-, and persona-based authorization checks
- controlled `ReferenceData` / Indicator Value domains
- action-time expiration enforcement
- transaction rollback and concurrency-safe workflow actions
- append-only immutable approval/signature/audit evidence
- temporal history for mutable business entities
- attribute-level audit-grid reconstruction
- record timelines and as-of snapshots
- operational dashboard metrics and drill-down
- server-side dynamic filtering
- server-side cursor/keyset pagination
- FastAPI application service
- React/Vite demonstration GUI
- scaled synthetic workflow data
- Parquet analytical extraction
- DuckDB fact/dimension analytical model
- incremental watermark ETL
- overlap-safe / idempotent loading
- ETL reject handling
- separate MySQL reporting database
- BI-style reporting aggregates
- `DataAsOf` reporting freshness
- ODS-to-reporting reconciliation
- reproducible tagged database builds
- schema migration/version tracking

---

# 4. Main Operational Entities

Core operational tables include:

- `User`
- `Role`
- `UserRole`
- `Document`
- `DocumentVersion`
- `Workflow`
- `WorkflowStep`
- `WorkflowParticipant`
- `ApprovalDecision`
- `Signature`
- `ReferenceData`
- `AuditLog`

Additional implementation/support structures include:

- temporal history tables for core mutable entities
- `DatabaseBuild`
- `SchemaMigration`
- `DatabaseObjectVersion`
- ETL metadata / watermark / reject / deduplication tables
- reporting aggregate tables

## DocumentVersion as a Weak Entity

`DocumentVersion` belongs to a parent `Document`.

Its business identity is represented by:

```text
(DocumentID, VersionNumber)
```

A separate `DocumentVersionID` is retained as a technical identifier for foreign-key references.

The database additionally enforces that at most one version of a given document may have `CURRENT` status at any time. This invariant is enforced through controlled procedures and direct-DML guard triggers.

---

# 5. High-Level Architecture

```text
                         OPERATIONAL PATH

React / Vite GUI
       |
       v
FastAPI application service
       |
       v
MySQL Operational Database (ODS)
       |
       +---- constraints / procedures / triggers
       +---- ReferenceData / Indicator Value enforcement
       +---- temporal history + AuditLog
       +---- cursor/keyset paged operational views


                         ANALYTICAL PATH

MySQL ODS
   |
   | incremental/full extraction
   v
Compressed Parquet
   |
   v
DuckDB analytical warehouse
   |
   | fact/dimension models + aggregate queries
   v
MySQL reporting database
   |
   v
BI-style consumers / Power BI-style queries
```

The ODS is optimized for transactional integrity and current operational behavior.

The analytical/reporting path is intentionally separate so historical scans and management reporting do not depend directly on the normalized transactional schema.

---

# 6. Repository Structure

The repository includes the following major areas:

```text
Digital-Document-Signing-Portal/
│
├── README.md
├── requirements.txt
│
├── build/
│   ├── build_database.py
│   ├── build_database.sh
│   ├── config.example.env
│   └── modules/
│
├── database/
│   ├── 00_create_database.sql
│   ├── schema_version.txt
│   ├── manifest.txt
│   │
│   ├── 01_schema/
│   ├── 02_programability/
│   ├── 03_security/
│   ├── 04_seed/
│   │   └── scale/
│   │       └── generate_scale_data.py
│   ├── 05_validation/
│   └── 06_demo_tests/
│
├── app / API source
├── frontend / React-Vite source
│
├── warehouse/
│   ├── ETL source
│   ├── .env
│   └── data/
│       ├── warehouse.duckdb
│       ├── dimension parquet files
│       ├── fact_workflow/
│       └── fact_workflow_event/
│
└── docs/
    ├── Functional Requirements Document
    ├── Technical Design Document
    ├── ERD
    └── demo evidence / supporting documentation
```

> The repository currently uses the directory name `02_programability`; references in the manifest/build should remain consistent with that physical path.

---

# 7. Prerequisites

Required tools include:

- Git
- Python 3
- MySQL Server
- MySQL command-line client
- Bash-compatible shell
- Node.js / npm for the GUI
- Python packages listed by the project / warehouse environments

Verify common tools:

```bash
git --version
python3 --version
mysql --version
node --version
npm --version
```

---

# 8. Python Environment

Create and activate a virtual environment:

```bash
python3 -m venv .venv
source .venv/bin/activate
```

Install project dependencies:

```bash
python -m pip install -r requirements.txt
```

Do not commit local secrets or environments such as:

```text
build/.env
warehouse/.env
.venv/
.build-work/
warehouse/data/
*.log
__pycache__/
*.pyc
.DS_Store
```

---

# 9. Build Configuration

Copy the example build configuration:

```bash
cp build/config.example.env build/.env
```

Configure:

```text
DB_HOST=127.0.0.1
DB_PORT=3306

DB_ADMIN_USER=root
DB_ADMIN_PASSWORD=replace_with_local_secret

ALLOW_DATABASE_RECREATE=NO
WORK_ROOT=.build-work
```

For a final/release build, prefer:

```text
ALLOW_DATABASE_RECREATE=NO
```

and use a new target database rather than replacing a working demonstration database.

---

# 10. Reproducible Tagged Build

The final tagged release is:

```text
v1.9.0
```

Example build:

```bash
./build/build_database.sh \
    sanikadeshmukh3 \
    Digital-Document-Signing-Portal \
    v1.9.0 \
    document_portal_final_scale
```

The build:

1. retrieves the exact requested Git tag;
2. verifies the tag resolves exactly to the checked-out commit;
3. records the Git commit SHA;
4. reads `database/schema_version.txt`;
5. validates `database/manifest.txt`;
6. executes required SQL in manifest order;
7. applies/skips tracked schema migrations as appropriate;
8. loads controlled reference/sample data;
9. runs object/data validation and smoke tests;
10. records build identity and status in `DatabaseBuild`.

Expected final metadata:

```text
ReleaseTag    = v1.9.0
SchemaVersion = 1.8.0
BuildStatus   = SUCCEEDED
```

Example verification:

```sql
SELECT
    BuildID,
    SchemaVersion,
    ReleaseTag,
    CommitSHA,
    BuildStatus
FROM DatabaseBuild
ORDER BY BuildID DESC
LIMIT 1;
```

---

# 11. Schema Versioning

The project tracks database evolution at several levels.

## Git release

Example:

```text
v1.9.0
```

Versions the complete project/repository release.

## Global schema version

Stored in:

```text
database/schema_version.txt
```

Final value:

```text
1.8.0
```

## SchemaMigration

Tracks individual database migrations already applied to a database instance.

This allows upgrade builds to preserve an existing database and skip migrations that were already executed.

## DatabaseObjectVersion

Tracks the installed version/stamp of selected database objects.

This is separate from temporal history:

- schema/version tables track **database implementation evolution**
- temporal history tracks **business-data evolution**

---

# 12. Scale Data Generation

The scale generator is:

```text
database/04_seed/scale/generate_scale_data.py
```

The target database must already have been successfully built and seeded.

## Dry run

```bash
python database/04_seed/scale/generate_scale_data.py \
    --database document_portal_final_scale \
    --bundles 1000 \
    --seed 42 \
    --anchor-date 2026-12-07 \
    --dry-run
```

## Final committed scale load

```bash
python database/04_seed/scale/generate_scale_data.py \
    --database document_portal_final_scale \
    --bundles 1000 \
    --seed 42 \
    --anchor-date 2026-12-07
```

Important:

- the generator runs its fixture construction transactionally;
- generated rows use a reserved scale namespace;
- the curated hand-written seed remains untouched;
- committed `ApprovalDecision` and `Signature` rows are immutable;
- after a successful committed scale load, **do not rerun the generator on that database**;
- if a different committed scale fixture is required, rebuild a new database from the release tag and run the generator once.

## Verify generated workflow count

```sql
SELECT COUNT(*) AS ScaleWorkflowCount
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
WHERE d.Title LIKE 'SCALE-DOC-%';
```

Expected:

```text
1000
```

## Verify total workflow count

```sql
SELECT COUNT(*) AS TotalWorkflowCount
FROM Workflow;
```

## Verify lifecycle distribution

```sql
SELECT
    rd.Code AS WorkflowStatus,
    COUNT(*) AS WorkflowCount
FROM Workflow w
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
WHERE rd.DomainName = 'WORKFLOW_STATUS'
GROUP BY rd.Code
ORDER BY rd.Code;
```

---

# 13. Operational Application

The GUI communicates with MySQL only through the FastAPI application service.

The application layer provides:

- dashboard metrics
- workflow-grid filtering
- dashboard drill-down
- bounded page sizes
- cursor/keyset pagination
- workflow detail
- current-user/persona selection for demonstration
- workflow actions
- metadata-driven controlled values
- audit search
- audit timeline
- audit as-of snapshot

The database remains the final enforcement layer for critical business invariants.

---

# 14. Defense in Depth

Important rules are enforced across multiple layers where appropriate:

```text
GUI
  -> application-service validation
      -> parameterized SQL / controlled procedures
          -> database constraints / procedures / triggers
```

Examples include:

- assignment/persona validation
- workflow-state validation
- ReferenceData domain enforcement
- at-most-one `CURRENT` DocumentVersion
- expiration-at-action-time validation
- immutable approvals/signatures/audit evidence

---

# 15. Temporal Audit and Traceability

The system uses both event-oriented and state-oriented auditing.

## AuditLog

Records meaningful business events such as workflow cancellation, approval, signature, and lifecycle operations.

## Temporal History

Core mutable entities have append-only history structures containing:

- source-row values
- `HistoryID`
- `ValidFrom`
- `ValidTo`
- `ChangeType`
- `ChangedByUserID`
- `ChangedByDbLogin`

The temporal model supports:

```text
INSERT
UPDATE
DELETE
BASELINE
```

with `ValidTo IS NULL` identifying the current historical version.

## Audit Grid

`vw_AuditGrid` converts temporal row versions into attribute-level old/new changes.

The GUI additionally supports:

- audit filters
- cursor-based bounded paging
- record timeline
- as-of snapshot

---

# 16. Pagination and Dynamic Filtering

High-volume operational grids use server-side cursor/keyset pagination rather than loading the entire matching result set.

The API enforces:

- bounded page sizes
- deterministic ordering
- supported filter whitelists
- parameterized values
- stable next-page cursors

This is used by both workflow and audit grids.

Dynamic filtering allows supported field/value combinations while preventing arbitrary client-supplied SQL fields/operators.

---

# 17. Transactions, ACID, and Concurrency

Important business actions use database transactions.

Examples include:

- workflow initiation
- approval/signature/review completion
- workflow progression
- cancellation
- expiration

The implementation demonstrates:

- **Atomicity**: multi-record business operations commit completely or roll back completely.
- **Consistency**: database invariants must hold after every committed operation.
- **Isolation / concurrency protection**: state rechecks, row locking where applicable, unique constraints, and immutable action records prevent conflicting duplicate completion.
- **Durability**: committed workflow/action data remains persisted and becomes visible to subsequent analytical loads.

The TX-02 rollback demonstration intentionally forces a downstream failure and verifies rollback of business state, audit data, and temporal-history changes.

---

# 18. Analytical / ETL Architecture

The analytical layer is separate from the operational ODS.

```text
MySQL ODS
    |
    v
Parquet landing
    |
    v
DuckDB
    |
    v
MySQL reporting database
```

The ETL pipeline supports:

- initial/full snapshot behavior
- incremental watermark extraction
- overlap rereads
- deduplication / loaded-audit tracking
- ETL rejects
- surrogate dimension keys
- `-1` unknown/default dimension members
- workflow and event facts
- BI-ready aggregate refresh
- reporting `DataAsOf`
- reconciliation

The persisted watermark is based on successful ETL runs and ODS `AuditLogID` progression.

On the first run (`previous_watermark = 0`), the workflow fact snapshots all workflows.

On later runs, changed workflows plus currently ACTIVE workflows are recalculated.

---

# 19. Warehouse / Reporting Configuration

The warehouse environment must point to the same ODS being demonstrated.

Example `warehouse/.env`:

```text
ODS_DB_HOST=127.0.0.1
ODS_DB_PORT=3306
ODS_DB_USER=root
ODS_DB_PASSWORD=replace_with_local_secret
ODS_DB_NAME=document_portal_final_scale

ETL_DB_NAME=document_portal_etl
REPORTING_DB_NAME=document_portal_reporting
```

Before a new analytical baseline is established, verify `ODS_DB_NAME` carefully. Running ETL against an older ODS will produce a valid but incorrect reporting baseline.

---

# 20. Rebaseline the Analytical Side

A fresh analytical baseline is required after rebuilding/replacing the ODS with a new logical source dataset.

Do **not** modify the final ODS when rebaselining analytics.

Reset/recreate the analytical state:

- ETL run/watermark state
- loaded-audit/deduplication state
- ETL reject state
- surrogate-key state if rebuilding the ETL metadata database
- old Parquet fact files
- old DuckDB warehouse file
- reporting aggregates

The reporting refresh itself deletes and rebuilds the three reporting aggregate tables.

The next ETL run must begin with:

```text
previous_watermark = 0
```

which causes a full workflow snapshot.

A successful initial analytical load should display a watermark transition similar to:

```text
0 -> <current ODS AuditLogID>
```

After the load, reconcile ODS and reporting before performing an incremental demo.

---

# 21. Reporting Database

The separate MySQL reporting database is:

```text
document_portal_reporting
```

It contains BI-ready aggregates such as:

## Monthly workflow status

```text
rpt_monthly_workflow_status
```

Grain:

```text
ReportYear
x ReportMonth
x Organization
x WorkflowStatus
```

## Quarterly workflow performance

```text
rpt_quarterly_workflow_performance
```

Grain includes:

```text
ReportYear
x ReportQuarter
x Organization
x WorkflowPurpose
```

## Monthly event volume

```text
rpt_monthly_event_volume
```

Reporting output includes `DataAsOf` so consumers can see the freshness of the published analytical snapshot.

---

# 22. ODS / Reporting Reconciliation

ODS status totals:

```sql
SELECT
    rd.Code AS WorkflowStatus,
    COUNT(*) AS WorkflowCount
FROM Workflow w
JOIN ReferenceData rd
  ON rd.ReferenceDataID = w.WorkflowStatusID
WHERE rd.DomainName = 'WORKFLOW_STATUS'
GROUP BY rd.Code
ORDER BY rd.Code;
```

Reporting rollup:

```sql
USE document_portal_reporting;

SELECT
    WorkflowStatus,
    SUM(WorkflowCount) AS WorkflowCount
FROM rpt_monthly_workflow_status
GROUP BY WorkflowStatus
ORDER BY WorkflowStatus;
```

Before beginning the incremental demo, the two should represent the same baseline.

---

# 23. Final Demo Runbook

The demonstration SQL files are intentionally kept outside `database/manifest.txt`.

They are presentation/test artifacts and should not execute during a normal reproducible build.

## Part 1 — Operational Dashboard / Drill-down

Run:

```text
database/06_demo_tests/150_part1_dashboard_drilldown_demo.sql
```

against the final ODS.

This demonstrates:

1. dashboard workflow metrics
2. ACTIVE workflow count
3. workflow-grid rows
4. cursor/keyset boundary behavior
5. workflow detail

The GUI can then demonstrate:

```text
Dashboard
  -> metric drill-down
      -> filtered workflow grid
          -> pagination
              -> workflow detail
```

---

# 24. Part 2 — ODS-to-Reporting Convergence Demo

Before beginning, make sure:

```text
ODS reporting totals == reporting-database totals
```

The required order is:

```text
160 -> 165 -> incremental ETL -> 170
```

## Step 1 — Mutate the ODS

Run:

```text
database/06_demo_tests/160_part2_intraday_ods_change_demo.sql
```

against the final ODS.

This script selects one generated ACTIVE workflow and cancels it through the real controlled cancellation procedure.

Expected ODS transition:

```text
ACTIVE      N     -> N - 1
CANCELLED   M     -> M + 1
```

The script also displays audit evidence including:

```text
WorkflowStatus       ACTIVE -> CANCELLED
CancellationReason   NULL   -> Final project intraday ETL demonstration
CancellationDateTime NULL   -> <timestamp>
StepStatus           ACTIVE -> CANCELLED
AssignmentStatus     ACTIVE -> CANCELLED
```

At this point, **do not run ETL yet**.

## Step 2 — Show reporting is still stale

Run:

```text
database/06_demo_tests/165_part2_reporting_before_etl.sql
```

against:

```text
document_portal_reporting
```

Recommended lifecycle rollup:

```sql
SELECT
    WorkflowStatus,
    SUM(WorkflowCount) AS WorkflowCount
FROM rpt_monthly_workflow_status
GROUP BY WorkflowStatus
ORDER BY WorkflowStatus;
```

Expected:

```text
ODS:
ACTIVE      = N - 1
CANCELLED   = M + 1

Reporting:
ACTIVE      = N
CANCELLED   = M
```

`DataAsOf` should still show the timestamp from the previous successful ETL refresh.

This intentionally demonstrates controlled reporting latency / eventual analytical convergence.

## Step 3 — Run incremental ETL

Run the warehouse ETL entry point normally.

Because a successful baseline already exists, the previous watermark should now be nonzero.

The incremental run:

1. calculates an overlap-safe lower watermark;
2. extracts new AuditLog events;
3. excludes successfully loaded source events;
4. rewrites changed workflow snapshots;
5. recalculates ACTIVE workflows for time-based overdue state;
6. refreshes DuckDB views;
7. rebuilds reporting aggregates;
8. advances the successful watermark;
9. advances reporting `DataAsOf`.

## Step 4 — Show reporting convergence

Run:

```text
database/06_demo_tests/170_part2_reporting_after_etl.sql
```

against:

```text
document_portal_reporting
```

Expected:

```text
Reporting:
ACTIVE      = N - 1
CANCELLED   = M + 1
```

and:

```text
new DataAsOf > previous DataAsOf
```

The reporting layer has now converged to the operational change.

---

# 25. Schema-Versioning Demo

Schema versioning can be shown briefly as engineering/reproducibility evidence.

Example:

```sql
SELECT
    BuildID,
    SchemaVersion,
    ReleaseTag,
    CommitSHA,
    BuildStatus
FROM DatabaseBuild
ORDER BY BuildID DESC
LIMIT 1;
```

Then inspect applied migrations:

```sql
SELECT *
FROM SchemaMigration
ORDER BY 1 DESC
LIMIT 15;
```

And selected object stamps:

```sql
SELECT
    ObjectType,
    ObjectName,
    ObjectVersion,
    StampedSchemaVersion,
    StampMigrationVersion,
    LastStampedDateTime
FROM DatabaseObjectVersion
ORDER BY ObjectType, ObjectName;
```

---

# 26. Important Demo / Regression Tests

The `database/06_demo_tests/` directory contains read-only demonstrations and controlled regression scenarios.

Important final demonstrations include:

```text
150_part1_dashboard_drilldown_demo.sql
160_part2_intraday_ods_change_demo.sql
165_part2_reporting_before_etl.sql
170_part2_reporting_after_etl.sql
```

Other important regression/demo coverage includes:

- unauthorized action rejection
- cancelled/expired workflow action rejection
- forced transaction rollback
- immutable AuditLog protection
- immutable locked DocumentVersion protection
- ReferenceData wrong-domain rejection
- expiration-at-action-time guard
- one-CURRENT DocumentVersion guard
- temporal audit capture
- audit timeline/as-of behavior
- direct-DML invariant protection
- pagination
- ETL initial/incremental/rerun behavior

Do not run destructive regression scripts against a frozen final demonstration database unless the script is explicitly intended for that database state.

---

# 27. Application Startup

Start the FastAPI backend using the project's configured backend command.

Confirm the backend is reachable before starting the demo.

Typical FastAPI documentation endpoint:

```text
http://127.0.0.1:8000/docs
```

Start the React/Vite frontend using the project frontend environment and:

```bash
npm run dev
```

The backend database configuration must point to the same final ODS used by the SQL demo.

---

# 28. Demo Safety / Final Baseline Rules

For the final scaled demonstration database:

1. Build from exact tag `v1.9.0`.
2. Verify `SchemaVersion = 1.8.0`.
3. Run the 1,000-workflow scale generator once.
4. Run validation/invariant checks.
5. Point API/GUI to the final scaled ODS.
6. Point warehouse ETL to the same ODS.
7. Establish a fresh analytical baseline.
8. Reconcile ODS and reporting.
9. Freeze the baseline.
10. During the presentation, perform only the intended demo mutation and incremental ETL.

Keep a smaller known-good database such as `document_portal_final_demo` available as a fallback.

---

# 29. Key Design Decisions

## Database as authoritative enforcement layer

The GUI and API improve usability and reject invalid requests early, but critical invariants are also enforced in MySQL.

## Normalized ODS vs analytical model

The ODS is normalized for transactional integrity.

The warehouse/reporting layer is shaped for historical scans, aggregation, and BI consumption.

## Keyset pagination

Large operational grids use stable cursor/keyset paging instead of loading full datasets or relying on large `OFFSET` scans.

## Temporal audit + AuditLog

`AuditLog` captures the business-event narrative.

Temporal history captures complete record state over time.

`vw_AuditGrid` converts temporal versions into human-readable old/new attribute changes.

## Controlled analytical staleness

The reporting database does not update in the same transaction as the ODS.

Instead, `DataAsOf` exposes reporting freshness and the incremental ETL causes the analytical layer to converge safely after operational transactions commit.

## Overlap-safe incremental ETL

The pipeline intentionally rereads a bounded overlap near the previous watermark and uses loaded-audit/deduplication state to prevent duplicate analytical events.

## Reproducibility

An immutable Git tag, commit SHA, schema version, migration ledger, validation suite, fixed scale-data seed, and fixed scale anchor date allow the final environment to be recreated and audited.

---

# 30. Final Clean Reproduction Procedure

A new evaluator can reproduce the final project state using the following sequence.

## 1. Clone

```bash
git clone <repository-url>
cd Digital-Document-Signing-Portal
```

## 2. Configure Python

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
```

## 3. Configure build credentials

```bash
cp build/config.example.env build/.env
```

Populate local MySQL credentials without committing secrets.

## 4. Build final release

```bash
./build/build_database.sh \
    sanikadeshmukh3 \
    Digital-Document-Signing-Portal \
    v1.9.0 \
    document_portal_final_scale
```

## 5. Dry-run scale fixture

```bash
python database/04_seed/scale/generate_scale_data.py \
    --database document_portal_final_scale \
    --bundles 1000 \
    --seed 42 \
    --anchor-date 2026-12-07 \
    --dry-run
```

## 6. Commit scale fixture once

```bash
python database/04_seed/scale/generate_scale_data.py \
    --database document_portal_final_scale \
    --bundles 1000 \
    --seed 42 \
    --anchor-date 2026-12-07
```

## 7. Verify scale baseline

```sql
SELECT COUNT(*)
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
WHERE d.Title LIKE 'SCALE-DOC-%';
```

Expected generated scale workflows:

```text
1000
```

## 8. Configure warehouse

Set:

```text
ODS_DB_NAME=document_portal_final_scale
ETL_DB_NAME=document_portal_etl
REPORTING_DB_NAME=document_portal_reporting
```

## 9. Establish fresh analytical baseline

Reset/recreate old analytical artifacts and ETL watermark state, then run the ETL once so:

```text
previous_watermark = 0
```

The first run snapshots all workflows.

## 10. Reconcile

Confirm ODS lifecycle totals match the reporting rollup.

## 11. Freeze baseline

Do not rerun the committed scale generator.

Use the frozen database for GUI demonstration and the controlled Part 2 convergence demo.

---

# 31. Final Presentation Flow

Recommended presentation sequence:

```text
1. Build/release identity
   v1.9.0 / schema 1.8.0

2. Operational GUI
   dashboard -> drill-down -> paged workflow grid -> detail

3. Audit GUI
   filter -> attribute changes -> timeline -> as-of snapshot

4. Part 1 SQL demonstration
   150_part1_dashboard_drilldown_demo.sql

5. Part 2 convergence
   160
   -> 165
   -> incremental ETL
   -> 170

6. Brief engineering proof
   schema migration/build identity
```

The main Part 2 story is:

```text
ODS changes immediately
        ↓
reporting remains on its previous DataAsOf snapshot
        ↓
incremental ETL propagates the change
        ↓
reporting converges to the new ODS state
```

---

# 32. Project Documentation

Final project documentation includes:

- Functional Requirements Document (FRD)
- Technical Design Document (TDD)
- ERD
- README
- build/release evidence
- validation and regression evidence
- operational demo scripts
- analytical/reporting demo scripts

The final FRD reflects the implemented application service, GUI, temporal audit, pagination, data warehouse, incremental ETL, reporting, resilience, and traceability requirements.

---

# 33. Summary

The final project demonstrates more than CRUD operations. It combines:

- normalized relational modeling
- strong referential/business-rule integrity
- controlled workflow state transitions
- authorization/persona validation
- transactional rollback
- concurrency protection
- temporal auditability
- append-only evidence
- keyset pagination
- metadata-driven application behavior
- reproducible schema evolution
- scalable synthetic data
- separate analytical processing
- resilient incremental ETL
- dimensional/fact modeling
- reporting freshness and reconciliation
- full-stack operational demonstration

Final release:

```text
Git tag:         v1.9.0
Schema version:  1.8.0
Scale workflows: 1,000 generated workflow bundles
```

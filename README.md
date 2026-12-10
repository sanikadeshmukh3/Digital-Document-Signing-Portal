# Digital Document Workflow and E-Signing Portal

A MySQL database implementation for managing document versions, approval workflows, participant assignments, electronic-signature records, lifecycle state transitions, authorization rules, audit history, and reporting.

This project is primarily a **database implementation project**, with a lightweight application-service and dashboard layer used to demonstrate database-backed operational workflows.

The current implementation includes a FastAPI application service and React dashboard for operational metrics, paged workflow retrieval, filtering, drill-down, and workflow-detail viewing. A production-ready web/mobile application, external e-signature provider, email delivery, cloud storage, and external authentication remain outside the current scope.

## Repository

Repository:

`sanikadeshmukh3/Digital-Document-Signing-Portal`

The final release is intended to be built from an exact Git tag, such as:

```text
v1.0.0
```

The build process resolves the requested tag to an exact Git commit SHA and records both values in the build log.

---

# 1. Project Scope

The database supports:

- User and business-role management
- Documents and document-version history
- Controlled document-version creation
- Sequential and parallel workflow steps
- Review, acknowledgement, approval, and signature actions
- Role- and assignment-based action authorization
- Workflow cancellation and expiration
- Workflow progression and completion validation
- Document-version locking
- Audit logging
- Historical reporting
- Outstanding-action reporting
- Database-level integrity and immutability controls
- Transaction rollback and exception handling
- MySQL roles and grants
- Build, seed, validation, and demonstration scripts
- FastAPI application-service layer
- Metadata-driven application endpoints
- Daily operational dashboard metrics
- Dynamic workflow filtering
- Keyset-paged workflow grid retrieval
- Dashboard-to-grid drill-down
- React dashboard
- Workflow-detail viewing

---

# 2. Main Database Entities

The schema contains the following primary business entities:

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

## Weak Entity

`DocumentVersion` is modeled as the project's weak entity.

Its identifying relationship is with `Document`.

Its business identity is represented by:

```text
(DocumentID, VersionNumber)
```

where `VersionNumber` acts as the partial key within a parent document.

A separate `DocumentVersionID` is retained as a unique technical identifier for references from other tables.

---

# 3. Repository Structure

```text
Digital-Document-Signing-Portal/
│
├── README.md
├── requirements.txt
├── pytest.ini
│
├── app/
│   ├── __init__.py
│   ├── main.py
│   ├── db.py
│   ├── grid.py
│   ├── .env.example
│   └── .env                 # local only; do not commit
│
├── tests/
│   ├── conftest.py
│   ├── test_api.py
│   └── test_grid.py
│
├── frontend/
│   ├── package.json
│   ├── vite.config.js
│   ├── .env.example
│   └── src/
│       ├── App.jsx
│       ├── api.js
│       ├── main.jsx
│       ├── styles.css
│       └── components/
│           ├── Dashboard.jsx
│           ├── MetricCard.jsx
│           ├── WorkflowFilters.jsx
│           ├── WorkflowGrid.jsx
│           └── WorkflowDetail.jsx
│
├── build/
...
```

> Note: the current repository uses the directory name `02_programability`. If this directory is renamed to `02_programmability`, the manifest, README, and any build references must be updated together.

---

# 4. Prerequisites

The build requires:

- Git
- Python 3
- MySQL server
- MySQL command-line client
- Bash-compatible shell for `build_database.sh`
- Node.js
- npm

Verify the required tools:

```bash
git --version
python3 --version
mysql --version
node --version
npm --version
```

Confirm that the MySQL server is running and reachable before starting the build.

Example:

```bash
mysql \
  --host=127.0.0.1 \
  --port=3306 \
  --user=root \
  -p
```

---

# 5. Python Environment Setup

Create a local virtual environment:

```bash
python3 -m venv .venv
```

Activate it:

```bash
source .venv/bin/activate
```

Install dependencies:

```bash
python -m pip install -r requirements.txt
```

`requirements.txt` contains:

```text
mysql-connector-python
python-dotenv
fastapi
uvicorn
pytest
httpx

And make sure those packages are actually in `requirements.txt`.

The `.venv/` directory should not be committed to Git.

---

# 6. Build Configuration

Copy the example configuration:

```bash
cp build/config.example.env build/.env
```

Edit:

```text
build/.env
```

Example:

```text
DB_HOST=127.0.0.1
DB_PORT=3306

DB_ADMIN_USER=root
DB_ADMIN_PASSWORD=replace_with_local_secret

ALLOW_DATABASE_RECREATE=NO

WORK_ROOT=.build-work
```

## Environment Variables

### `DB_HOST`

MySQL server hostname.

### `DB_PORT`

MySQL server port.

Default MySQL port:

```text
3306
```

### `DB_ADMIN_USER`

Administrative MySQL account used to create the database and database objects.

### `DB_ADMIN_PASSWORD`

Password for the administrative MySQL account.

Do not commit this password.

### `ALLOW_DATABASE_RECREATE`

Controls protection against accidentally replacing an existing database.

Recommended value for final/release builds:

```text
NO
```

During deliberate local development rebuilds:

```text
YES
```

may be used when replacement of the target database is intentional.

### `WORK_ROOT`

Temporary location used by the build system for tagged repository retrieval, logs, and intermediate build artifacts.

Default:

```text
.build-work
```

---

# 7. Secret Protection

The following should remain excluded from Git:

```text
build/.env
.venv/
.build-work/
*.log
__pycache__/
*.pyc
.DS_Store
```

The repository contains `config.example.env`, but must not contain real database credentials.

---

# 8. Tagged Builds

The build system retrieves and builds an exact tagged version of the repository rather than the changing working branch.

A release tag should identify one immutable project state.

Example:

```bash
git tag v1.0.0
git push origin v1.0.0
```

The build process:

1. Retrieves the repository.
2. Checks out the requested tag.
3. Confirms that the checked-out commit exactly matches that tag.
4. Resolves and records the Git commit SHA.
5. Validates the database manifest.
6. Executes SQL files in manifest order.
7. Runs object validation.
8. Runs data validation.
9. Runs smoke tests.
10. Records the final build result.

---

# 9. Build Command

Run the build from the project repository:

```bash
./build/build_database.sh \
    sanikadeshmukh3 \
    Digital-Document-Signing-Portal \
    v1.0.0 \
    document_portal_demo
```

Arguments:

```text
1. GitHub owner
2. Repository name
3. Exact release tag
4. Target database name
```

Example target database:

```text
document_portal_demo
```

For a release build, using a new database name with:

```text
ALLOW_DATABASE_RECREATE=NO
```

is recommended.

---

# 10. Build Order

`database/manifest.txt` is the authoritative SQL execution order.

The build runs the database scripts in dependency order:

```text
00_create_database.sql

01_schema/
    reference tables
    core tables
    relationship tables
    constraints and indexes

02_programability/
    views
    functions
    procedures
    triggers

03_security/
    roles
    grants

04_seed/
    reference data
    sample data

05_validation/
    object validation
    data validation
    smoke tests
```

The build stops immediately if a required SQL script fails.

The `06_demo_tests` directory is intentionally not part of the manifest because those files exercise failure scenarios and modify demonstration data after the validated database build.

---

# 11. Existing Database Protection

The build process checks whether the target database already exists.

With:

```text
ALLOW_DATABASE_RECREATE=NO
```

the build must stop rather than silently replace an existing database.

Database recreation should only occur when:

```text
ALLOW_DATABASE_RECREATE=YES
```

has been deliberately configured for a local/test build.

---

# 12. Initial Data

The build loads:

- controlled reference values
- business roles
- sample users
- user-role assignments
- documents
- document versions
- workflows
- workflow steps
- workflow participants
- approval decisions
- signatures
- representative audit records

The reference-data seed currently contains **42 required controlled values**.

Sample data demonstrates:

- completed workflow history
- an active sequential workflow
- rejected workflow behavior
- cancelled workflow behavior
- parallel workflow steps
- approval history
- signature history
- outstanding work
- system and user audit events

---

# 13. Database Programmability

## Views

The implementation includes:

```text
vw_ParticipantWorklist
vw_OutstandingActions
vw_WorkflowDetail
vw_DocumentVersionHistory
vw_DocumentHistory
vw_AuditHistory
```

## Functions

The implementation includes:

```text
fn_user_has_role
fn_all_predecessors_complete
fn_step_required_work_complete
fn_workflow_required_work_complete
```

## Procedures

The implementation includes:

```text
sp_advance_workflow
sp_initiate_workflow
sp_complete_review_acknowledgement
sp_record_approval_decision
sp_record_signature
sp_cancel_workflow
sp_create_document_version
sp_expire_workflows
```

### Controlled Document-Version Creation

`sp_create_document_version` validates ownership and version uniqueness, creates the version transactionally, and records the corresponding audit event.

### Workflow Expiration

`sp_expire_workflows` identifies eligible expired active workflows, transitions them to `EXPIRED`, cancels outstanding steps and participant assignments, and records expiration audit events.

## Triggers

The current implementation contains triggers that protect finalized and append-only records from prohibited update/delete operations, including:

- finalized `DocumentVersion` records
- `ApprovalDecision`
- `Signature`
- `AuditLog`

---

# 14. Object Validation

The object-validation script confirms the presence and structure of the required database objects.

Expected implementation totals include:

```text
12 tables
4 functions
8 procedures
12 routines total
9 triggers
4 database roles
```

It also validates required:

- primary keys
- composite keys
- unique constraints
- foreign keys
- indexes
- views
- procedures
- functions
- triggers
- roles

---

# 15. Data Validation

The data-validation script verifies:

- required `ReferenceData` values
- valid foreign-key domains
- required seed-data counts
- workflow/document consistency
- workflow/document-version consistency
- participant-role consistency
- other project invariants

A successful run reports:

```text
DATA VALIDATION PASSED
```

---

# 16. Smoke Tests

The normal build executes smoke tests after initialization.

Representative tests include:

- outstanding-action worklist
- participant worklist
- workflow detail
- document history
- version history
- approval history
- signature history
- audit history
- query execution-plan verification

A successful run reports:

```text
SMOKE TESTS COMPLETED
```

The worklist performance test uses `EXPLAIN` and verifies use of the participant worklist index where appropriate.

---

# 17. Demo and Exception Tests

Demonstration tests are stored separately from the normal build manifest.

## Exception / Transaction Tests

Run:

```bash
mysql \
  --host=127.0.0.1 \
  --port=3306 \
  --user=root \
  -p \
  document_portal_demo \
  < database/06_demo_tests/010_exception_transaction_tests.sql
```

These tests demonstrate:

1. Unauthorized approval rejection
2. Action rejection against a cancelled workflow
3. Required rejection-reason validation
4. Forced mid-transaction rollback
5. Direct UNIQUE constraint enforcement
6. `AuditLog` update/delete protection
7. Locked `DocumentVersion` update/delete protection

A successful run ends with:

```text
ALL EXCEPTION / TRANSACTION / CONSTRAINT / IMMUTABILITY TESTS PASSED
```

## Positive Lifecycle Tests

Run:

```bash
mysql \
  --host=127.0.0.1 \
  --port=3306 \
  --user=root \
  -p \
  document_portal_demo \
  < database/06_demo_tests/020_positive_lifecycle_tests.sql
```

These tests demonstrate:

1. Controlled positive document-version creation
2. Workflow expiration
3. Cancellation of outstanding workflow steps
4. Cancellation of outstanding participant assignments
5. Associated audit-event creation

A successful run ends with:

```text
ALL POSITIVE LIFECYCLE TESTS PASSED
```

Because workflow expiration is a batch operation, positive lifecycle tests should be run after the pristine build/smoke-test evidence has been captured.

---

# 18. Transaction and Rollback Behavior

Important multi-table operations execute transactionally.

Stored procedures use:

```text
START TRANSACTION
COMMIT
ROLLBACK
EXIT HANDLER FOR SQLEXCEPTION
RESIGNAL
```

where appropriate.

The demo suite contains a forced mid-transaction failure that proves a partially started workflow operation does not leave:

- a partial `Workflow`
- partial `WorkflowStep` rows
- partial `WorkflowParticipant` rows
- incorrect audit rows
- an incorrectly locked `DocumentVersion`

after rollback.

---

# 19. Security and Roles

The implementation defines the following MySQL roles:

```text
document_portal_app
document_portal_reporter
document_portal_auditor
document_portal_admin
```

Authorization is enforced through a combination of:

- database roles and grants
- controlled stored procedures
- participant/role relationships
- workflow-state checks
- assignment-state checks
- immutable-history controls

Business authorization requires more than the existence of a database account. Controlled procedures validate applicable owner, participant, role, workflow, step, and assignment conditions.

---

# 20. Audit and Historical Protection

`AuditLog` records representative business events using:

- actor
- event timestamp
- event type
- affected record type
- affected record identifier
- transaction reference
- prior-value context where appropriate
- new-value context where appropriate
- change reason where appropriate

Audit records are append-only within the supported application design.

Database triggers prevent ordinary update and deletion of existing audit records.

Additional triggers prevent modification/deletion of protected finalized records such as locked document versions, completed approvals, and signatures.

Audit-history views support chronological reconstruction of business activity.

## 20.1 Audit Trail: Temporal History Tables (Schema 1.6.0)

`AuditLog` records business **events**. The audit trail records data
**state**: every version of every core record, when it was valid, and who
changed it. Full design: [`docs/Audit_Trail_Design.md`](docs/Audit_Trail_Design.md).

| Core table | History table |
|---|---|
| `Document` | `DocumentHistory` |
| `DocumentVersion` | `DocumentVersionHistory` |
| `Workflow` | `WorkflowHistory` |
| `WorkflowStep` | `WorkflowStepHistory` |
| `WorkflowParticipant` | `WorkflowParticipantHistory` |

Each history table mirrors every column of its source table, plus
`HistoryID`, `ValidFrom`, `ValidTo` (`NULL` = current version), `ChangeType`
(`INSERT` / `UPDATE` / `DELETE` / `BASELINE`), `ChangedByUserID` and
`ChangedByDbLogin`.

`Signature` and `ApprovalDecision` have no history tables. They are already
immutable, so each row only ever has one version.

How it works:

- **Capture:** `AFTER INSERT/UPDATE/DELETE` triggers on each core table
  close the current version and open the new one, in the same transaction
  as the change.
- **Who:** before each write, the application service runs
  `SET @audit_user_id = <acting user>` on its connection, and the triggers
  record it. SQL scripts set the variable themselves.
- **Append-only:** triggers on the history tables reject every change except
  closing the current version, and reject all deletes. No role has
  INSERT, UPDATE or DELETE on them.
- **Baseline:** rows that existed before the triggers were created get one
  `BASELINE` version (`database/04_seed/060_audit_history_baseline.sql`).
- **Audit grid:** `vw_AuditGrid` compares each version with the previous
  one (`LAG`) and returns one row per changed attribute, across all five
  history tables.

Build-time validation (`database/05_validation/120_audit_history_validation.sql`)
fails the build if:

- a history table, trigger or the view is missing
- a history table is missing a column of its source table
- a live record does not have exactly one current version
- a role can write to history

## 20.2 Audit Trail Demo

Run the demo against a built database:

```bash
mysql -u <admin user> -p <database> < database/06_demo_tests/130_audit_history_demo.sql
```

Expected final line:

```text
35  0  ALL AUDIT TRAIL CHECKS PASSED
```

The script shows:

- capture of insert, update, a no-op update and delete
- temporal queries: the full history of a record, the record as of a past
  moment, and the current version
- the audit grid
- a workflow cancellation cascading to its steps and participants, and a
  rollback removing the history together with the change
- the append-only protections

Each run leaves one demo document's history behind (ending in a `DELETE`
tombstone) on purpose: the record is gone, but its audit trail is not.

Example temporal queries:

```sql
-- Full life of one workflow
SELECT * FROM WorkflowHistory
WHERE WorkflowID = 2 ORDER BY ValidFrom, HistoryID;

-- The workflow as it was at a past moment
SELECT * FROM WorkflowHistory
WHERE WorkflowID = 2
  AND ValidFrom <= '2026-12-10 01:50:00'
  AND (ValidTo IS NULL OR ValidTo > '2026-12-10 01:50:00');

-- Every attribute change to the workflow, its steps and its participants
SELECT EventDateTime, EntityName, EntityID, AttributeName,
       OldValue, NewValue, ChangeType, ChangedByName
FROM vw_AuditGrid
WHERE WorkflowID = 2
ORDER BY EventDateTime, HistoryID;
```

## 20.3 Audit Trail Screen and API

With the API and React app running (sections 25.3 and 25.5), open the
**Audit Trail** tab:

- **Search Changes:** filter by table, record ID, workflow ID (which also
  covers its steps and participants), changed-by user and date range. Results
  are `vw_AuditGrid` rows, newest first, with keyset paging.
- **Record detail:** select a row to open that record's **timeline** of
  changes, and a **snapshot** of the whole record as of any chosen moment.

To see a change captured:

1. On the **Operations** tab, set an acting user and cancel an `ACTIVE`
   workflow.
2. On the **Audit Trail** tab, search that workflow ID. You will see:
   - the status change, cancellation reason and cancellation date
   - the cascaded step and participant cancellations
   - all of them `UPDATE` rows, changed by the acting user
3. Open the workflow row and view it as of the `BASELINE` entry. The snapshot
   shows the workflow before the cancellation.

API endpoints:

| Endpoint | Returns |
|---|---|
| `GET /api/audit` | Grid rows. Filters: `entity`, `entityId`, `workflowId`, `documentId`, `changedBy`, `from`, `to`; also `sort=newest\|oldest`, `limit`, `cursor` |
| `GET /api/audit/{entity}/{id}/as-of?at=` | The full snapshot of one record at a moment, or `null` if it did not exist then |

```bash
curl "http://127.0.0.1:8000/api/audit?workflowId=2&sort=oldest"
curl "http://127.0.0.1:8000/api/audit/workflow/2/as-of?at=2026-12-10T01:50:00"
```

Tests: `python -m pytest tests/test_audit.py`.

---

# 21. Performance and Indexing

Indexes are defined for common operational access paths, including:

- documents by owner
- documents by lifecycle status
- workflows by document/version/status
- workflows by expiration
- workflow steps by workflow and sequence
- workflow participants by user/status/due date
- workflow participants by step/status/required flag
- participant roles
- audit events by actor/time
- audit events by affected record/time
- transaction references

The smoke tests include `EXPLAIN` evidence for the participant worklist query.

---

# 22. Build Logs and Demo Evidence

The build system creates timestamped logs under the temporary build workspace.

Final release evidence should be copied into the repository's demo-evidence area rather than relying only on the temporary `.build-work` directory.

Example:

```text
docs/demo_evidence/
├── build_logs/
│   └── build_v1.0.0_<timestamp>.log
└── validation/
    ├── exception_tests_v1.0.0.txt
    └── lifecycle_tests_v1.0.0.txt
```

The final build log should contain:

- build timestamp
- requested version/tag
- resolved Git commit SHA
- target database name
- manifest/script execution order
- per-script execution result
- object-validation output
- data-validation output
- smoke-test output
- final object counts
- build success/failure status
- error details for any failed build

The final successful build evidence should be retained for the release submitted to the course.

Do not include database passwords or other secrets in evidence files.

---

# 23. Failure Handling

The build stops when it encounters:

- missing configuration
- unavailable required tooling
- repository/tag retrieval failure
- exact-tag verification failure
- missing manifest
- missing SQL file
- invalid build contents
- unavailable database server
- protected existing target database
- schema-build failure
- seed-data failure
- object-validation failure
- data-validation failure
- smoke-test failure

Database procedures independently use transactional error handling to prevent partial business transactions.

---

# 24. Manual Verification

After a successful build:

```bash
mysql \
  --host=127.0.0.1 \
  --port=3306 \
  --user=root \
  -p \
  document_portal_demo
```

Example checks:

```sql
SHOW TABLES;
```

```sql
SHOW PROCEDURE STATUS
WHERE Db = 'document_portal_demo';
```

```sql
SHOW FUNCTION STATUS
WHERE Db = 'document_portal_demo';
```

```sql
SHOW TRIGGERS;
```

```sql
SELECT *
FROM vw_OutstandingActions;
```

```sql
SELECT *
FROM vw_DocumentVersionHistory;
```

```sql
SELECT *
FROM vw_AuditHistory
ORDER BY EventDateTime, AuditLogID;
```

---

# 25. Application Service and React Dashboard

The project includes a lightweight application layer used to demonstrate the operational database through an HTTP API and React dashboard.

The runtime architecture is:

```text
MySQL Database
      ↓
FastAPI Application Service
      ↓
React Dashboard
```

The React application never connects directly to MySQL. All database access is performed through the FastAPI application service.

---

## 25.1 Application Database Login

The FastAPI application uses a dedicated MySQL login that receives the `document_portal_app` role.

The `document_portal_app` account itself is defined as a locked MySQL account and is used as a role rather than as the direct application login.

If the application login does not already exist, create it as an administrative MySQL user:

```sql
CREATE USER 'document_portal_app_login'@'localhost'
IDENTIFIED BY 'replace_with_local_secret';

GRANT 'document_portal_app'@'%'
TO 'document_portal_app_login'@'localhost';

SET DEFAULT ROLE 'document_portal_app'@'%'
TO 'document_portal_app_login'@'localhost';
```

Configure the local application connection in:

```text
app/.env
```

Example:

```env
APP_DB_HOST=127.0.0.1
APP_DB_PORT=3306
APP_DB_USER=document_portal_app_login
APP_DB_PASSWORD=replace_with_local_secret
APP_DB_NAME=document_portal_upgrade_demo
```

Do not commit `app/.env` or any real database credentials to source control.

Verify the application login manually:

```bash
mysql \
  --host=127.0.0.1 \
  --port=3306 \
  --user=document_portal_app_login \
  -p \
  document_portal_upgrade_demo
```

Useful verification queries:

```sql
SELECT CURRENT_USER();
SELECT CURRENT_ROLE();

SELECT *
FROM vw_WorkflowGrid
LIMIT 1;

CALL sp_get_indicator_values('WORKFLOW_STATUS');
```

---

## 25.2 Run Application Tests

Python application-service tests are stored separately from the SQL database validation scripts.

Current test structure:

```text
tests/
├── conftest.py
├── test_api.py
└── test_grid.py
```

From the repository root, activate the virtual environment:

```bash
source .venv/bin/activate
```

Then run:

```bash
python -m pytest -q
```

Using:

```bash
python -m pytest
```

instead of calling `pytest` directly is recommended when Anaconda or another Python installation is present, because it guarantees that pytest runs with the active virtual environment's Python interpreter.

The current application test suite reports:

```text
75 passed
```

Warnings related to Starlette/httpx compatibility or deprecated MySQL Connector methods may appear without causing test failures.

---

## 25.3 Start the FastAPI Application Service

From the repository root, with the Python virtual environment active:

```bash
python -m uvicorn app.main:app --reload
```

The application service runs at:

```text
http://127.0.0.1:8000
```

Swagger/OpenAPI documentation is available at:

```text
http://127.0.0.1:8000/docs
```

A simple health check is available at:

```text
http://127.0.0.1:8000/api/health
```

A successful health response should resemble:

```json
{
  "status": "ok"
}
```

### Port 8000 Already in Use

If FastAPI reports:

```text
[Errno 48] Address already in use
```

check which process currently owns port `8000`:

```bash
lsof -nP -iTCP:8000 -sTCP:LISTEN
```

A Uvicorn process started with `--reload` may use both a parent reload process and a child server process.

To stop the existing development server:

```bash
pkill -f "uvicorn app.main:app"
```

Then confirm that the port is free:

```bash
lsof -nP -iTCP:8000 -sTCP:LISTEN
```

If no process is returned, restart FastAPI:

```bash
python -m uvicorn app.main:app --reload
```

---

## 25.4 Local CORS Configuration

During local development, the React application normally runs on port `5173`.

FastAPI must allow requests from the local Vite development server.

In `app/main.py`, import:

```python
from fastapi.middleware.cors import CORSMiddleware
```

After creating the FastAPI application, configure CORS:

```python
app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "http://127.0.0.1:5173",
        "http://localhost:5173",
    ],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)
```

This allows the local React dashboard to communicate with the FastAPI service while keeping the database itself inaccessible from the browser.

---

## 25.5 Start the React Dashboard

The React frontend is located in:

```text
frontend/
```

Open a second terminal and navigate to the frontend:

```bash
cd frontend
```

Install the Node dependencies:

```bash
npm install
```

Create the local frontend environment file:

```bash
cp .env.example .env
```

The development configuration should contain:

```env
VITE_API_BASE_URL=http://127.0.0.1:8000
```

Start the Vite development server:

```bash
npm run dev
```

Open the dashboard at:

```text
http://127.0.0.1:5173
```

During local development, both services must remain running:

```text
FastAPI: http://127.0.0.1:8000
React:   http://127.0.0.1:5173
```

The complete runtime path is therefore:

```text
React Dashboard
      ↓ HTTP/JSON
FastAPI Application Service
      ↓
MySQL Database
```

---

## 25.6 Current Dashboard Functionality

The React dashboard currently supports:

- Daily operational metric cards
- Dashboard metric drill-down
- Workflow-status filtering
- Document-title filtering
- Owner filtering
- Workflow start-date filtering
- Separate filtered workflow-count requests
- Keyset paging
- Loading states
- Error states
- Empty-result states
- Clickable workflow rows
- Workflow-detail drawer

Dashboard metrics are retrieved from:

```text
GET /api/dashboard/daily
```

Workflow pages are retrieved from:

```text
GET /api/workflows
```

Filtered totals are retrieved separately from:

```text
GET /api/workflows/count
```

The dashboard and workflow grid use the same filtering contract.

When a dashboard metric is selected, the metric's returned drill-down filters are passed to the workflow grid.

For example, an active-workflow metric may use:

```text
status=ACTIVE
```

while an overdue-workflow metric may use:

```text
status=ACTIVE
dateField=ExpirationDateTime
dateMode=BEFORE_NOW
```

This allows the dashboard aggregate and workflow detail grid to remain consistent.

---

## 25.7 Workflow Grid Paging

The workflow grid uses keyset paging rather than loading the entire workflow table.

Example request:

```text
GET /api/workflows?limit=20&sort=startDesc
```

Example response structure:

```json
{
  "items": [
    {
      "WorkflowID": 1,
      "DocumentTitle": "Master Services Agreement",
      "WorkflowStatusCode": "COMPLETED"
    }
  ],
  "limit": 20,
  "sort": "startDesc",
  "hasMore": true,
  "nextCursor": "..."
}
```

The React application reads:

```javascript
page.items
page.hasMore
page.nextCursor
```

The first page is requested without a cursor.

If additional rows are available, the backend returns:

```text
nextCursor
```

The frontend sends that cursor back to the same endpoint when the user selects **Load more**.

Example:

```text
GET /api/workflows?limit=20&sort=startDesc&cursor=<nextCursor>
```

This keeps the number of rows loaded into the browser small even when the underlying table contains many workflows.

---

## 25.8 Workflow Filtering

The workflow grid currently supports filters including:

```text
status
purpose
ownerId
initiatorId
title
startFrom
startTo
dateField
dateMode
```

Example:

```text
GET /api/workflows?status=ACTIVE&limit=20
```

Example title filter:

```text
GET /api/workflows?title=Agreement&limit=20
```

Example combined filter:

```text
GET /api/workflows?status=ACTIVE&ownerId=1&limit=20
```

The matching total can be retrieved separately:

```text
GET /api/workflows/count?status=ACTIVE
```

The count request is performed when filter context changes rather than once per workflow page.

---

## 25.9 Workflow Detail Drawer

Each row in the React workflow grid is clickable.

Selecting a workflow calls:

```text
GET /api/workflows/{workflow_id}/detail
```

Example:

```text
GET /api/workflows/1/detail
```

Example response structure:

```json
{
  "workflowId": 1,
  "rows": [
    {
      "WorkflowID": 1,
      "DocumentID": 2,
      "Title": "Master Services Agreement",
      "DocumentVersionID": 2,
      "VersionNumber": 1,
      "WorkflowStatus": "COMPLETED",
      "StartDateTime": "2026-01-11T09:00:00",
      "CompletionDateTime": "2026-01-13T16:00:00",
      "ExpirationDateTime": "2026-02-11T09:00:00",
      "WorkflowStepID": 1,
      "SequenceNumber": 1,
      "StepType": "REVIEW",
      "StepStatus": "COMPLETED",
      "WorkflowParticipantID": 1,
      "ParticipantName": "Marcus Reed",
      "RoleName": "Reviewer",
      "AssignedAction": "REVIEW",
      "AssignmentStatus": "COMPLETED"
    }
  ]
}
```

The React application therefore reads workflow-detail records from:

```javascript
data.rows
```

The workflow-detail drawer currently displays:

- Workflow ID
- Document title
- Workflow status
- Document version
- Workflow start date
- Workflow expiration date
- Workflow steps
- Step sequence
- Step type
- Step status
- Participant name
- Participant role
- Assigned action
- Assignment status

The endpoint may also return approval and signature information for applicable workflow steps.

Examples include:

```text
ApprovalDecision
DecisionDateTime
ApprovalComments
RejectionReason
SignatureStatus
SigningDateTime
SignatureMethod
SignatureMethodName
SignatureReference
```

These fields will be incorporated into later UI enhancements.

---

## 25.10 Metadata Endpoints

The application service also exposes metadata used by the GUI.

### Indicator Values

Example:

```text
GET /api/indicators/WORKFLOW_STATUS
```

The endpoint returns database-defined code/label values rather than requiring the React application to hardcode those choices.

Example response:

```json
{
  "indicatorName": "WORKFLOW_STATUS",
  "values": [
    {
      "code": "ACTIVE",
      "label": "Active"
    }
  ]
}
```

### Screen Definitions

Example:

```text
GET /api/screens/RECORD_SIGNATURE
```

Screen metadata may include:

```text
fieldCode
label
inputType
indicatorName
required
readOnly
minLength
maxLength
helpText
displayOrder
```

These endpoints support the project's metadata-driven GUI design.

---

## 25.11 Useful API Checks

The FastAPI Swagger page can be used to test endpoints independently of React:

```text
http://127.0.0.1:8000/docs
```

Useful checks include:

```text
GET /api/health
GET /api/dashboard/daily
GET /api/workflows?limit=20&sort=startDesc
GET /api/workflows/count
GET /api/workflows?status=ACTIVE&limit=20
GET /api/indicators/WORKFLOW_STATUS
GET /api/screens/RECORD_SIGNATURE
GET /api/workflows/{workflow_id}/detail
```

The workflow endpoint should return rows under:

```javascript
items
```

The workflow-detail endpoint should return rows under:

```javascript
rows
```

These are separate API response contracts.

---

## 25.12 Current Application Flow

The currently implemented application flow is:

```text
MySQL Database
      ↓
FastAPI Application Service
      ↓
Dashboard Metrics
      ↓
Paged Workflow Grid
      ↓
Workflow Selection
      ↓
Workflow Detail Drawer
```

The current dashboard is intended to demonstrate database-backed operational retrieval rather than to act as a production e-signature application.

Planned UI additions include:

- Approval-specific detail display
- Signature-specific detail display
- Allowed workflow actions
- Metadata-driven workflow-action forms
- Review completion actions
- Approval actions
- Signature actions
- Workflow cancellation
- Dashboard and grid refresh after successful mutations

# 26. Data Warehouse, ETL, DuckDB, Parquet, and Reporting

The project includes a separate analytical pipeline in addition to the operational MySQL database used by the application.

The operational application and analytical pipeline are intentionally separated:

```text
React GUI
    ↓
FastAPI Application Service
    ↓
MySQL Operational Data Store (ODS)
    ↓
Python ETL
    ↓
Apache Parquet columnar files
    ↓
DuckDB analytical warehouse
    ↓
MySQL reporting database
    ↓
BI-style reporting queries
```

The ODS remains responsible for transactional workflow operations and database-enforced business rules. The warehouse is optimized for historical aggregation and reporting.

The warehouse pipeline supports:

- Columnar Parquet storage
- DuckDB analytical queries
- Dimensional/star-schema modeling
- Incremental watermark-based loading
- ETL run tracking
- Reject quarantine
- Duplicate protection
- Workflow-level analytical snapshots
- Audit-event facts
- MySQL BI/reporting tables
- Simulated Power BI queries
- ODS-to-warehouse reconciliation

---

## 26.1 Warehouse Repository Structure

The warehouse implementation is kept separate from the operational database build:

```text
warehouse/
├── __init__.py
├── .env
├── config.example.env
├── requirements.txt
│
├── sql/
│   ├── 001_etl_control.sql
│   └── 002_reporting_schema.sql
│
├── etl/
│   ├── __init__.py
│   └── run_etl.py
│
├── queries/
│   └── 001_bi_pull.sql
│
└── data/
    ├── .gitkeep
    ├── warehouse.duckdb
    ├── dim_date.parquet
    ├── dim_user.parquet
    ├── dim_document.parquet
    ├── dim_workflow_purpose.parquet
    ├── dim_workflow_status.parquet
    ├── dim_event_type.parquet
    ├── fact_workflow/
    │   └── run_<RunID>.parquet
    └── fact_workflow_event/
        └── year=<YYYY>/
            └── month=<MM>/
                └── run_<RunID>.parquet
```

Files under `warehouse/data/` are generated warehouse output and should not normally be committed to Git.

The repository `.gitignore` should include:

```gitignore
warehouse/.env
warehouse/data/*
!warehouse/data/.gitkeep
```

---

## 26.2 Warehouse Python Dependencies

Activate the project virtual environment:

```bash
source .venv/bin/activate
```

Install the warehouse dependencies:

```bash
python -m pip install -r warehouse/requirements.txt
```

The warehouse uses:

```text
duckdb
pandas
mysql-connector-python
python-dotenv
```

DuckDB is used as the analytical SQL engine. Apache Parquet provides the physical columnar storage.

---

## 26.3 Warehouse Configuration

Copy the example configuration if a local warehouse configuration has not yet been created:

```bash
cp warehouse/config.example.env warehouse/.env
```

Configure the local MySQL connection information in:

```text
warehouse/.env
```

Example structure:

```env
ODS_DB_HOST=127.0.0.1
ODS_DB_PORT=3306
ODS_DB_USER=<local ETL-capable MySQL user>
ODS_DB_PASSWORD=<local secret>
ODS_DB_NAME=document_portal_upgrade_demo

WAREHOUSE_DB_HOST=127.0.0.1
WAREHOUSE_DB_PORT=3306
WAREHOUSE_DB_USER=<local ETL-capable MySQL user>
WAREHOUSE_DB_PASSWORD=<local secret>

ETL_DB_NAME=document_portal_etl
REPORTING_DB_NAME=document_portal_reporting

WAREHOUSE_DATA_DIR=warehouse/data
ETL_OVERLAP_ROWS=500
```

The ETL account requires:

- `SELECT` access to the operational ODS
- read/write access to `document_portal_etl`
- read/write access to `document_portal_reporting`

Do not commit `warehouse/.env`.

---

## 26.4 Create the ETL Control Database

The ETL control database tracks pipeline execution separately from the operational application.

Run:

```bash
mysql -u root -p < warehouse/sql/001_etl_control.sql
```

A successful redirected MySQL script may return no terminal output.

Verify the database:

```bash
mysql -u root -p
```

Then:

```sql
SHOW DATABASES LIKE 'document_portal_etl';

USE document_portal_etl;

SHOW TABLES;
```

Expected ETL control tables include:

```text
ETLRun
ETLReject
ETLDimensionKey
ETLLoadedAudit
```

### ETLRun

`ETLRun` records one row per ETL execution, including:

- run start and completion time
- previous watermark
- resulting watermark
- rows read
- rows loaded
- rows rejected
- execution status
- error information

Failed ETL runs are intentionally retained for lineage and troubleshooting.

### ETLReject

Rows that cannot be transformed or resolved are quarantined in `ETLReject` rather than silently discarded.

### ETLDimensionKey

This table preserves stable warehouse surrogate-key mappings.

### ETLLoadedAudit

This table records source `AuditLogID` values that have already been successfully loaded and prevents duplicate event facts during overlapping incremental extraction.

---

## 26.5 Create the Reporting Database

Create the BI/reporting database:

```bash
mysql -u root -p < warehouse/sql/002_reporting_schema.sql
```

Verify:

```sql
SHOW DATABASES LIKE 'document_portal_reporting';

USE document_portal_reporting;

SHOW TABLES;
```

Expected reporting tables include:

```text
rpt_quarterly_workflow_performance
rpt_monthly_workflow_status
rpt_monthly_event_volume
```

The reporting database represents the serving layer that a BI tool such as Power BI could query.

Power BI itself is not required for this project; SQL queries against these tables simulate BI pulls.

---

## 26.6 Warehouse Star Schema

The analytical warehouse contains two primary fact structures.

### `fact_workflow`

Grain:

```text
one current analytical row per Workflow
```

Measures include:

- `IsCompleted`
- `IsRejected`
- `IsCancelled`
- `IsExpired`
- `IsOverdue`
- `HoursToComplete`
- `ParticipantCount`

The physical Parquet files may contain multiple versions of a workflow from multiple ETL runs.

The DuckDB `fact_workflow` view selects the latest version for each `WorkflowID`.

### `fact_workflow_event`

Grain:

```text
one row per loaded AuditLog event
```

Measures and identifiers include:

- `SourceAuditLogID`
- `WorkflowID`
- `DateKey`
- `UserKey`
- `DocumentKey`
- `PurposeKey`
- `EventTypeKey`
- `EventDateTime`
- `EventCount`

The DuckDB view de-duplicates by `SourceAuditLogID` so retrying or overlapping ETL loads does not create duplicate logical events.

### Dimensions

The warehouse includes:

```text
dim_date
dim_user
dim_document
dim_workflow_purpose
dim_workflow_status
dim_event_type
```

Dimensions use warehouse surrogate keys while preserving ODS identifiers for source traceability.

An unknown member with warehouse key `-1` is used when an optional relationship cannot be resolved.

---

## 26.7 Run the Initial Warehouse Load

From the repository root with the virtual environment active:

```bash
python -m warehouse.etl.run_etl
```

An initial successful run prints output similar to:

```text
ETL run 1 started (watermark 0 -> 819)
ETL run 1 succeeded.
Rows read=<n>, loaded=<n>, rejected=<n>
New watermark=819
```

The exact values depend on the current ODS contents.

On the first successful load:

- dimensions are rebuilt from the ODS
- all current workflows are loaded into the workflow fact
- eligible audit events are loaded into the event fact
- Parquet files are generated
- DuckDB views are created or refreshed
- BI reporting tables are refreshed
- the ODS audit watermark is stored in `ETLRun`

A failed run does not advance the successful watermark.

---

## 26.8 Verify Generated Parquet and DuckDB Files

After a successful ETL run:

```bash
find warehouse/data -type f | sort
```

Expected output includes files such as:

```text
warehouse/data/warehouse.duckdb
warehouse/data/dim_date.parquet
warehouse/data/dim_user.parquet
warehouse/data/dim_document.parquet
warehouse/data/dim_workflow_purpose.parquet
warehouse/data/dim_workflow_status.parquet
warehouse/data/dim_event_type.parquet
warehouse/data/fact_workflow/run_<RunID>.parquet
warehouse/data/fact_workflow_event/year=<YYYY>/month=<MM>/run_<RunID>.parquet
```

The `.parquet` files are the physical columnar warehouse storage.

`warehouse.duckdb` stores the analytical catalog and views used to query those files.

---

## 26.9 Query the DuckDB Warehouse

DuckDB can be queried directly through Python.

Use a read-only connection for manual verification:

```bash
python
```

Then:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT COUNT(*)
            FROM fact_workflow
            """
        ).fetchall()
    )
```

Do not copy the Python shell markers `>>>` or `...`; they are displayed by the interpreter and are not part of the code.

The context manager closes the DuckDB connection automatically.

This is important because DuckDB may prevent another process from opening the same persistent database file while a conflicting connection still holds a lock.

To identify a process currently holding the DuckDB file on macOS:

```bash
lsof warehouse/data/warehouse.duckdb
```

---

## 26.10 Verify Workflow Status Aggregation in DuckDB

Example analytical query:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT
                s.DisplayName AS WorkflowStatus,
                COUNT(*) AS WorkflowCount
            FROM fact_workflow f
            JOIN dim_workflow_status s
              ON s.StatusKey = f.StatusKey
            GROUP BY s.DisplayName
            ORDER BY s.DisplayName
            """
        ).fetchall()
    )
```

This demonstrates warehouse-style aggregation over a fact/dimension model rather than querying the normalized ODS directly.

---

## 26.11 Verify Event De-Duplication

The number of logical event rows should equal the number of unique source audit IDs:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT
                COUNT(*) AS TotalRows,
                COUNT(DISTINCT SourceAuditLogID)
                    AS UniqueSourceRows
            FROM fact_workflow_event
            """
        ).fetchall()
    )
```

The two values should match.

Example:

```text
[(427, 427)]
```

A mismatch indicates duplicate logical event facts and should be investigated.

---

## 26.12 Verify ETL Run History

Connect to MySQL:

```bash
mysql -u root -p
```

Then:

```sql
USE document_portal_etl;

SELECT
    RunID,
    StartDateTime,
    EndDateTime,
    PreviousWatermark,
    NewWatermark,
    RowsRead,
    RowsLoaded,
    RowsRejected,
    RunStatus,
    ErrorMessage
FROM ETLRun
ORDER BY RunID;
```

Recent successful runs should have:

```text
RunStatus = SUCCEEDED
```

The most recent successful `NewWatermark` should match the current processed ODS audit watermark.

Failed runs remain in this table and provide ETL execution history.

---

## 26.13 Check ETL Rejects

Run:

```sql
USE document_portal_etl;

SELECT
    RejectReason,
    COUNT(*) AS RejectCount
FROM ETLReject
GROUP BY RejectReason
ORDER BY RejectCount DESC;
```

Zero rejected rows is valid.

If rejected rows exist, they should have a recorded and explainable rejection reason.

Inspect individual rejects with:

```sql
SELECT
    RejectID,
    RunID,
    SourceTable,
    SourceRecordID,
    RejectReason,
    SourcePayload,
    RejectedDateTime
FROM ETLReject
ORDER BY RejectID;
```

`SourcePayload` is stored as valid MySQL JSON so rejected source data remains available for diagnosis and possible reprocessing.

---

## 26.14 Verify ETL Row Reconciliation

For successful ETL runs:

```sql
SELECT
    RunID,
    RowsRead,
    RowsLoaded,
    RowsRejected,
    RowsLoaded + RowsRejected AS AccountedFor
FROM ETLRun
WHERE RunStatus = 'SUCCEEDED'
ORDER BY RunID;
```

For event rows processed during a run, the pipeline should be able to explain the relationship among rows read, loaded, previously processed through the overlap window, and rejected.

Any rejected records should be visible in `ETLReject`; records should not disappear silently.

---

## 26.15 Verify ODS-to-Warehouse Workflow Counts

Check the operational database:

```sql
USE document_portal_upgrade_demo;

SELECT COUNT(*) AS ODSWorkflowCount
FROM Workflow;
```

Then query the warehouse:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT COUNT(*) AS WarehouseWorkflowCount
            FROM fact_workflow
            """
        ).fetchall()
    )
```

Because `fact_workflow` exposes the latest analytical version of each workflow, the current warehouse workflow count should reconcile with the ODS workflow count after a successful ETL load.

---

## 26.16 Check Unknown Warehouse Keys

Unknown key `-1` is intentional for valid missing optional relationships.

For workflow facts, however, required analytical relationships should normally resolve successfully.

Check:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT COUNT(*)
            FROM fact_workflow
            WHERE OwnerUserKey = -1
               OR DocumentKey = -1
               OR PurposeKey = -1
               OR StatusKey = -1
            """
        ).fetchall()
    )
```

For the current seeded workflow data, the expected result should normally be:

```text
[(0,)]
```

Event facts may legitimately use `UserKey = -1` when the corresponding source event has no human actor, such as a system-generated operation.

---

## 26.17 Test the Incremental Intraday Load

The warehouse uses `AuditLogID` as its source watermark.

First record the latest successful ETL watermark:

```sql
USE document_portal_etl;

SELECT
    RunID,
    PreviousWatermark,
    NewWatermark
FROM ETLRun
WHERE RunStatus = 'SUCCEEDED'
ORDER BY RunID DESC
LIMIT 1;
```

Then inspect the current ODS watermark:

```sql
USE document_portal_upgrade_demo;

SELECT MAX(AuditLogID) AS CurrentODSWatermark
FROM AuditLog;
```

Perform a controlled workflow operation through the GUI, for example:

```text
review completion
approval
signature
cancellation
rejection
```

The operation should create new ODS audit activity.

Verify:

```sql
SELECT MAX(AuditLogID) AS CurrentODSWatermark
FROM AuditLog;
```

The value should now be greater than the prior ETL watermark.

Run ETL again:

```bash
python -m warehouse.etl.run_etl
```

Then:

```sql
USE document_portal_etl;

SELECT
    RunID,
    PreviousWatermark,
    NewWatermark,
    RowsRead,
    RowsLoaded,
    RowsRejected,
    RunStatus
FROM ETLRun
ORDER BY RunID;
```

A successful incremental run should demonstrate:

```text
PreviousWatermark = prior successful NewWatermark
NewWatermark      = newer ODS AuditLog watermark
RunStatus         = SUCCEEDED
```

Only newly relevant source events should create new logical event facts.

This demonstrates the required intraday incremental-load behavior.

---

## 26.18 Test ETL Idempotency

Without making any additional application changes, run ETL again:

```bash
python -m warehouse.etl.run_etl
```

The watermark should not incorrectly advance beyond the current ODS maximum.

Event facts must remain unique.

Verify again:

```python
import duckdb

with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    print(
        con.execute(
            """
            SELECT
                COUNT(*),
                COUNT(DISTINCT SourceAuditLogID)
            FROM fact_workflow_event
            """
        ).fetchall()
    )
```

The two counts must remain equal.

The ETL intentionally reprocesses an overlap window around the prior watermark while using loaded-source tracking and DuckDB de-duplication to prevent duplicate logical events.

---

## 26.19 Why ACTIVE Workflows May Be Recomputed

`AuditLog` is append-only and provides a suitable watermark for new events.

However, an ACTIVE workflow can become overdue merely because time passes, even when no new workflow event is written.

Therefore incremental ETL runs also refresh active workflow snapshots.

This allows derived fields such as:

```text
IsOverdue
```

to remain correct without requiring a new `AuditLog` row.

The physical workflow fact therefore stores run-versioned workflow snapshots, while the DuckDB `fact_workflow` view exposes only the latest row for each `WorkflowID`.

---

## 26.20 Verify the Reporting Database

Connect to MySQL:

```bash
mysql -u root -p
```

Then:

```sql
USE document_portal_reporting;

SELECT COUNT(*)
FROM rpt_quarterly_workflow_performance;

SELECT COUNT(*)
FROM rpt_monthly_workflow_status;

SELECT COUNT(*)
FROM rpt_monthly_event_volume;
```

Each reporting table should contain data after a successful warehouse load.

Reporting tables are refreshed from the warehouse rather than directly from the operational application database.

---

## 26.21 Simulated Power BI Pull

The reporting database represents the layer that Power BI or another BI tool would query.

Power BI itself is not required.

Run the supplied BI query script:

```bash
mysql -u root -p < warehouse/queries/001_bi_pull.sql
```

Or run the primary quarterly report manually:

```sql
USE document_portal_reporting;

SELECT
    ReportYear,
    ReportQuarter,
    Organization,
    WorkflowPurpose,

    WorkflowsStarted,
    WorkflowsCompleted,
    WorkflowsRejected,
    WorkflowsCancelled,
    WorkflowsExpired,

    CompletionRate,
    AverageHoursToComplete,
    OverdueWorkflowCount,

    DataAsOf

FROM rpt_quarterly_workflow_performance

ORDER BY
    ReportYear,
    ReportQuarter,
    Organization,
    WorkflowPurpose;
```

This report is the workflow-domain equivalent of a BI query such as quarterly revenue and profit by region.

The workflow system instead reports measures such as:

```text
workflow volume
completion count
rejection count
cancellation count
expiration count
completion rate
average completion duration
overdue workflow count
```

grouped by:

```text
year
quarter
organization
workflow purpose
```

---

## 26.22 Additional BI Reporting Queries

### Monthly Workflow Status

```sql
USE document_portal_reporting;

SELECT
    ReportYear,
    ReportMonth,
    Organization,
    WorkflowStatus,
    WorkflowCount,
    DataAsOf
FROM rpt_monthly_workflow_status
ORDER BY
    ReportYear,
    ReportMonth,
    Organization,
    WorkflowStatus;
```

### Monthly Workflow Event Volume

```sql
SELECT
    ReportYear,
    ReportMonth,
    Organization,
    EventType,
    EventCount,
    DataAsOf
FROM rpt_monthly_event_volume
ORDER BY
    ReportYear,
    ReportMonth,
    Organization,
    EventType;
```

`DataAsOf` identifies when the reporting data was last refreshed and allows BI consumers to determine report freshness.

---

## 26.23 End-to-End Warehouse Acceptance Test

A complete warehouse verification should follow this sequence:

```text
1. Confirm the ODS is operational.

2. Confirm:
   document_portal_etl
   document_portal_reporting
   both exist.

3. Run:
   python -m warehouse.etl.run_etl

4. Confirm the ETL run is SUCCEEDED.

5. Confirm Parquet files were created.

6. Query fact_workflow through DuckDB.

7. Query fact_workflow_event through DuckDB.

8. Verify:
   COUNT(*) =
   COUNT(DISTINCT SourceAuditLogID)

9. Reconcile:
   ODS Workflow count =
   DuckDB fact_workflow count

10. Verify reporting tables contain data.

11. Run the BI reporting queries.

12. Record the current watermark.

13. Perform a workflow operation in the GUI.

14. Confirm the ODS AuditLog watermark increases.

15. Run ETL again.

16. Confirm:
    old watermark → new watermark

17. Confirm the changed workflow/reporting data is refreshed.

18. Run ETL again without changing the ODS.

19. Confirm no duplicate event facts are introduced.
```

Passing this sequence demonstrates the complete analytical path:

```text
ODS
 ↓
incremental ETL
 ↓
validation / rejection handling
 ↓
Parquet columnar warehouse
 ↓
DuckDB dimensional analytics
 ↓
MySQL reporting database
 ↓
BI-style aggregate query
```

---

## 26.24 DuckDB File-Locking Troubleshooting

DuckDB uses a persistent local database file:

```text
warehouse/data/warehouse.duckdb
```

If another Python process still holds a conflicting connection, an operation may fail with an error similar to:

```text
Could not set lock on file ... warehouse.duckdb
Conflicting lock is held ...
```

On macOS, identify the process with:

```bash
lsof warehouse/data/warehouse.duckdb
```

If the process is an obsolete Python session, close the DuckDB connection:

```python
con.close()
```

or exit that Python session.

For manual queries, prefer:

```python
with duckdb.connect(
    "warehouse/data/warehouse.duckdb",
    read_only=True
) as con:
    ...
```

This ensures the connection is closed when the query finishes.

Do not leave unnecessary write-capable DuckDB connections open while running the ETL process.

---

## 26.25 Warehouse Troubleshooting

### Access denied to the ETL or reporting database

If MySQL returns an error such as:

```text
Access denied ... to database 'document_portal_etl'
```

verify that the configured warehouse database user has privileges on:

```text
document_portal_etl
document_portal_reporting
```

### SELECT denied on an ODS table

If ETL returns an error such as:

```text
SELECT command denied ... for table 'AuditLog'
```

the configured ODS account does not have sufficient extraction privileges.

The ETL user must be able to read the required ODS source tables.

### Invalid JSON in ETLReject

`ETLReject.SourcePayload` is a MySQL JSON column.

Pandas missing values such as `NaN` and `NaT` must be converted to JSON `null` before inserting rejected source payloads.

The ETL serializer normalizes pandas missing values before calling `json.dumps(..., allow_nan=False)`.

### A failed run appears in ETLRun

This is expected.

Failed ETL executions remain in `ETLRun` for lineage.

Only successful runs are used when determining the last valid warehouse watermark.

---

## 26.26 Warehouse Design Summary

The implemented warehouse architecture is:

```text
Operational MySQL ODS
        ↓
incremental AuditLog watermark extraction
        ↓
Python transformation and validation
        ↓
ETLRun / ETLReject control metadata
        ↓
Parquet columnar dimensions and facts
        ↓
DuckDB analytical views
        ↓
MySQL reporting tables
        ↓
BI-style aggregate SQL
```

This keeps operational workflow processing isolated from historical analytical workloads while providing a reproducible path from source transaction data to BI-ready reporting.

---

# 27. Clean Reproduction Procedure

A new evaluator should be able to reproduce the database with the following process:

```bash
git clone <repository-url>
cd Digital-Document-Signing-Portal
```

Create and activate the Python environment:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
```

Create local configuration:

```bash
cp build/config.example.env build/.env
```

Configure the local MySQL credentials in:

```text
build/.env
```

Then execute the tagged build:

```bash
./build/build_database.sh \
    sanikadeshmukh3 \
    Digital-Document-Signing-Portal \
    v1.0.0 \
    document_portal_demo
```

The expected result is a successfully initialized and validated database containing the required schema, programmable objects, security objects, reference data, sample data, and validation evidence.

---


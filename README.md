# Digital Document Workflow and E-Signing Portal

A database-backed document workflow and electronic-signing portal built for a database systems final project.

The system manages document versions, workflow routing, participant assignments, reviews, approvals, simulated electronic signatures, audit history, operational dashboards, and analytical reporting.

The project includes:

- a normalized MySQL operational data store (ODS)
- database-owned workflow and integrity rules
- a FastAPI application service
- a React/Vite operational GUI
- cursor-paged workflow and audit grids
- metadata-driven fields and indicator values
- temporal audit history
- a separate analytical warehouse and reporting pipeline
- reproducible tagged database builds
- realistic scale-test data

---

## Final Release

### Validated database release

The final database implementation was successfully reproduced and validated from:

```text
v1.8.1
```

Final clean demonstration database:

```text
document_portal_final_demo
```

This release was built from the exact Git tag, passed the complete database build and validation process, and was then populated once with the final scale dataset.

### Final submission tag

`v1.8.1` should remain immutable because it identifies the exact database release used for final validation.

After the final FRD, TDD, ERDs, testing documentation, and traceability matrix are committed, the complete project submission should be tagged:

```text
v1.9.0
```

Do not move or overwrite either release tag after it has been pushed.

---

## Project Architecture

The project is divided into operational and analytical layers.

### Part 1 — Operational System

```text
React / Vite GUI
        |
        | HTTP / JSON
        v
FastAPI Application Service
        |
        | parameterized queries
        | stored procedures
        v
MySQL Operational Database
```

The GUI never accesses the database directly.

The application service is responsible for:

- API request validation
- parameterized database access
- translating database business-rule failures into HTTP responses
- server-side filtering
- bounded page sizes
- keyset/cursor pagination
- workflow and audit retrieval
- metadata-driven form support

The MySQL database remains the authoritative layer for workflow state, authorization rules, lifecycle enforcement, referential integrity, audit capture, and transactional behavior.

### Part 2 — Analytics and Reporting

```text
MySQL ODS
   |
   | incremental extraction
   v
Parquet / ZSTD columnar files
   |
   v
DuckDB Analytical Warehouse
   |
   | aggregate refresh
   v
Separate MySQL Reporting Database
   |
   v
BI-style reporting queries
```

Operational and analytical workloads are intentionally separated.

The warehouse/reporting pipeline supports:

- incremental extraction using watermarks
- overlap-safe incremental loads
- ETL load auditing
- rejected-row handling
- surrogate dimension keys
- unknown dimension members
- analytical fact/dimension structures
- partitioned event data
- aggregate reporting
- reporting `DataAsOf` metadata
- rerun/idempotency checks
- source-to-reporting reconciliation

---

## Core Business Model

The primary operational entities are:

```text
User
Role
UserRole

Document
DocumentVersion

Workflow
WorkflowStep
WorkflowParticipant

ApprovalDecision
Signature

ReferenceData
AuditLog
```

### Document versions

`DocumentVersion` is modeled as a weak entity of `Document`.

Its business identity is:

```text
(DocumentID, VersionNumber)
```

A separate `DocumentVersionID` is retained as a technical identifier for references from workflows and signatures.

The database guarantees that a document cannot have more than one `CURRENT` version.

That rule is enforced both through the controlled document-version procedure and database triggers, so direct SQL cannot create a conflicting current version.

When a workflow begins, its document version is locked and remains the exact version associated with later approval and signature actions.

---

## Workflow Capabilities

The system supports:

- review
- acknowledgement
- approval
- signature
- sequential workflow steps
- parallel workflow groups
- required and optional assignments
- assignment-specific roles
- active-work validation
- predecessor validation
- workflow cancellation
- workflow rejection
- workflow expiration
- successful workflow completion

Workflow behavior is enforced primarily through stored procedures, functions, triggers, constraints, and transactions rather than being trusted to the GUI.

Important protections include:

- only eligible assigned users may complete participant actions
- required predecessor work must finish before later work activates
- finalized decisions and signatures are append-only
- active workflows remain tied to their locked document version
- terminal workflows cannot accept ordinary participant completion
- an expired workflow cannot accept a participant completion even before the scheduled expiration sweep runs
- cancellation, rejection, and expiration preserve historical completed work
- invalid actions fail without leaving partial state

---

## Electronic Signatures

The project records simulated internal electronic-signature events.

Each signature is associated with:

- the workflow participant
- the exact `DocumentVersionID`
- signing date/time
- signature status
- signature method
- signature reference

Cryptographic signatures, certificate authorities, PKI validation, notarization, legal identity proofing, and external products such as DocuSign or Adobe Sign are intentionally outside the scope of this project.

A cryptographic signature hash is therefore not required for the current implementation.

---

## Indicator Values and Metadata-Driven UI

Controlled business codes are stored in `ReferenceData`.

Examples include:

- workflow status
- step status
- participant status
- assigned action
- approval decision
- signature status
- document status
- document classification
- workflow purpose

Database validation functions and triggers ensure that a foreign key referencing `ReferenceData` belongs to the correct logical indicator domain.

This prevents a valid ID from the wrong domain from being accepted.

The application also exposes metadata-driven screen and field definitions so that form fields, dropdown values, and validation behavior can be driven by database metadata rather than duplicated as hard-coded frontend lists.

---

## Operational Dashboard and Workflow Grid

The GUI provides an operational dashboard with drill-down into the workflow grid.

Dashboard selections carry filter context into the underlying workflow query.

The workflow grid supports:

- status filtering
- purpose filtering
- document-title filtering
- owner filtering
- date filtering
- cursor-based paging
- configurable rows per page
- Previous / Next navigation
- workflow detail drill-down

The backend caps the number of rows returned per request.

The grid uses keyset/cursor pagination rather than loading the complete workflow table into the browser.

---

## Temporal Audit Trail

The project implements a full temporal audit trail for the core mutable entities:

```text
Document
DocumentVersion
Workflow
WorkflowStep
WorkflowParticipant
```

Each core table has a matching history table:

```text
DocumentHistory
DocumentVersionHistory
WorkflowHistory
WorkflowStepHistory
WorkflowParticipantHistory
```

Each history version stores:

- all source-record values
- `ValidFrom`
- `ValidTo`
- change type
- portal actor where available
- database login

History rows are captured automatically by database triggers.

The history tables are append-only.

### Audit grid

`vw_AuditGrid` combines the temporal history tables into one denormalized audit source.

One audit-grid row represents one important attribute change and includes:

- event time
- entity
- record ID
- workflow/document context
- attribute
- old value
- new value
- change type
- actor

The GUI provides an Audit Trail screen with:

- table/entity filter
- record ID filter
- workflow filter
- user filter
- date range filtering
- configurable rows per page
- cursor-based Previous / Next paging
- record timeline
- as-of record snapshot

The final scaled demonstration database contains thousands of audit-grid rows, allowing the audit screen and paging behavior to be demonstrated at realistic volume.

---

## Transaction and Integrity Controls

The database uses explicit transactions and exception handlers for multi-record business operations.

Examples include:

- workflow initiation
- review/acknowledgement completion
- approval decisions
- signatures
- workflow cancellation
- document-version creation
- workflow expiration

A database error during one of these operations causes the entire business transaction to roll back.

Dedicated rollback testing verifies that a forced downstream failure during approval processing leaves no partial:

- approval decision
- participant completion
- workflow transition
- audit event
- temporal history change

The database also enforces:

- primary and foreign keys
- composite business keys
- unique assignment/action records
- one approval decision per assignment
- one signature per assignment
- role/assignment consistency
- reference-data domain correctness
- finalized-row immutability
- document-version locking
- one-current-version-per-document
- workflow lifecycle rules

---

## Security and Entitlements

The project includes MySQL roles for:

```text
document_portal_app
document_portal_reporter
document_portal_auditor
document_portal_admin
```

Application behavior also enforces business entitlements such as:

- document ownership
- participant identity
- required participant role
- workflow state
- workflow-step state
- participant-assignment state
- predecessor completion

Authentication itself is simulated for the course project. The application uses a selected user ID to represent the current portal actor.

Production authentication, SSO, and external identity providers are outside scope.

---

## Database Build

The database is built from an exact Git release tag rather than from a changing branch.

The build process:

1. retrieves the repository
2. fetches the requested Git tag
3. checks out that exact release
4. resolves and records the commit SHA
5. validates `database/manifest.txt`
6. executes SQL scripts in dependency order
7. loads reference and sample data
8. runs object validation
9. runs data validation
10. runs smoke tests
11. records the final build result

`database/manifest.txt` is the authoritative execution order.

Demo/failure scripts are intentionally excluded from the normal manifest because they modify database state.

---

## Prerequisites

Required software:

```text
Git
Python 3
MySQL 8.x
MySQL command-line client
Bash-compatible shell
```

Create a Python environment:

```bash
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r requirements.txt
```

Create local database configuration:

```bash
cp build/config.example.env build/.env
```

Configure:

```text
DB_HOST=127.0.0.1
DB_PORT=3306

DB_ADMIN_USER=root
DB_ADMIN_PASSWORD=<local password>

ALLOW_DATABASE_RECREATE=NO
WORK_ROOT=.build-work
```

Real credentials must never be committed.

---

## Reproducing the Validated Database Release

The validated database release is:

```text
v1.8.1
```

Build it into a new database:

```bash
./build/build_database.sh \
    sanikadeshmukh3 \
    Digital-Document-Signing-Portal \
    v1.8.1 \
    document_portal_final_demo
```

For final/release builds:

```text
ALLOW_DATABASE_RECREATE=NO
```

should be used so an existing database is never silently replaced.

A successful build must complete all object, data, audit-history, and smoke validations without error.

---

## Scale Dataset

After a successful clean build, realistic scale data can be loaded with:

```bash
python database/04_seed/scale/generate_scale_data.py \
    --database document_portal_final_demo \
    --bundles 190
```

The final demonstration database was populated with:

```text
190 generated workflows
```

The generator is reproducible and produces a realistic mixture of:

### Workflow purposes

```text
FULL_REVIEW_APPROVAL_SIGNATURE
REVIEW
APPROVAL
SIGNATURE
```

Depending on purpose, a generated workflow contains between one and three steps.

### Workflow outcomes

```text
ACTIVE
COMPLETED
REJECTED
CANCELLED
EXPIRED
```

Generated history spans an extended time range and includes multiple fictional organizations, varying completion durations, rejection rates, due dates, decisions, signatures, and audit events.

The scale generator should be run **once** against the final demonstration database.

Completed `Signature` and `ApprovalDecision` rows are intentionally immutable, so regenerating committed scale data requires a new clean database build.

---

## Scale Verification

Useful checks after scale generation include:

```sql
SELECT COUNT(*) AS ScaleDocuments
FROM Document
WHERE Title LIKE 'SCALE-DOC-%';
```

```sql
SELECT COUNT(*) AS ScaleWorkflows
FROM Workflow w
JOIN Document d
  ON d.DocumentID = w.DocumentID
WHERE d.Title LIKE 'SCALE-DOC-%';
```

The final scaled database should contain:

```text
190 scale documents
190 scale workflows
```

Workflow step count varies because the generator includes both single-step and full three-step workflow purposes.

The final validated scale load produced workflows containing between:

```text
1 and 3 steps
```

Additional final checks should confirm:

```text
no document has more than one CURRENT version
no workflow participant has duplicate signatures
no workflow participant has duplicate approval decisions
audit history contains substantial scale data
workflow and audit pagination operate correctly
```

---

## Application Service

Run the FastAPI application service from the project root:

```bash
uvicorn app.main:app --reload
```

API documentation is available at:

```text
http://127.0.0.1:8000/docs
```

The service exposes APIs for:

- system health
- indicator values
- screen metadata
- metadata validation
- workflow listing/counting
- dashboard metrics
- workflow details
- workflow actions
- participant actions
- audit search
- audit snapshots

The GUI communicates only with this service.

---

## Validation and Demonstration

The project includes automated build-time validation for:

- required tables
- keys and constraints
- indexes
- views
- functions
- procedures
- triggers
- database roles
- indicator/reference-data integrity
- business-state invariants
- audit-history table/source alignment
- audit capture integrity
- append-only history protection
- one-current-version integrity

Separate demonstration tests cover success and failure scenarios such as:

- workflow activation
- role and assignment enforcement
- predecessor enforcement
- completed-action immutability
- cancellation
- expiration
- document-version locking
- one-current-version protection
- rollback after a forced downstream failure
- audit reconstruction

The final clean database should not be used for destructive failure demonstrations after it has been scaled. Those tests should be run against disposable test databases.

---

## Important Final Project Artifacts

The final submission includes:

```text
README
Functional Requirements Document (FRD)
Technical Design Document (TDD)
ODS ERD
Warehouse / Reporting ERD or architecture model
Testing Plan / test evidence
Traceability Matrix
final build evidence
```

The documentation should correspond to the final implementation and should reference the validated database release where appropriate.

---

## Out of Scope

The project intentionally does not implement:

- production authentication or SSO
- external identity providers
- real document-file storage
- document editing
- email/SMS/push delivery
- DocuSign or Adobe Sign integration
- cryptographic digital signatures
- certificate authorities or PKI
- notarization
- legal identity proofing
- production confidential data
- legal enforceability claims
- enterprise records-retention/destruction services

The project models and enforces the database, workflow, audit, and reporting behavior required for the course rather than attempting to reproduce a commercial e-signature platform.

---

## Repository

```text
sanikadeshmukh3/Digital-Document-Signing-Portal
```

Validated database release:

```text
v1.8.1
```

Planned complete submission release after documentation finalization:

```text
v1.9.0
```
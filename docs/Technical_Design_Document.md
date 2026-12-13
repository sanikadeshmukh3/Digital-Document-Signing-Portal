**Document Workflow and E-signing Portal**

# Technical Design Document

Prepared by: Ismael Anwar, Sanika Deshmukh

Course: 01:198:437:01

Date: 10/03/2026

Version: 2.0

Repository Location: https://github.com/sanikadeshmukh3/Digital-Document-Signing-Portal

## 1. System Architecture and Component Design

### 1.1 Architecture Overview

The Document Workflow Management System uses a layered architecture that separates the user interface, application services, operational database, and analytical reporting environment.

The system has two primary data flows:

- **Operational workflow:** React frontend → FastAPI application → MySQL Operational Data Store (ODS).
- **Analytical reporting:** MySQL ODS → Python ETL pipeline → Parquet data files → DuckDB query engine.

MySQL serves as the authoritative source for transactional data. The Python ETL pipeline extracts and transforms operational data into analytical datasets stored in Parquet format. DuckDB provides the query environment for these datasets, allowing reporting workloads to operate separately from the operational database.

### 1.2 High-Level Architecture

| Layer | Technology | Primary Responsibilities |
| --- | --- | --- |
| Presentation | React, Vite | Workflow dashboard, searchable grid, document forms, workflow actions, audit interface. |
| Application | Python, FastAPI | REST API, request validation, database coordination, response handling. |
| Operational Database | MySQL 8 | Workflows, documents, versions, assignments, users, approvals, signatures, audit history. |
| Database Logic | MySQL procedures, triggers, views | Business rules, workflow transitions, authorization checks, data validation, historical records. |
| ETL | Python | Extracts operational data, transforms records, and performs incremental warehouse loads. |
| Analytical Storage | Parquet | Stores dimensional and fact datasets in columnar files. |
| Analytical Query Engine | DuckDB | Queries Parquet datasets and supports analytical views and reporting. |

System interaction:

```
React Frontend → FastAPI → MySQL ODS → Python ETL → Parquet Files → DuckDB
```

The first three components handle operational transactions. The ETL process transfers selected operational data into a separate analytical environment. Parquet provides the warehouse's columnar storage, while DuckDB provides the query engine used to access and analyze that data.

### 1.3 Frontend and Application Service

#### Frontend Components

The React frontend is organized around the system's primary user workflows.

| Component | Function |
| --- | --- |
| Dashboard / MetricCard | Displays workflow metrics and summary information. |
| WorkflowGrid / WorkflowFilters | Displays workflows and supports filtering and cursor-based pagination. |
| WorkflowDetail | Displays individual workflow information. |
| WorkflowActionsPanel | Displays workflow actions supported by the interface, including review, approval, signature, cancellation, and rejection operations where applicable. |
| MetadataForm / IndicatorSelect | Generates form fields and selection options from database metadata. |
| UserPicker | Retrieves user information for participant and assignment selection. |
| AuditTrail / AuditRecordDetail | Displays audit records and historical information. |

#### FastAPI Application Modules

The backend is implemented under `app/` and separates API handling, database access, grid queries, and audit functionality.

| File | Responsibility |
| --- | --- |
| `main.py` | Defines API routes, validates requests using Pydantic, and handles responses. |
| `db.py` | Manages MySQL connections, stored procedure calls, and actor context. |
| `grid.py` | Builds workflow grid queries and handles keyset cursor pagination. |
| `audit.py` | Implements audit searches and historical as-of queries. |

#### Representative API Endpoints

| Endpoint | Operation |
| --- | --- |
| `POST /api/workflows` | Initiates a workflow. |
| `POST /api/assignments/{id}/complete` | Completes an assignment. |
| `POST /api/assignments/{id}/approval` | Records an approval decision. |
| `POST /api/assignments/{id}/signature` | Records a signature. |
| `POST /api/workflows/{id}/cancel` | Cancels a workflow. |
| `GET /api/workflows` | Retrieves workflow grid records. |
| `GET /api/dashboard/daily` | Retrieves dashboard metrics. |
| `GET /api/screens/{code}` | Retrieves screen field metadata. |
| `GET /api/audit` | Retrieves audit records. |

The API uses database views for read operations and stored procedures for writes. Database errors are translated into HTTP responses, including 400, 404, and 409 status codes.

### 1.4 Operational Database Architecture

MySQL 8 serves as the system's Operational Data Store (ODS). It maintains the transactional records required to manage documents and their associated workflows.

The database exposes three primary mechanisms to the application:

| Database Object | Purpose | Examples |
| --- | --- | --- |
| Stored Procedures | Execute transactional operations and enforce business rules. | `sp_initiate_workflow`, `sp_record_approval_decision`, `sp_record_signature`, `sp_transition_workflow` |
| Views | Provide application-facing data for retrieval and reporting. | `vw_WorkflowGrid`, `vw_WorkflowDetail`, `vw_OutstandingActions`, `vw_ParticipantWorklist` |
| Triggers | Enforce data integrity and protect historical records. | Append-only history protections and immutable approval/signature record protections. |

#### Workflow Transition Management

Workflow transitions are controlled through database metadata rather than being hardcoded entirely in the frontend.

- `WorkflowStatusTransition` defines permitted status transitions.
- `WorkflowTransitionRole` associates transitions with authorized roles.
- `sp_get_allowed_workflow_transitions` retrieves available actions.
- `sp_transition_workflow` validates and executes a requested transition.
- `vw_WorkflowTransitionMetadata` exposes transition metadata.

#### Application Access

- The API passes a simulated user identity to MySQL through the actor context.
- Stored procedures perform applicable role and authorization checks.
- Application writes occur through stored procedures rather than direct table modifications.
- The current implementation does not provide independent API authentication.

Detailed schema definitions, database permissions, and audit-history behavior are documented in their respective TDD sections.

### 1.5 Analytical Warehouse Architecture

The analytical environment is maintained separately from the operational database. The Python ETL implementation, located at `warehouse/etl/run_etl.py`, extracts operational data from MySQL, transforms it into analytical datasets, and stores those datasets as Parquet files. DuckDB provides the query engine and database environment used to access the stored datasets. This separation allows analytical queries to run without placing reporting workloads on the operational database.

| Component | Database Objects / Files | Purpose |
| --- | --- | --- |
| Fact Datasets | `fact_workflow`, `fact_workflow_event` | Store workflow-level and workflow-event analytical records. |
| Dimension Datasets | `dim_date`, `dim_document`, `dim_user`, `dim_workflow_status`, `dim_event_type`, `dim_workflow_purpose` | Provide descriptive attributes for analytical queries. |
| Reporting Queries | `rpt_monthly_workflow_status`, `rpt_monthly_event_volume`, `rpt_quarterly_workflow_performance` | Support recurring business intelligence reports. |
| ETL Tracking | `ETLRun`, `ETLReject`, `ETLDimensionKey`, `ETLLoadedAudit` | Track incremental loads, rejected records, dimension key mappings, and load auditing. |

#### Incremental Loading

The ETL process uses `ETLRun.PreviousWatermark` to track incremental extraction progress. It extracts new or changed operational records from MySQL, transforms them, and writes the resulting analytical datasets to Parquet storage. DuckDB provides access to those datasets through the warehouse's analytical views and queries. The ETL process also tracks rejected records, dimension key mappings, and load history, supporting repeated incremental runs without duplicating previously loaded records.

Reporting queries are maintained separately under `warehouse/queries/`, including `001_bi_pull.sql`.

### 1.6 Build and Deployment Architecture

Database installation and upgrades are managed through the repository's build system.

| Component | Location | Responsibility |
| --- | --- | --- |
| Build entry point | `build/build_database.sh` | Starts a database build using a specified Git tag. |
| Build engine | `build/build_database.py` | Executes database scripts in manifest order. |
| Build tracking | `DatabaseBuild` | Records successful database build and upgrade executions. |
| Migration tracking | `SchemaMigration` | Records successfully applied schema migrations and their checksums. |
| Object versioning | `DatabaseObjectVersion` | Tracks database object versions. |
| Version file | `database/schema_version.txt` | Records the current schema version. |
| Configuration | `app/.env.example` | Provides a template for application environment settings. |

Build process:

1. Select the repository version or Git tag.
2. Execute database scripts in manifest order.
3. Check migration records and checksums to detect previously applied or modified scripts.
4. Run database validation scripts under `05_validation/`.
5. Stop the build if a validation fails.

### 1.7 Architectural Design Considerations

The following decisions guide the system's implementation:

- **Centralized business logic:** Stored procedures and triggers enforce important workflow and data integrity rules.
- **Metadata-driven interfaces:** Screen fields, indicator values, and permitted workflow transitions are retrieved from database metadata.
- **Controlled database access:** The API reads through views and performs writes through stored procedures.
- **Separation of workloads:** MySQL handles operational transactions, while DuckDB handles analytical reporting.
- **Reproducible builds:** Versioned migrations, checksums, and automated validation support consistent database installations and upgrades.

## 2. Database Design and Logic

### 2.1 Purpose and Scope

This section describes the relational database design and the logic used to enforce the system's business rules. It covers the primary entities, relationships, integrity constraints, workflow execution, auditing, temporal history, and database versioning. The design supports the requirements defined in the Functional Requirements Document (FRD), with important data-integrity and workflow rules enforced within the database rather than relying exclusively on the application.

The database contains 23 entities organized into four broad groups: business entities, metadata entities, temporal history entities, and deployment entities. The business data model is further divided into users and roles, document management, workflow execution, and business actions. The implementation uses primary and foreign keys, unique and CHECK constraints, stored procedures, triggers, and views. The application generally uses stored procedures for transactional writes and views or read-only queries for retrieving information. The as-of history endpoint reads the temporal history tables directly using SELECT-only access.

### 2.2 Data Model Overview

The data model consists of four broad groups: business entities, metadata entities, temporal history entities, and deployment entities. The business entities represent users, documents, document versions, workflows, workflow steps, participants, approvals, and signatures. Metadata entities define controlled reference values, permitted workflow transitions, and configurable screen fields. Temporal history entities preserve changes to selected business records, while deployment entities track database builds, migrations, and programmable-object versions.

| Logical Area | Entities | Purpose |
| --- | --- | --- |
| Users and roles | User, Role, UserRole | Stores users and their assigned business roles. |
| Document management | Document, DocumentVersion | Maintains documents and their individual versions. |
| Workflow execution | Workflow, WorkflowStep, WorkflowParticipant | Represents workflow instances, steps, and participant assignments. |
| Business actions | ApprovalDecision, Signature, AuditLog | Records approvals, signatures, and business events. |
| Reference and metadata | ReferenceData, WorkflowStatusTransition, WorkflowTransitionRole, ScreenFieldMetadata | Defines controlled values, workflow rules, and screen configuration. |
| Temporal history | DocumentHistory, DocumentVersionHistory, WorkflowHistory, WorkflowStepHistory, WorkflowParticipantHistory | Preserves previous and current versions of selected records. |
| Deployment and versioning | DatabaseBuild, SchemaMigration, DatabaseObjectVersion | Tracks successful builds, migration records, and database object versions. |

The data model is centered on the document and workflow lifecycle. A document can have multiple versions, and each workflow references a specific document version. Workflows contain ordered steps, which can have multiple participant assignments. Participants perform actions such as reviews, approvals, and signatures. Audit and history records preserve evidence of activity and changes.

### 2.3 Core Entities and Relationships

The following entities form the main business data model.

| Entity | Important attributes | Design considerations |
| --- | --- | --- |
| User | UserID, FirstName, LastName, Email, OrganizationalAffiliation, AccountStatusID | Email is unique. Account status references ReferenceData. |
| Role | RoleID, RoleName, Description, ActiveStatus | Stores the seven seeded business roles: Document Owner, Reviewer, Approver, Signer, Workflow Manager, System Administrator, and Auditor. |
| UserRole | UserID, RoleID, AssignedDateTime | Composite primary key prevents duplicate role assignments. |
| Document | DocumentID, Title, BusinessDescription, OwnerUserID, ClassificationID, LifecycleStatusID | References its owner and controlled classification and status values. |
| DocumentVersion | DocumentID, VersionNumber, DocumentVersionID, CreatedByUserID, CurrentVersionStatusID, LockedDateTime | Uses DocumentID and VersionNumber as a composite primary key; DocumentVersionID provides a unique identifier for references from other entities. |
| Workflow | WorkflowID, DocumentID, DocumentVersionID, InitiatorUserID, WorkflowPurposeTypeID, WorkflowStatusID | Connects a workflow to the document, exact version, initiator, and current status. |
| WorkflowStep | WorkflowStepID, WorkflowID, SequenceNumber, StepTypeID, RequiredPolicy, StepStatusID | Groups steps by sequence number to support parallel execution. |
| WorkflowParticipant | WorkflowParticipantID, WorkflowStepID, UserID, RoleID, AssignedActionID, AssignmentStatusID, RequiredFlag | Uses a composite foreign key to UserRole to ensure participants hold their assigned roles. |
| ApprovalDecision | ApprovalID, WorkflowParticipantID, DecisionValueID, DecisionDateTime, Comments, RejectionReason | Each participant can record at most one approval decision. |
| Signature | SignatureID, WorkflowParticipantID, DocumentVersionID, SigningDateTime, SignatureStatusID, SignatureMethod | Associates a signature with the exact document version being processed. |
| AuditLog | AuditLogID, ActorUserID, EventDateTime, EventType, AffectedRecordType, AffectedRecordID, ChangeReason | Records business events and relevant change context. |

Document and DocumentVersion are separate entities so that a document can retain its identity while accumulating versions. A workflow references a specific version to ensure that approvals and signatures apply to the exact document being processed. The composite key on DocumentVersion prevents duplicate version numbers within a document, while its additional unique identifier simplifies references from other entities.

The relationship between User and Role is implemented through UserRole. WorkflowParticipant references the combination of UserID and RoleID, ensuring that a user cannot be assigned a workflow action under a role they do not hold. Approval and signature records are also linked to participant assignments, with unique constraints preventing duplicate actions by the same participant.

### 2.4 Reference Data and Metadata

#### 2.4.1 ReferenceData

ReferenceData centralizes controlled values used throughout the database and application, including workflow statuses, document classifications, participant actions, and account statuses. Each value belongs to a named domain and has a stable code and display name.

| Attribute | Description |
| --- | --- |
| ReferenceDataID | Unique lookup identifier. |
| DomainName | Category to which the value belongs. |
| Code | Stable application-facing code. |
| DisplayName | Human-readable value shown in the GUI. |
| Description | Optional explanation. |
| DisplayOrder | Controls display order. |
| IsActive | Indicates whether the value is available. |

The combination of DomainName and Code is unique. The database includes 20 reference-data domains, allowing controlled values to be maintained without defining each category as a separate ENUM or lookup table.

A foreign key alone only verifies that a referenced identifier exists; it does not ensure that it belongs to the correct domain. For example, a workflow status field must not accept an identifier belonging to the document classification domain. This is enforced through insert and update triggers on 11 tables. The triggers call `sp_assert_indicator_id` or `sp_assert_indicator_code` to validate values against their expected domains before allowing a write. `vw_IndicatorValue` exposes available values, while `vw_CodedValueIntegrity` provides reporting on coded-value mismatches. The views support retrieval and inspection; the triggers provide write-time enforcement.

#### 2.4.2 Workflow and Screen Metadata

WorkflowStatusTransition and WorkflowTransitionRole define permitted workflow status changes and the roles authorized to perform them. This keeps transition configuration in the database rather than relying entirely on hardcoded application logic.

The seeded transitions are:

| Transition | From → To | Authorized actor | Reason required |
| --- | --- | --- | --- |
| ACTIVATE_WORKFLOW | DRAFT → ACTIVE | Document Owner | No |
| CANCEL_WORKFLOW | ACTIVE → CANCELLED | Document Owner, System Administrator | Yes |
| REJECT_WORKFLOW | ACTIVE → REJECTED | Approver | Yes |
| COMPLETE_WORKFLOW | ACTIVE → COMPLETED | System only | No |
| EXPIRE_WORKFLOW | ACTIVE → EXPIRED | System and System Administrator | No |

WorkflowTransitionRole associates each transition with its permitted roles. The application retrieves available transitions through `sp_get_allowed_workflow_transitions(p_workflow_id, p_user_id)`, which returns one row per authorizing role. The API executes cancellation and rejection through the user-facing action path. Completion and expiration are system operations; other transitions may be displayed as metadata but are not necessarily executable through the GUI.

ScreenFieldMetadata stores configuration for metadata-driven forms, including field labels, input types, required and read-only settings, length limits, and display order. ScreenCode and InputType are stored as text and validated against the SCREEN and INPUT_TYPE domains by insert and update triggers. `sp_assert_screen_field_rules` validates the metadata definitions themselves, while `fn_validate_screen_field` validates submitted values. The latter is used by `POST /api/screens/{code}/validate`.

### 2.5 Database Constraints and Integrity

Primary keys, foreign keys, unique constraints, and CHECK constraints enforce the core relationships and record-level rules. More complex rules involving multiple records are handled by stored procedures and triggers.

| Rule | Database implementation |
| --- | --- |
| Unique user identity | Primary key on UserID and unique Email. |
| User-role assignments | Composite primary key on UserID and RoleID. |
| Document versioning | Composite primary key on DocumentID and VersionNumber; unique DocumentVersionID. |
| Participant authorization by role | Composite foreign key from WorkflowParticipant to UserRole. |
| Valid workflow step order | Positive SequenceNumber constraint. |
| One approval per participant | Unique WorkflowParticipantID in ApprovalDecision. |
| One signature per participant | Unique WorkflowParticipantID in Signature. |
| Valid workflow transitions | Transition metadata, stored procedures, and status guard trigger. |
| Valid reference-data values | Insert and update domain-validation triggers. |
| Valid temporal records | Constraints on ChangeType and validity dates. |
| Unique screen fields | Unique ScreenCode and FieldCode combination. |

These mechanisms are complementary. Foreign keys ensure that related records exist, unique constraints prevent duplicate relationships or actions, and CHECK constraints validate individual record values. Stored procedures and triggers handle rules that require examining related records or controlling how an operation is performed.

### 2.6 Workflow Execution and Transaction Management

Workflow operations often require several related changes to succeed together. Initiating a workflow, for example, involves creating the workflow and its steps and assigning participants. Recording an approval or signature may also require updating the participant assignment and inserting an audit event. The database uses stored procedures to coordinate these operations so that failures do not leave partially completed business actions.

| Stored Procedure | Responsibility |
| --- | --- |
| `sp_initiate_workflow` | Creates and initializes a workflow, including its steps and participant assignments. |
| `sp_create_document_version` | Creates a new document version. |
| `sp_complete_review_acknowledgement` | Records completion of a review or acknowledgement action. |
| `sp_record_approval_decision` | Records an approval or rejection decision. |
| `sp_record_signature` | Records a participant signature. |
| `sp_advance_workflow` | Determines whether workflow execution can advance. |
| `sp_cancel_workflow` | Handles workflow cancellation. |
| `sp_expire_workflows` | Processes expired workflows. |
| `sp_transition_workflow` | Executes a configured workflow status transition. |

The primary transactional procedures use EXIT handlers to roll back their transactions when an error occurs. `sp_advance_workflow` and `sp_transition_workflow` are helper procedures that execute within the caller's transaction and rely on the outer operation to handle rollback. This allows related database operations to be treated as one unit of work without introducing nested transaction handling.

Participant-action procedures receive `p_current_user_id` and validate the relevant assignment and workflow state before recording an action. These checks ensure that the user is associated with the participant assignment, that the assignment is active, and that the workflow permits the operation. This enforces the authorization requirements of FR-12 within the database. The procedures also use `SELECT ... FOR UPDATE` to lock relevant records while an action is being processed. This prevents concurrent users from successfully acting on the same assignment, while unique constraints provide additional protection against duplicate approval and signature records.

Corresponding audit events are inserted within the same transaction as the business operation. As a result, the action and its audit record either commit together or are rolled back together.

### 2.7 Triggers, Immutability, and Temporal History

Triggers enforce rules automatically when records are inserted, updated, or deleted. The main trigger groups are summarized below.

| Purpose | Trigger group | Responsibility |
| --- | --- | --- |
| Reference-data validation | `*_IndicatorCheckInsert/Update` | Validates domain membership on writes across 11 tables. |
| Workflow status protection | `trg_Workflow_ProtectStatusTransition` | Rejects invalid workflow status changes. |
| Terminal workflow handling | `trg_Workflow_TerminalCascade` | Cancels open steps and assignments when a workflow ends. |
| Business-action immutability | `trg_ApprovalDecision_Prevent*`, `trg_Signature_Prevent*` | Prevents modification or deletion of completed actions. |
| Audit protection | `trg_AuditLog_Prevent*` | Prevents updates and deletes to audit records. |
| Finalized version protection | `trg_DocumentVersion_PreventFinalized*` | Protects locked or finalized document versions. |
| Screen metadata validation | `trg_ScreenFieldMetadata_Validate*` | Validates screen and input-type codes. |
| Temporal history | `trg_*_History*` and append-only history triggers | Captures changes and protects historical records. |

Approval decisions, signatures, and audit entries are treated as immutable business records. Database triggers reject attempts to update or delete them, preserving the original evidence of completed actions. Finalized document versions receive similar protection.

For records that are expected to change, the database maintains five temporal history tables: DocumentHistory, DocumentVersionHistory, WorkflowHistory, WorkflowStepHistory, and WorkflowParticipantHistory. Each table preserves every version, including the current version, using ValidFrom and ValidTo timestamps. A NULL ValidTo identifies the current version.

When a tracked record changes, the existing history row is closed by setting ValidTo, and a new row is inserted with the updated values. The history tables do not have foreign keys to their source tables, allowing historical information to survive deletion of the live record. History is append-only: deletion is rejected for all users, including administrators. The only permitted update to an existing history row is closing its validity period by setting ValidTo.

The system validates that each live source record has exactly one current history version, that deleted records have no current version, and that current history values match their live records. The as-of endpoint uses these records to retrieve historical states. AuditLog and temporal history serve different purposes: AuditLog records events, while temporal history preserves the actual values of selected records over time.

### 2.8 Database Deployment and Versioning

Three entities support controlled database deployment: DatabaseBuild, SchemaMigration, and DatabaseObjectVersion.

| Entity | Important Attributes | Purpose |
| --- | --- | --- |
| DatabaseBuild | BuildID, SchemaVersion, ReleaseTag, CommitSHA, BuildStatus, build timestamps | Records successful database build and upgrade executions. |
| SchemaMigration | MigrationID, VersionNumber, MigrationName, ScriptName, ScriptChecksum, AppliedDateTime, BuildID | Tracks migration scripts recorded as applied to the database. |
| DatabaseObjectVersion | DatabaseObjectVersionID, ObjectType, ObjectName, ObjectVersion, StampedSchemaVersion, StampMigrationVersion | Tracks versions of views, functions, procedures, and triggers. |

SchemaMigration records migration scripts applied to the database and their SHA-256 checksums. During deployment, the migration engine skips scripts that have already been applied with matching checksums. If an applied script has been modified, deployment fails rather than silently accepting the change. New changes must therefore be introduced through new migration scripts. Migration records are treated as immutable by convention; this is not enforced through a database trigger.

DatabaseBuild records successful deployment executions after the deployment and validation sequence completes. Its build timestamps are populated when the successful build record is inserted; they represent the metadata-recording time rather than separate measurements of deployment start and finish. Failed executions are represented in deployment logs rather than as successful DatabaseBuild records.

DatabaseObjectVersion was introduced in schema version 1.2.0 through migrations 014 and 015. It tracks the implementation version of programmable database objects independently of the overall schema version.

The main schema milestones are:

| Schema Version | Main Changes |
| --- | --- |
| 1.2.0 | Introduced DatabaseObjectVersion and initial object version stamps. |
| 1.3.0 | Introduced workflow transition metadata and associated enforcement. |
| 1.4.0 | Added reference-data domain validation triggers, supporting procedures and views, and the grid view and indexes. |
| 1.5.0 | Introduced ScreenFieldMetadata, screen validation, the dashboard view, and related workflow UI metadata and indexing. |
| 1.6.0 | Introduced the five temporal history tables, history-capture triggers, constraints, and append-only protections. |
| 1.7.0 | Added the expired-workflow completion guard, the one-CURRENT-version guard for DocumentVersion, and the single-audit fix for workflow expiration. |

### 2.9 Database Validation

The database design is supported by SQL validation scripts, demonstration scripts, and automated tests. These cover schema objects, referential integrity, reference-data validation, workflow transitions, transaction behavior, immutability, and temporal history.

The build process executes the validation scripts under `05_validation`, while demonstration scripts under `06_demo_tests` exercise representative database operations. Detailed test procedures, execution instructions, expected and actual results, and supporting evidence are documented separately in Section 6, Testing and Test Evidence.

This section describes the database design and its intended enforcement mechanisms. Test results are documented separately to distinguish the design from evidence of successful execution.

## 3. Application and Interface Design

### 3.1 Overview and Application Architecture

The application provides the user interface and service layer for the document workflow system. It follows a three-layer architecture consisting of a React/Vite frontend, a FastAPI application backend, and a MySQL 8 database. The frontend handles user interaction and displays workflow information, the backend exposes REST endpoints and coordinates application operations, and the database stores system records and enforces workflow rules. MySQL remains the authoritative source for operational data. The data warehouse is maintained separately and is not part of the application's request-processing path.

| Layer | Technology | Responsibility |
| --- | --- | --- |
| Presentation | React, Vite | Displays dashboards, workflow records, forms, and historical information; collects user input. |
| Application | Python, FastAPI | Exposes REST endpoints, validates requests, applies user context, and invokes database operations. |
| Data management | MySQL 8 | Stores operational records, enforces constraints, executes business procedures, and maintains audit and temporal history. |

A typical request begins when a user performs an action in the React interface. The frontend sends an HTTP request to the corresponding FastAPI endpoint. The backend validates the request, applies the current user context, and invokes the appropriate database view, stored procedure, or query. MySQL executes the requested operation and returns the result to the backend, which formats the response for the frontend. Business operations that modify workflow state are handled through database procedures, keeping transactional logic and workflow rules within the database layer rather than implementing them independently in the frontend.

The interface is organized into two primary areas: **Operations**, which supports workflow monitoring and user actions, and **Audit Trail**, which provides access to historical changes. The backend also exposes operations such as workflow initiation and document-version creation that are available through the API but do not have corresponding forms in the current GUI.

### 3.2 Application Modules and Database Access

The FastAPI backend is divided into modules according to responsibility. `main.py` defines REST endpoints, request models, and HTTP response handling. `db.py` manages database connections and stored-procedure execution. `grid.py` handles workflow-grid queries and keyset pagination, while `audit.py` supports audit queries and historical record retrieval. This organization separates endpoint handling from database access and specialized query logic.

The application uses database procedures for operations that modify business records. These procedures contain the transactional logic for workflow execution, assignment completion, approval decisions, signatures, and cancellation.

| Stored Procedure | Application Responsibility |
| --- | --- |
| `sp_initiate_workflow` | Creates and initiates a workflow. |
| `sp_create_document_version` | Creates a new document version. |
| `sp_complete_review_acknowledgement` | Records completion of a review or acknowledgement assignment. |
| `sp_record_approval_decision` | Records an approval or rejection decision. |
| `sp_record_signature` | Records a signature. |
| `sp_cancel_workflow` | Cancels a workflow. |

The application does not call `sp_transition_workflow` directly. Cancellation is performed through `sp_cancel_workflow`, while rejection is recorded through `sp_record_approval_decision` with a rejected decision. These procedures invoke the internal transition logic as part of their transactions.

Read operations primarily use database views and read-only queries. The workflow grid and detail views use `vw_WorkflowGrid` and `vw_WorkflowDetail`; dashboard metrics use `vw_WorkflowDashboardMetrics`; outstanding assignments use `vw_OutstandingActions`; and audit-grid results use `vw_AuditGrid`. Additional procedures and functions retrieve allowed workflow transitions, screen-field definitions, and indicator values. These include `sp_get_allowed_workflow_transitions`, `sp_get_screen_fields`, `sp_get_indicator_values`, and `fn_validate_screen_field`.

Historical as-of queries use a separate read path. The corresponding endpoint reads the five temporal history tables directly: DocumentHistory, DocumentVersionHistory, WorkflowHistory, WorkflowStepHistory, and WorkflowParticipantHistory. These queries reconstruct historical states without modifying the underlying history records.

### 3.3 REST API Design

The backend exposes REST endpoints for workflow management, document versions, assignment actions, dashboard information, metadata-driven forms, and audit history. The following table summarizes the primary API operations.

| Method and Endpoint | Purpose |
| --- | --- |
| `GET /api/health` | Checks application and database availability. |
| `POST /api/workflows` | Initiates a workflow. |
| `GET /api/workflows` | Retrieves workflow records for the Operations grid. |
| `GET /api/workflows/count` | Returns the workflow count for the current grid filters. |
| `GET /api/workflows/{id}/detail` | Retrieves workflow details. |
| `GET /api/workflows/{id}/assignments` | Retrieves workflow assignments. |
| `POST /api/documents/{id}/versions` | Creates a document version. |
| `POST /api/assignments/{id}/complete` | Completes a review or acknowledgement assignment. |
| `POST /api/assignments/{id}/approval` | Records an approval or rejection decision. |
| `POST /api/assignments/{id}/signature` | Records a signature. |
| `POST /api/workflows/{id}/cancel` | Cancels a workflow. |
| `GET /api/workflows/{id}/actions` | Retrieves actions available to a user for a workflow. |
| `POST /api/workflows/{id}/actions/{transition_code}` | Requests a workflow transition. |
| `GET /api/dashboard/daily` | Retrieves dashboard metrics. |
| `GET /api/indicators/{name}` | Retrieves values for a reference-data indicator. |
| `GET /api/screens/{code}` | Retrieves metadata for a configured screen. |
| `POST /api/screens/{code}/validate` | Validates submitted screen-field values. |
| `GET /api/audit` | Retrieves audit-grid records. |
| `GET /api/audit/{entity}/{id}/as-of` | Retrieves a historical snapshot of an entity. |
| `GET /api/users/{id}` | Retrieves user information. |

Workflow actions are determined by the database rather than being hardcoded as universally available frontend options. The application retrieves allowed transitions for the current workflow and user, then checks whether a requested action is authorized and executable before submitting it. Transition metadata includes actions for activation, completion, and expiration, but the current GUI does not execute those transitions. Cancellation and rejection are exposed as executable workflow actions, while completion and expiration are handled through system operations.

### 3.4 Validation, Error Handling, and User Authorization

The application performs validation at both the API and database levels. Pydantic request models validate incoming data types and basic constraints, including requiring identifiers to be positive integers. Grid and audit filters are checked against permitted filter lists, preventing unsupported filter fields from being passed into query construction. SQL queries use bound parameters rather than concatenating user input into SQL statements.

Approval and signature forms use metadata-driven validation. Submitted field values are checked through `fn_validate_screen_field`, and validation failures are returned to the frontend as field-level errors through the `fieldErrors` response structure. This allows the interface to display errors next to the relevant inputs instead of treating every invalid submission as a general application failure.

The API maps database and application errors to HTTP responses according to the type of failure.

| Condition | HTTP Response |
| --- | --- |
| Successful resource creation | 201 |
| Invalid input or business-rule violation | 400 |
| Unauthorized workflow transition | 403 |
| Missing user or workflow | 404 |
| Duplicate-key conflict | 409 |
| No active approval assignment | 409 |
| Database unavailable | 503 |
| Unexpected application or database error | 500 |

Database errors raised through `SIGNAL SQLSTATE '45000'` are generally returned as client errors with the database message. Duplicate-key errors, including MySQL error 1062, are mapped to 409. Data-integrity errors such as missing required values, invalid data, or foreign-key violations are mapped to 400. The application distinguishes these cases from missing resources and authorization failures so that the frontend receives an appropriate response.

The current implementation uses a simulated user context rather than a complete authentication system. The frontend's UserPicker allows a user ID to be selected, and the API receives that ID as `userId` or `currentUserId`. Database procedures use this context to check assignment and role authorization, while the session variable `@audit_user_id` provides actor attribution for audit records. Database connections are created per call so that session-level user context does not carry over between requests. Independent API identity verification and production authentication are outside the current implementation scope. The authorization model and role definitions are described further in Section 4.

### 3.5 Frontend Architecture and Operations Interface

The React frontend is organized around the two main application areas: Operations and Audit Trail. The Operations area contains the dashboard, workflow grid, workflow details, and assignment actions. The Audit Trail area provides searchable historical records and record-level change information.

The main frontend components are organized by interface responsibility.

| Component | Responsibility |
| --- | --- |
| Dashboard and MetricCard | Display workflow metrics and provide navigation into filtered workflow results. |
| WorkflowGrid and WorkflowFilters | Display workflow records and collect filtering criteria. |
| WorkflowDetail | Display information about an individual workflow and its assignments. |
| WorkflowActionsPanel | Display available workflow actions and submit executable transitions. |
| MetadataForm | Render and validate forms using screen-field metadata. |
| IndicatorSelect | Display controlled selections populated from reference-data indicators. |
| UserPicker | Select the simulated current user. |
| AuditTrail and AuditRecordDetail | Display historical changes and detailed record timelines. |

The dashboard retrieves its metrics through `GET /api/dashboard/daily`, backed by `vw_WorkflowDashboardMetrics`. Metric cards provide navigation into the workflow grid with corresponding filters applied. For example, selecting Completed Today or Overdue Active opens the grid with the relevant status or date conditions.

The workflow grid retrieves records through the workflow API and supports filtering by status, purpose, owner ID, initiator ID, title text, and date range. Status and purpose selections are populated through the indicator API rather than maintained as independent hardcoded lists in the frontend. The grid uses keyset pagination instead of increasingly expensive offset-based pagination. In the measured comparison, the deeper-page keyset query completed in approximately 1.9 ms, compared with approximately 28 ms for the equivalent offset-based query.

Selecting a workflow opens its detail view, which displays workflow information and associated assignments. Review and acknowledgement assignments can be completed through a direct action that calls the completion endpoint. Approval and signature assignments open metadata-driven forms, allowing users to enter the required information before submitting the corresponding action. The workflow action panel displays transitions returned by the backend and restricts execution to actions identified as executable for the current user.

### 3.6 Metadata-Driven Forms and Audit Trail

Approval and signature forms are generated using the database's screen-field metadata rather than defining every field independently in the frontend. The MetadataForm component retrieves configured fields through `GET /api/screens/{code}` and submits values for validation through `POST /api/screens/{code}/validate`. The current interface uses the `RECORD_APPROVAL` and `RECORD_SIGNATURE` screen configurations. The backend validates submitted values through `fn_validate_screen_field` and returns field-level validation errors when necessary.

Reference-data fields are populated through `GET /api/indicators/{name}` and rendered through the controlled IndicatorSelect component. This keeps selectable values consistent with the database's reference-data definitions. The database also contains metadata for `CREATE_DOCUMENT`, although the current frontend does not use it to provide a document-creation form. Workflow initiation is similarly available through the API without a corresponding GUI workflow-creation form.

The Audit Trail interface provides access to field-level changes captured by the temporal history system. Its grid is backed by `vw_AuditGrid` and supports filtering by table, record ID, workflow, document, user, and date range. Users can load additional results and open an individual record to inspect its change timeline. The detail interface also provides an as-of time selection, allowing the user to request the state of a record at a particular point in time.

The as-of endpoint reconstructs historical records using the five temporal history tables. These tables preserve successive versions of documents, document versions, workflows, workflow steps, and workflow participants. The endpoint performs read-only queries against this history and does not modify the underlying records. The Audit Trail therefore provides both a searchable overview of historical changes and a way to inspect prior record states.

### 3.7 Design Decisions and Implementation Scope

Several design decisions shape the application architecture. Database procedures handle transactional writes so that workflow rules are applied consistently regardless of which API endpoint initiates an operation. Database views provide reusable read models for the dashboard, workflow grid, and audit interface. Parameterized queries and filter validation reduce the risk of unsafe query construction, while keyset pagination supports efficient retrieval of deeper grid results. Metadata-driven forms also reduce the need to independently define approval and signature fields in the frontend.

The current application uses a simulated user context through user selection rather than independently verified API credentials. Workflow initiation and document-version creation are available through backend endpoints but do not have corresponding GUI forms. The GUI also does not execute every transition represented in the workflow metadata: cancellation and rejection are executable, while activation, completion, and expiration are handled outside the GUI action flow. These distinctions define the current division between API capabilities, database operations, and interface functionality.

The interface can be illustrated with screenshots of the Operations dashboard, a workflow detail page containing an approval or signature form, and the Audit Trail with its record timeline or as-of controls. These provide visual evidence of the implemented interface, complementing the API, database, and functional testing evidence documented in Section 6.

## 4. Roles and Entitlements

### 4.1 Purpose

Authorization will be implemented using a combination of:

- stored procedures for protected state-changing operations;
- filtered views and queries for read access;
- ownership and assignment checks inside procedures;
- role validation through User, Role, and UserRole;
- database constraints and protected tables for historical records;
- application-layer identity context where the current user must be passed to database procedures.

The FRD already defines the main business roles as Document Owner, Reviewer, Approver, Signer, Workflow Manager, System Administrator, and Auditor.

### 4.2 Business Roles

#### Document Owner

Manages Documents they own and initiates and configures workflows for those documents.

Permitted responsibilities:

- Create Documents
- View owned Documents
- Update permitted Document metadata
- Create new DocumentVersions
- Initiate Workflows
- Configure WorkflowSteps while Workflow is in Draft
- Assign eligible users as WorkflowParticipants
- Cancel eligible Active Workflows
- Monitor Workflow progress and outstanding work

The owner may only modify, delete, or create work associated with Documents they own.

#### Reviewer

Performs assigned review or acknowledgement work.

Permitted responsibilities:

- View Documents for an assigned review
- View assigned WorkflowStep and WorkflowParticipant record
- Complete an eligible review or acknowledgement action

The Reviewer may only act when (constraints):

- The WorkflowParticipant is assigned to the current user
- The Workflow is Active
- The WorkflowStep is Active
- The WorkflowParticipant is Active
- Required predecessor work is complete
- The action has not already been completed

Reviewers may not modify document ownership, workflow configuration, sequencing, or participant assignments unless they separately hold another authorized role.

#### Approver

Evaluates assigned approval steps and records Approval Decisions.

Permitted responsibilities:

- View the relevant assigned Document/DocumentVersion
- View the assigned approval step
- Record an approval or rejection decision
- Provide comments where applicable

An Approver may act only on a WorkflowParticipant assignment belonging to that current user and only when the assignment is eligible and Active. They cannot alter Workflow configuration.

#### Signer

Completes assigned simulated electronic-signature actions.

Permitted responsibilities:

- View the Document/DocumentVersion associated with the Signature step
- Record a Signature
- Record a permitted Signature status or method information

The Signer may only act when:

- The current user is the assigned WorkflowParticipant
- The assignment and the step are Active
- The Workflow is Active
- The signature references the exact locked DocumentVersion

The Signer only has access to the assigned Documents and signature actions.

#### Workflow Manager

Oversees Workflow operations and exception conditions.

Permitted responsibilities:

- View Workflows within authorized scope
- Monitor outstanding and overdue work
- View operational reports
- Review Workflow exceptions
- Access Document/Workflow history as permitted

Access is restricted to the manager's authorized organizational scope.

#### System Administrator

Maintains User, Role, and administrative information.

Permitted responsibilities:

- Create and update User records
- Deactivate Users
- Assign or revoke UserRole records
- Maintain permitted administrative/reference information
- Review audit information

System Administrators do not have permission to alter completed approvals, signatures, finalized historical workflow records, or existing AuditLog records merely because they are administrators.

#### Auditor

Read-only access to historical and audit information within authorized scope.

Permitted responsibilities:

- View AuditLog
- View Document and version history
- View Workflow lifecycle events
- View ApprovalDecision and Signature history
- Review protected status changes

Auditors may not modify operational or historical records.

### 4.3 Entitlement Matrix

| Role | Protected Data Area | View | Create | Update | Delete / Cancel | Approve / Act | Administer | Audit | Row-Level Condition | Enforcement |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Document Owner | Document | Yes | Yes | Yes, where state permits | No hard delete; cancel workflow only where permitted | No | No | Limited own-history view | OwnerUserID = CurrentUserID | Ownership check + stored procedures / filtered queries |
| Document Owner | DocumentVersion | Yes | Yes | Only while mutable | No delete when referenced/finalized | No | No | View own history | Parent Document owned by current user | Stored procedures + immutability checks |
| Document Owner | Workflow | Yes | Yes | Draft configuration only | Cancel Active workflow with required reason | No | No | View own workflow history | Workflow belongs to owned Document | Stored procedures + ownership/state checks |
| Document Owner | WorkflowStep | Yes | Yes while Draft | Yes while Draft | No after activation | No | No | Limited | Parent Workflow belongs to owned Document | Stored procedure + workflow-status check |
| Document Owner | WorkflowParticipant | Yes | Yes while Draft | Yes while Draft | No direct delete after activation | No | No | Limited | Parent Workflow belongs to owned Document | Stored procedure + role eligibility validation |
| Reviewer | Assigned document/workflow data | Yes | No | No | No | Complete review/acknowledgement only | No | No | WorkflowParticipant.UserID = CurrentUserID and assignment Active | Filtered view + action procedure |
| Approver | Assigned document/workflow data | Yes | ApprovalDecision only through procedure | No direct update after completion | No | Approve/reject assigned action | No | No | Assignment belongs to current user and is Active/eligible | Transactional stored procedure |
| Signer | Assigned document/workflow data | Yes | Signature only through procedure | No direct update after completion | No | Sign assigned action | No | No | Assignment belongs to current user; correct locked version | Transactional stored procedure |
| Workflow Manager | Workflow/operational data | Yes | Normally No | Limited exception management if permitted | Limited per policy | No participant action unless separately assigned | No | View history | Authorized organizational scope | Reporting views + authorization logic |
| System Administrator | User, Role, UserRole, admin/reference data | Yes | Yes | Yes | Deactivate, not destructive delete where referenced | No | Yes | View audit information | Administrative role required | Restricted administrative procedures / grants |
| System Administrator | Completed approvals/signatures/audit | Yes where authorized | No | No | No | No | No | Read only | No override of immutable history | Table restrictions + no update/delete procedures |
| Auditor | Historical records / AuditLog | Yes | No | No | No | No | No | Yes | Authorized audit scope | Read-only views / SELECT grants |

### 4.4 Row-Level Access Rules

**Document Owner**

- A Document Owner may only manage a Document when Document.OwnerUserID = CurrentUserID.
- An owner must not gain access to another owner's Document merely because the user has the Document Owner role.

**Reviewer / Approver / Signer**

- Participant access is controlled through WorkflowParticipant.
- A participant may only act when WorkflowParticipant.UserID = CurrentUserID.
- WorkflowParticipant status is Active.
- WorkflowStep status is Active.
- Workflow status is Active.
- The participant holds the required Role.
- Required predecessors are complete.
- The action has not already been completed.
- A participant may only act on an assignment specifically assigned to the participant.

**Workflow Manager**

- May view Workflow and reporting data only within the manager's authorized scope.
- No unrestricted global access unless explicitly required.

**Auditor**

- An Auditor may only retrieve historical records within an authorized audit scope.
- Access is read-only.

### 4.5 Authorization Enforcement Strategy

Authorization uses multiple enforcement layers instead of relying solely on application logic.

#### Stored Procedures

Stored procedures should be the primary mechanism for sensitive state-changing operations, including:

- Workflow creation/activation
- Workflow cancellation
- WorkflowParticipant assignment
- ApprovalDecision completion
- Signature completion
- Review/acknowledgement completion
- User/role administration

Each procedure should receive or derive the current UserID and validate:

- User identity
- Required Role
- Ownership or assignment
- Lifecycle state
- Predecessor completion
- Duplicate action status

#### Views

Views should be used for scoped retrieval such as:

- Participant worklists
- Outstanding actions
- Workflow detail
- Document history
- Audit history

#### Database Roles and Grants

Limit direct access to underlying tables.

Practical approach:

- Application / service accounts receive EXECUTE on approved procedures.
- Reporting / auditing accounts receive SELECT on approved views.
- Direct UPDATE / DELETE privileges on protected historical tables are withheld.

This is important for:

- ApprovalDecision
- Signature
- AuditLog
- DocumentVersion

#### Application Logic

The application can determine the current authenticated user and pass CurrentUserID into protected database operations.

Application checks should not be the only control for critical business rules. Sensitive authorization and Workflow-state validation should occur inside stored procedures or database enforcement logic.

### 4.6 Protection of Completed and Historical Records

**ApprovalDecision:** Once an ApprovalDecision has been completed, the original ApprovalDecision must not be directly updated or deleted, any correction should preserve the original historical record, and rejection/approval history must remain traceable. The FRD explicitly prohibits direct modification or deletion of completed approval records.

**Signature:** Once a Signature is recorded for an eligible action, the record must not be modified or deleted through ordinary operations, it must remain tied to the exact DocumentVersion signed, and subsequent document versions must not overwrite the historical signature relationship.

**Finalized DocumentVersion:** A DocumentVersion used in a completed approval/signature Workflow must be protected from unauthorized modification or deletion.

**AuditLog:** AuditLog is append-only. No ordinary user, owner, participant, administrator, manager, or auditor may directly update or delete an existing AuditLog record through normal operations.

### 4.7 Summary

| Protected Area | Primary Authorized Role(s) | Key Restriction |
| --- | --- | --- |
| Document | Document Owner | Own records only |
| DocumentVersion | Document Owner | Own document; finalized versions immutable |
| Workflow configuration | Document Owner | Draft workflow only |
| WorkflowParticipants | Document Owner | Draft configuration only; assigned user must hold required role |
| Review / acknowledgement actions | Reviewer | Assigned Active WorkflowParticipant only |
| ApprovalDecision | Approver | Assigned Active approval only; immutable after completion |
| Signature | Signer | Assigned Active signature only; exact DocumentVersion |
| Workflow operational reporting | Workflow Manager | Authorized organizational scope |
| User / Role / UserRole | System Administrator | Administrative role only |
| Historical workflow data | Workflow Manager / Auditor | Read-only where finalized |
| AuditLog | Auditor / permitted Administrator | Read-only; append-only history |

## 5. Traceability Matrix

| FRD Requirement | Schema Objects | Constraint / Rule | Procedure / Trigger / View | Entitlement View | Test Case | Demo Evidence |
| --- | --- | --- | --- | --- | --- | --- |
| FR-01 – Maintaining Document Records and Metadata | Document, User, ReferenceData | PK on DocumentID; owner required and must reference a valid User; controlled classification and status values. | Document indicator validation triggers; `sp_assert_indicator_id`; `vw_CodedValueIntegrity` | Document Owner; ownership validated by procedures. | TC-FR01-P01, TC-FR01-N01 | Script 110: invalid-domain and retired-value checks. |
| FR-02 – Maintain Document Version History | DocumentVersion, Document | PK (DocumentID, VersionNumber); positive version number; finalized versions protected; at most one CURRENT version per document. | `sp_create_document_version`; document-version immutability and CURRENT-version triggers | Document Owner | TC-FR02-P01, TC-FR02-N01, TC-FR02-N02 | Scripts 010, 020, 060, 070; script 180, checks 28–33. |
| FR-03 – Initiate Workflow | Workflow, WorkflowStep, WorkflowParticipant, DocumentVersion | Valid owner and document version; at least one step; valid participants, roles, and sequencing. | `sp_initiate_workflow`; `sp_transition_workflow` | Document Owner | TC-FR03-P01, TC-FR03-N01, TC-TX01-E01 | Scripts 010 and 080; workflow initiation and rollback evidence. |
| FR-04 – Maintain User Records | User, ReferenceData | PK on UserID; unique email; required user values; valid account status. | User indicator validation triggers | Administrator | TC-FR04-P01, TC-FR04-N01 | Script 180, checks 1–8. |
| FR-05 – Maintain User Roles | User, Role, UserRole | Valid User and Role FKs; composite PK on (UserID, RoleID); unique role name. | Controlled role assignment | Administrator | TC-FR05-P01, TC-FR05-N01 | Script 180, checks 9–14. |
| FR-06 – Assign Eligible Participants | WorkflowStep, WorkflowParticipant, UserRole | Participant must hold the required role; valid step relationship; duplicate assignments restricted. | `sp_initiate_workflow` | Document Owner during workflow configuration | TC-FR06-P01, TC-FR06-N01, TC-FK-02 | Scripts 010 and 060. |
| FR-07 – Support Workflow Action Types | WorkflowStep, ReferenceData | Step type must belong to the approved STEP_TYPE domain; action must match step type. | Reference-data validation triggers | Document Owner during workflow configuration | TC-FR07-P01, TC-FR07-N01, TC-DOMAIN-01 | Script 110, checks 6–16. |
| FR-08 – Retrieve Participant Assignments | WorkflowParticipant, WorkflowStep, Workflow | Worklist retrieves applicable assignments for the requested participant. | `vw_OutstandingActions`; `GET /api/workflows/{id}/assignments` | Assigned Participant | TC-FR08-P01 | Script 060, check 2; assignment API test. |
| FR-09 – Record Review / Acknowledgement | WorkflowParticipant | Assignment must be ACTIVE; duplicate completion prevented. | `sp_complete_review_acknowledgement` | Assigned Reviewer | TC-FR09-P01, TC-FR09-N01 | Script 060, checks 4–5; script 080 replay test. |
| FR-10 – Record Approval Decision | ApprovalDecision, WorkflowParticipant | Unique approval per participant; valid decision value; rejection requires a reason. | `sp_record_approval_decision`; approval immutability triggers | Assigned Approver | TC-FR10-P01, TC-FR10-N01, TC-DUP-01 | Scripts 030, 060, and 080. |
| FR-11 – Record Signature Event | Signature, WorkflowParticipant, DocumentVersion | Signer must be assigned; exact workflow document version required; duplicate signature prohibited. | `sp_record_signature`; signature immutability triggers | Assigned Signer | TC-FR11-P01, TC-FR11-N01, TC-DUP-02 | Scripts 060, 070, and 080. |
| FR-12 – Prevent Unauthorized Actions | Workflow, WorkflowStep, WorkflowParticipant, UserRole | Actor must match assigned user, hold required role, and act on an active, incomplete assignment; predecessor work must be complete. | Action procedures enforce authorization and state validation. | Assignment-specific authority | TC-FR12-N01, TC-SEQ-N01 | Scripts 010, 030, 060, and 080. |
| FR-13 – Maintain Lifecycle Statuses | Workflow, WorkflowStep, WorkflowParticipant, WorkflowStatusTransition | Only permitted status transitions are allowed; terminal states prevent further actions. | `sp_transition_workflow`; `trg_Workflow_ProtectStatusTransition`; `trg_Workflow_TerminalCascade` | Roles defined by WorkflowTransitionRole | TC-FR13-P01, TC-FR13-N01 | Scripts 050, 020, and 130. |
| FR-14 – Prevent Early Workflow Completion | Workflow, WorkflowStep, WorkflowParticipant | Required work must be complete before workflow completion. | `sp_advance_workflow` | System-controlled completion | TC-FR14-N01 | Script 060, checks 10 and 14. |
| FR-15 – Record Audit Events | AuditLog, five temporal history tables | Audit and history records are append-only; temporal validity and change type are constrained. | Audit/history triggers; `vw_AuditGrid`; `@audit_user_id` | Auditor read-only; application roles cannot modify protected history. | TC-FR15-P01, TC-AUD-N01, TC-AUD-N02, TC-HIST-01–05 | Scripts 070 and 130. |
| FR-16 – Cancellation and Expiration | Workflow, WorkflowParticipant, AuditLog, ReferenceData | Cancellation requires a reason; terminal states block further actions; completion after expiration is rejected. | `sp_cancel_workflow`; `sp_expire_workflows`; expiration-completion trigger | Owner or administrator for cancellation; system or administrator for expiration | TC-FR16-P01, TC-FR16-N01, TC-FR16-N02 | Scripts 010, 020, and 080; script 180, checks 34–37. |
| FR-17 – Outstanding Actions Report | Document, Workflow, WorkflowStep, WorkflowParticipant | Includes applicable active and incomplete work. | `vw_OutstandingActions` | Owner and assigned Participant within applicable scope | TC-FR17-P01 | Script 040 query output. |
| FR-18 – Retrieve Document History | Document, DocumentVersion, Workflow, ApprovalDecision, Signature, AuditLog, history tables | Finalized records protected; historical records available through history views. | `vw_DocumentHistory`; `vw_DocumentVersionHistory`; `vw_AuditHistory`; `vw_AuditGrid` | Auditor through database read permissions | TC-FR18-P01, TC-FR18-N01 | Scripts 070 and 130; audit API tests. |

**Notes:** User identity is simulated through the application interface; authorization is enforced through database procedures, role assignments, and application checks.

## 6. Testing and Test Evidence

This section documents the verification activities performed against the database, application service layer, workflow lifecycle, access controls, audit functionality, and performance-related behavior.

Testing evidence is organized by execution type. SQL demonstration scripts validate database behavior and workflow transactions. Python tests validate application endpoints, query construction, pagination, and API integration. Each test result is associated with its corresponding requirement or implementation area.

### 6.1 Test Execution Summary

The following results were recorded from a fresh database build. Each demonstration script was executed against its own database copy or in an order that preserved its required initial state.

| Test Script | Test Area | Result |
| --- | --- | --- |
| 010 | Initial workflow and authorization | 7/7 passed |
| 020 | Workflow lifecycle and expiration | 3/3 passed |
| 030 | Approval and rejection | 2/2 passed |
| 050 | Workflow transition validation | Passed |
| 060 | Workflow functional demonstrations | 18/18 passed |
| 070 | Audit and traceability | 22/22 passed |
| 080 | Resiliency and exception handling | 28/28 passed |
| 110 | Reference-data validation | 20/20 passed |
| 120 | Screen metadata validation | 19/19 passed |
| 130 | Temporal history and audit grid | 35/35 passed |
| 140 | Transaction rollback | 7/7 passed |

**Python automated tests**

| Metric | Result |
| --- | --- |
| Tests collected | 114 |
| Passed | 113 |
| Skipped | 1 |

The Python test results include application-level validation for workflow actions, assignment mapping, dashboard drill-down, audit retrieval, metadata validation, grid filtering, and keyset pagination.

### 6.2 Database Constraint and Integrity Tests

Database integrity is enforced through primary keys, foreign keys, unique constraints, NOT NULL constraints, CHECK constraints, reference-data validation, and triggers.

| Test ID | Validation Area | Expected Result | Verification |
| --- | --- | --- | --- |
| TC-PK-01 | Primary-key uniqueness | Duplicate primary-key values are rejected. | Confirm only one matching record exists. |
| TC-FK-02 | Participant role reference | Assignment with a role not held by the user is rejected. | Confirm no invalid assignment exists. |
| TC-NN-01 | Required document attributes | Missing required values are rejected. | Confirm invalid record was not inserted. |
| TC-UQ-01 | Document version uniqueness | Duplicate document version identifiers are rejected. | Confirm version key remains unique. |
| TC-UQ-02 | User-role uniqueness | Duplicate user-role assignments are rejected. | Confirm only one matching assignment exists. |
| TC-DOMAIN-01 | Reference-data domain | A value from an incorrect domain is rejected. | Confirm invalid coded value was not stored. |
| TC-DUP-01 | Approval uniqueness | A participant cannot submit duplicate approval decisions. | Confirm one approval record exists. |
| TC-DUP-02 | Signature uniqueness | A participant cannot submit duplicate signatures. | Confirm one signature record exists. |
| TC-IMM-01 | Finalized version immutability | Protected document versions cannot be modified or deleted. | Compare record values before and after the attempted operation. |

### 6.3 Workflow Functional Tests

These tests validate workflow initiation, participant assignment, review, approval, signature, authorization, sequencing, and completion.

| Test ID | Scenario | Expected Result | Verification |
| --- | --- | --- | --- |
| TC-FR03-P01 | Initiate a valid workflow | Workflow and associated steps and participants are created and activated according to the configured sequence. | Query workflow, steps, participants, and document version. |
| TC-FR06-N01 | Assign a participant without the required role | Assignment is rejected. | Confirm no invalid participant assignment exists. |
| TC-FR09-P01 | Complete a review or acknowledgement | Assigned participant is marked complete. | Query participant status. |
| TC-FR10-P01 | Record an approval decision | Approval is stored and workflow progression is reevaluated. | Query approval, participant, step, and workflow status. |
| TC-FR11-P01 | Record a signature | Signature is stored against the correct participant and document version. | Query signature and associated version. |
| TC-FR11-N01 | Sign a different document version | Signature operation is rejected. | Confirm no signature was created and assignment remains unchanged. |
| TC-FR12-N01 | Attempt an action as an unauthorized user | Action is rejected and no business state is changed. | Compare participant, step, and workflow state. |
| TC-SEQ-N01 | Attempt a later sequence before required earlier work is complete | Action is rejected. | Confirm later sequence remains pending. |
| TC-FR14-N01 | Attempt completion while required work remains outstanding | Workflow remains active. | Query workflow and incomplete participants. |
| TC-FR16-P01 | Cancel an active workflow with a reason | Workflow transitions to Cancelled and applicable work becomes non-actionable. | Query workflow, participants, and audit records. |
| TC-FR16-N01 | Attempt an action after cancellation | Action is rejected. | Confirm no new completion or action record exists. |

### 6.4 Lifecycle, Audit, and Temporal History Tests

| Test ID | Scenario | Expected Result | Verification |
| --- | --- | --- | --- |
| TC-FR13-P01 | Execute an allowed lifecycle transition | Workflow transitions to the permitted status. | Query workflow status and audit event. |
| TC-FR13-N01 | Attempt an invalid terminal-state transition | Transition is rejected. | Confirm workflow remains in its terminal status. |
| TC-FR15-P01 | Generate an audit event through a business operation | Corresponding audit record is created. | Query AuditLog. |
| TC-AUD-N01 | Attempt to update an audit record | Update is rejected. | Confirm original audit record remains unchanged. |
| TC-AUD-N02 | Attempt to delete an audit record | Delete is rejected. | Confirm original audit record remains present. |
| TC-HIST-01 through TC-HIST-05 | Validate temporal history for supported business records | Prior record versions are preserved with their validity intervals and change metadata. | Query the applicable history tables and history views. |
| TC-FR18-P01 | Retrieve document and workflow history | Historical records are returned through the history views and API. | Query history views and audit endpoints. |

### 6.5 Application Service and Interface Tests

Python automated tests validate the application service layer and its integration with the database.

| Test Area | Verification |
| --- | --- |
| API request validation | Invalid or incomplete request parameters are rejected. |
| Workflow actions | Available actions reflect workflow state and authorization rules. |
| Participant assignments | Assignment data maps to the appropriate workflow and metadata screens. |
| Workflow grid | Filters and sorting use controlled query definitions. |
| Keyset pagination | Cursor pagination returns records without duplicates or omissions. |
| Dashboard drill-down | Dashboard totals correspond to the associated filtered workflow results. |
| Audit retrieval | Audit records and as-of history are returned through the API. |
| Metadata validation | Required fields, length rules, and reference-data values are validated. |

Automated test execution: 113 passed, 1 skipped, 114 collected.

### 6.6 Transaction and Resiliency Tests

| Test ID | Scenario | Expected Result | Verification |
| --- | --- | --- | --- |
| TC-TX01-E01 | Induce a failure during workflow initiation | Entire workflow initiation transaction is rolled back. | Confirm no partial workflow, steps, participants, version changes, or success audit event remain. |
| TC-TX02-E01 | Induce a failure during an action transaction | Entire action transaction is rolled back. | Confirm no partial action, participant completion, workflow progression, or success audit event remains. |
| TC-CONC-01 | Attempt concurrent completion of the same assignment | At most one transaction completes the assignment. | Verify final assignment state and action-record count after a two-session test. |
| TC-FR02-N02 | Attempt to create a second CURRENT version for one document | Operation is rejected or the one-CURRENT-version invariant is preserved. | Query all versions for the document and confirm no more than one is CURRENT. |
| TC-FR16-N02 | Attempt assignment completion after the workflow expiration time | Completion is rejected. | Confirm participant remains incomplete and no action record is created. |

### 6.7 Additional Independent Verification

The following scenarios were originally marked * because the implementation existed without a dedicated demonstration. Each has since been independently demonstrated by `06_demo_tests/180_open_test_cases.sql` and `180_concurrency_test.sh`; the combined output is retained in `docs/demo_evidence/test_cases/180_open_test_cases_20261212.txt`.

| Test ID | Scenario | Expected Result | Status |
| --- | --- | --- | --- |
| TC-FR04-P01 | Insert a valid user record. | Valid user record is accepted and stored. | PASS — 180 #1–2 |
| TC-FR04-N01 | Attempt inserts with invalid required or domain values. | Invalid user records are rejected without changing the table. | PASS — 180 #3–8 |
| TC-FR05-P01 | Assign valid roles to a user. | Valid user-role relationships are stored. | PASS — 180 #9–11 |
| TC-FR05-N01 | Attempt duplicate and nonexistent role assignments. | Duplicate and invalid role assignments are rejected. | PASS — 180 #12–14 |
| TC-PAR-P01 | Complete one of two parallel steps sharing a sequence number. | Other parallel work remains active; later sequence does not activate prematurely. | PASS — 180 #15–16 |
| TC-PAR-P02 | Complete all required parallel work. | Next sequence becomes eligible for activation. | PASS — 180 #17 |
| TC-SEQ-BOUND-01 | Attempt to create a step with an invalid sequence number. | Invalid sequence number is rejected. | PASS — 180 #18–20 |
| TC-DATE-BOUND-01 | Test permitted date boundaries. | Boundary values are accepted when allowed by the configured rules. | PASS — 180 #21–23 |
| TC-DATE-N01 | Supply invalid workflow, participant, or step dates. | Dates violating configured rules are rejected. | PASS — 180 #24–27 |
| TC-CONC-01 | Execute simultaneous approval transactions. | Duplicate completion is prevented; only one approval is recorded. | PASS — concurrency test |
| TC-FR02-N02 | Attempt to create or promote a second CURRENT document version. | The one-CURRENT-version rule is enforced. | PASS — 180 #28–33 |
| TC-FR16-N02 | Attempt completion after workflow expiration. | Expired assignment completion is rejected. | PASS — 180 #34–37 |

### 6.8 Test Evidence and Demonstration Artifacts

Execution evidence is organized by the corresponding database test script and application test suite.

| Evidence Area | Artifact |
| --- | --- |
| Database validation | SQL output from `database/05_validation/` |
| Workflow demonstrations | SQL output from `database/06_demo_tests/` |
| Application tests | Python test execution output |
| Query and index validation | Query plans and performance comparison results |
| Audit and temporal history | Audit grid output and temporal history queries |
| Transaction rollback | Before-and-after database state verification |
| Independent scenario tests | Demonstration script output and verification queries |

#### Evidence Recording Convention

- **PASS** — The test was executed and the expected result was independently verified.
- **FAIL** — The test was executed and the expected result was not observed.
- **\*** — The implementation is present, but the specific scenario has not yet been independently demonstrated.

For an asterisked test, replace * after successful execution with:

`PASS — [Test ID]; [demo script/check number]; expected result verified by [verification query or output].`

The demonstration evidence should include the executed SQL, resulting output, and verification query. Evidence files should be retained with the project documentation so that each result can be reproduced.

## 7. Audit and History Design

### 7.1 Overview

The system implements auditability and historical record preservation through two complementary database mechanisms: business-event auditing and temporal record history. Both support investigation of past activity, but they preserve different information and serve distinct retrieval requirements.

Business-event auditing records significant operations performed by the application. These events are stored in AuditLog and identify activities such as workflow initiation, document-version creation, review completion, approval decisions, signatures, cancellation, and expiration. Each audit record describes an operation that occurred, rather than storing a complete snapshot of every affected database record.

Temporal record history preserves successive versions of selected operational records, including their current versions. Five entity-specific history tables track changes to documents, document versions, workflows, workflow steps, and workflow participants. These records support reconstruction of an entity's state at a particular point in time and comparison of its values across successive versions.

The distinction is fundamental to the design: AuditLog records business events, while temporal history preserves the actual states of selected records over time. Together, they provide both an event-oriented account of system activity and a record-oriented history of operational data.

### 7.2 Audit Event Catalogue

The AuditLog table records business events generated by database operations. Event classifications are controlled through the AUDIT_EVENT_TYPE reference-data domain, while affected record classifications are associated with AUDIT_RECORD_TYPE.

| Event Type | Generating Procedure | Audit Purpose |
| --- | --- | --- |
| WORKFLOW_INITIATED | `sp_initiate_workflow` | Records workflow initiation. |
| DOCUMENT_VERSION_CREATED | `sp_create_document_version` | Records creation of a document version. |
| REVIEW_COMPLETED / ACKNOWLEDGEMENT_COMPLETED | `sp_complete_review_acknowledgement` | Records completion of a review or acknowledgement action. |
| APPROVAL_RECORDED / APPROVAL_REJECTED | `sp_record_approval_decision` | Records an approval decision and its outcome. |
| SIGNATURE_RECORDED | `sp_record_signature` | Records a signature operation. |
| WORKFLOW_CANCELLED | `sp_cancel_workflow` | Records workflow cancellation. |
| WORKFLOW_COMPLETED / WORKFLOW_REJECTED / WORKFLOW_EXPIRED / WORKFLOW_STATUS_CHANGED | `sp_transition_workflow`, including calls made through `sp_expire_workflows` | Records workflow terminal events and status changes. |

Review and acknowledgement event names are constructed from the completed action followed by `_COMPLETED`. The event catalogue also defines WORKFLOW_PROGRESS and WORKFLOW_EXPIRY_SCAN as reserved event types; they are not currently emitted by the implemented procedures.

Audit inserts performed as part of a transactional business operation participate in that operation's transaction. When the operation succeeds, its audit event is committed with the corresponding business changes. When the operation fails and the transaction rolls back, the audit insert is rolled back as well. This ensures that AuditLog does not retain a committed successful-operation event for a business operation whose changes were rolled back.

### 7.3 Audit Record Structure

AuditLog stores the business-event record, including its event type, affected record classification, timestamp, actor information, and associated event context. The configured AUDIT_EVENT_TYPE and AUDIT_RECORD_TYPE domains restrict event and record classifications to recognized values.

The design follows several principles:

- **Controlled classifications:** Event types and affected record types use the configured reference-data domains.
- **Actor attribution:** The application supplies actor context through the database session.
- **Chronological retrieval:** Event timestamps provide the basis for ordering and investigating business activity.
- **Record protection:** Audit records are exposed through read-only queries and protected against ordinary updates and deletes.
- **Appropriate event context:** Audit records contain information needed to understand an operation without storing passwords, credentials, or unnecessary sensitive information.

The `vw_AuditHistory` view presents AuditLog records together with associated user information. It is distinct from `vw_AuditGrid`, which is generated from the temporal history tables and supplies field-level changes to the application's Audit Trail interface.

The authoritative AuditLog attributes, data types, nullability, and relationships are defined in Section 2, Database Design and Logic.

### 7.4 Audit and History Protection

AuditLog and the temporal history tables use separate protection mechanisms because they preserve different kinds of information.

**AuditLog protection.** The audit table is protected through database triggers and permissions. `trg_AuditLog_PreventUpdate` and `trg_AuditLog_PreventDelete` reject attempts to modify or delete existing audit records. Audit inserts remain part of the corresponding business transaction, so the event and the operation it represents are committed or rolled back together.

**Temporal history protection.** The five temporal history tables use dedicated triggers and database grants to enforce append-only behavior while allowing controlled closure of a historical version.

| Protection Mechanism | Implementation | Behavior |
| --- | --- | --- |
| History version closure | `trg_*History_AppendOnlyUpdate` | Allows the current version to be closed by setting ValidTo; rejects other updates. |
| History deletion protection | `trg_*History_PreventDelete` | Rejects every DELETE, regardless of the database user. |
| Read permissions | SELECT-only grants for application, auditor, and administrator roles | Allows historical retrieval without granting direct write access. |
| Application write restriction | Database grants | Application-role write attempts against protected history tables are rejected by MySQL with error 1142. |

The history triggers reject prohibited updates and deletes even when issued by the administrator database role. Bypassing these protections requires removing or altering the triggers, which requires DDL privileges held by the build login. Ordinary application, auditor, and administrator database roles do not have those privileges.

These controls protect audit and historical records against modification through the configured database access paths. They do not extend to an actor with access to the separate build credentials and the ability to change the database structure.

### 7.5 Temporal History Architecture

The temporal history implementation preserves successive versions of five operational entities. Rather than maintaining only the latest state or storing changes in a generic log, each entity has a dedicated history table containing its historical attributes and temporal metadata.

| History Table | Source Entity | Historical Information |
| --- | --- | --- |
| DocumentHistory | Document | Every recorded version of a document. |
| DocumentVersionHistory | DocumentVersion | Every recorded version of a document-version record. |
| WorkflowHistory | Workflow | Every recorded version of a workflow. |
| WorkflowStepHistory | WorkflowStep | Every recorded version of a workflow step. |
| WorkflowParticipantHistory | WorkflowParticipant | Every recorded version of a participant assignment. |

Each history table retains the source entity's attributes alongside the following temporal and change metadata.

| Attribute | Purpose |
| --- | --- |
| HistoryID | Identifies an individual historical version. |
| ValidFrom | Identifies when the version became effective. |
| ValidTo | Identifies when the version ceased to be current; NULL indicates the current version. |
| ChangeType | Identifies the operation that produced the version, such as INSERT, UPDATE, DELETE, or BASELINE. |
| ChangedByUserID | Identifies the associated application user when available. |
| ChangedByDbLogin | Records the database login associated with the change. |

#### 7.5.1 History Capture and Version Closure

A total of 15 temporal triggers capture INSERT, UPDATE, and DELETE operations across the five source tables. These are AFTER triggers, so history capture occurs within the same transaction as the source-record change. If the original operation rolls back, the corresponding history changes roll back as well.

When a source record is inserted, its trigger creates an initial history version. When an existing record is updated, the trigger closes the current history version by setting `ValidTo = NOW(6)` and creates a new version containing the resulting record state. The new version receives its own ValidFrom timestamp and remains current until a subsequent change closes it.

The update triggers use null-safe comparisons to determine whether tracked source values actually changed. An UPDATE statement that leaves all tracked values unchanged does not create an unnecessary history version.

When a source record is deleted, the trigger closes its current history version and creates a deletion tombstone. The tombstone uses the same timestamp for ValidFrom and ValidTo, indicating that the deleted state does not represent a period during which the record existed as an operational record. Consequently, an as-of query after deletion does not return the deleted record as though it were still present.

Changes caused by database cascades are captured through the same mechanism. For example, when `trg_Workflow_TerminalCascade` cancels outstanding workflow steps and participants after a workflow enters a terminal state, those source-record updates activate the corresponding temporal history triggers. The resulting changes are preserved in WorkflowStepHistory and WorkflowParticipantHistory like other updates.

#### 7.5.2 Actor Attribution

Before executing a database procedure, the API sets the session variable `@audit_user_id` on its database connection. The history triggers read this value and store it as ChangedByUserID, associating the historical change with the application user responsible for the request.

The ChangedByDbLogin value is captured using `USER()`. Within a trigger, `CURRENT_USER()` identifies the trigger's definer rather than the database login that initiated the operation. Using `USER()` preserves the initiating connection's login information.

#### 7.5.3 Initial Baseline

The temporal history tables were introduced in schema version 1.6.0. Existing source records therefore required an initial historical version when the migration was applied.

The baseline migration creates one BASELINE history version for each applicable existing source record. Its timestamp reflects the migration time rather than an estimated original creation or modification date. This establishes the beginning of reliable temporal history without inventing earlier states that the database did not preserve.

The baseline operation is safe to rerun: records that already have their baseline history are not duplicated.

#### 7.5.4 History Design Choice

The implementation uses five entity-specific history tables rather than one generic history table. This approach preserves typed columns that retain the original data types of each source entity, allows historical states to be queried using ordinary SQL, and makes it possible to extend history tracking one entity at a time. A generic log would require a more complicated representation of different entity attributes and make point-in-time reconstruction less straightforward.

The history tables are logically associated with their source entities but do not use conventional foreign keys to those source records. This allows historical records to remain available independently of changes to or deletion of the current operational records.

### 7.6 Historical Retrieval and Reconstruction

The database provides two distinct retrieval paths: AuditLog views for business-event records and temporal history queries for reconstructing historical record states.

#### 7.6.1 Existing AuditLog Views

The original business-event auditing design includes the following view.

| Database View | Source | Purpose |
| --- | --- | --- |
| `vw_AuditHistory` | AuditLog and User | Presents business-event records with associated user information. |

The existing `vw_DocumentHistory` and `vw_DocumentVersionHistory` views are based on the live Document and DocumentVersion tables. They are not the temporal history views introduced in schema version 1.6.0.

#### 7.6.2 Temporal History Retrieval

The temporal history implementation exposes the following retrieval view and API endpoints.

| Database View | Source | Purpose |
| --- | --- | --- |
| `vw_AuditGrid` | Five temporal history tables | Converts historical record versions into a field-level change timeline for the Audit Trail interface. |

| API Endpoint | Purpose |
| --- | --- |
| `GET /api/audit` | Retrieves field-level historical changes through `vw_AuditGrid`. |
| `GET /api/audit/{entity}/{id}/as-of` | Reconstructs a historical record state at a specified timestamp using the temporal history tables. |

The `vw_AuditGrid` view transforms successive record versions into a field-level change history. It uses `LAG()` to place each version alongside its preceding version, then uses `JOIN LATERAL` with `UNION ALL` to produce one row per tracked attribute. Only attributes whose values actually changed are retained. For coded fields, ReferenceData identifiers are displayed as their corresponding codes, making a status change readable as ACTIVE → CANCELLED rather than as a change between numeric identifiers.

The view also exposes WorkflowID and DocumentID, allowing a workflow-level search to retrieve related changes across the workflow, its steps, and its participants. This provides a connected history without requiring users to investigate each underlying entity separately.

The Audit Trail screen retrieves temporal history through `vw_AuditGrid`. It provides filters, a chronological change grid, a record drawer containing the selected record's timeline, and an as-of snapshot control. It does not display AuditLog business-event records.

#### 7.6.3 Point-in-Time Reconstruction

A representative temporal query retrieves the historical state of a workflow at a specified timestamp:

```sql
SELECT *
FROM WorkflowHistory
WHERE WorkflowID = 2
  AND ValidFrom <= '2026-12-10 12:00:00'
  AND (
      ValidTo IS NULL
      OR ValidTo > '2026-12-10 12:00:00'
  );
```

The validity interval identifies the version effective at the requested time. A version is applicable when its ValidFrom is at or before the requested timestamp and its ValidTo is either NULL or later than that timestamp.

For chronological investigation of recorded field changes, the audit grid can be queried:

```sql
SELECT
    EventDateTime,
    EntityName,
    AttributeName,
    OldValue,
    NewValue,
    ChangedByName
FROM vw_AuditGrid
WHERE WorkflowID = 2
ORDER BY EventDateTime, HistoryID;
```

These queries serve different purposes. The temporal query reconstructs the state of a specific record at a point in time, while the audit-grid query presents individual field changes and their associated context in chronological order.

### 7.7 Historical Record Immutability

Approval decisions and signatures do not have separate temporal history tables because they are immutable after insertion. Database triggers prevent subsequent updates or deletions to these records, preserving their original values in their respective operational tables.

Their associated business activity is also represented through AuditLog. This provides the event context for approval and signature operations without requiring duplicate temporal snapshots of records that cannot be modified after creation.

### 7.8 Audit and History Verification

Audit and history functionality is covered by build-time SQL validation, demonstration scripts, and automated application tests. Each verifies a different part of the implementation.

| Evidence | Verification Coverage |
| --- | --- |
| `05_validation/120_audit_history_validation.sql` | Runs during every build. Checks required objects, column consistency, one current history version per live source record, no current version for deleted source records, agreement between current history and live records, and prohibited write permissions. |
| `06_demo_tests/130_audit_history_demo.sql` | Contains 35 checks covering INSERT, UPDATE, no-op UPDATE, DELETE, as-of reconstruction, audit-grid output, terminal-cascade history capture, append-only protection, and transaction rollback. |
| `06_demo_tests/070_audit_traceability_demo.sql` | Demonstrates AuditLog event generation and audit-record protection. |
| `tests/test_audit.py` | Tests API filters and pagination, end-to-end actor attribution, as-of retrieval, HTTP 400 error handling, and rejection of unauthorized history-table writes with MySQL error 1142. |

The build-time validation script checks structural and historical consistency on every database build. The temporal demonstration exercises the history mechanisms directly, while the automated API tests cover retrieval, actor attribution, and application-level access controls.

Test 9 of `020_positive_lifecycle_tests.sql`, which checks the WORKFLOW_EXPIRED audit event, previously failed because `sp_expire_workflows` wrote the event twice. Migration 054 (`230_expire_workflows_single_audit.sql`, schema version 1.7.0) removed the duplicate insert, and the test now passes.

## 8. Performance and Index Design

### 8.1 Purpose and Scope

This section documents the database indexes implemented to support operational queries and the performance evaluation used to assess their effectiveness. Index selection focuses on workflow retrieval, dashboard queries, keyset pagination, workflow advancement, and historical record access. The design also accounts for indexes already provided by primary keys, foreign keys, and unique constraints to avoid redundant access paths.

The evaluation considers both query performance and the trade-offs associated with maintaining additional indexes. Indexes are therefore assessed against the application's actual query patterns, execution plans, and measured execution times.

### 8.2 Operational Query Inventory

The following query patterns represent the primary database access requirements identified during application development and performance testing.

| Query ID | Operational Query | Tables / Views | Access Pattern |
| --- | --- | --- | --- |
| Q-01 | Retrieve a document's current version | DocumentVersion | Filter by DocumentID and current-version status. |
| Q-02 | Retrieve active assignments for a user | WorkflowParticipant, WorkflowStep | Filter by user and assignment status; join through WorkflowStepID. |
| Q-03 | Retrieve workflow steps in execution order | WorkflowStep | Filter by WorkflowID and order by SequenceNumber. |
| Q-04 | Retrieve document version history | DocumentVersion | Filter by DocumentID and order by VersionNumber. |
| Q-05 | Retrieve historical record changes | Temporal history tables, `vw_AuditGrid` | Filter by source record or workflow and retrieve changes chronologically. |
| Q-06 | Retrieve workflows by status and start date | `vw_WorkflowGrid`, Workflow | Filter by status and start date; support sorting and pagination. |
| Q-07 | Retrieve dashboard metrics | `vw_WorkflowDashboardMetrics` | Aggregate workflow counts and status metrics. |
| Q-08 | Retrieve completed workflows for a date range | Workflow | Filter by status and completion date. |
| Q-09 | Check outstanding required assignments for a workflow step | WorkflowParticipant | Determine whether required assignments remain outstanding before advancing the workflow. |

### 8.3 Index Implementation

Indexes were introduced incrementally as query requirements and performance testing identified opportunities for improvement. The implementation includes indexes established during the midterm database design and additional indexes introduced afterward to address operational retrieval and measured performance requirements.

#### 8.3.1 Indexes Established by the Midterm

The following indexes were part of the database design before the later performance improvements.

| Index | Indexed Columns | Query Supported | Purpose |
| --- | --- | --- | --- |
| DocumentVersion primary key | DocumentID, VersionNumber | Q-01, Q-04 | Supports document-specific version retrieval and version ordering. |
| `idx_WorkflowStep_Workflow_Sequence` | WorkflowStep: WorkflowID, SequenceNumber | Q-03 | Retrieves workflow steps in execution order. |
| `idx_Workflow_Status` | Workflow: WorkflowStatusID | Q-06, Q-07 | Supports workflow status filtering and dashboard queries. |
| `idx_Workflow_Status_Expiration` | Workflow status and expiration date | Workflow expiration processing, Q-07 | Identifies workflows eligible for expiration processing. |
| `idx_WorkflowParticipant_User_Status_DueDate` | WorkflowParticipant: user, assignment status, due date | Q-02 | Retrieves a user's assignments by status and due date. |
| `idx_WorkflowParticipant_Step_Status_Required` | WorkflowParticipant: WorkflowStepID, assignment status, required flag | Q-09 | Checks whether required assignments in a step remain outstanding. |

The DocumentVersion primary key is composite, using (DocumentID, VersionNumber). Its column order supports both retrieving all versions associated with a document and ordering those versions by version number. A separate index with the same column sequence would duplicate this access path.

#### 8.3.2 Indexes Added After the Midterm

Additional indexes were introduced to improve workflow-grid retrieval, dashboard queries, completed-workflow filtering, and temporal history access.

| Index | Indexed Columns | Query Supported | Purpose |
| --- | --- | --- | --- |
| `idx_Workflow_StartDate_ID` | Workflow: StartDateTime, WorkflowID | Q-06, Q-07 | Supports default workflow-grid sorting and keyset pagination. |
| `idx_Workflow_Status_StartDate_ID` | Workflow: WorkflowStatusID, StartDateTime, WorkflowID | Q-06, Q-07 | Supports status filtering combined with start-date ordering and pagination. |
| `idx_Workflow_Status_Completion` | Workflow: WorkflowStatusID, CompletionDateTime | Q-07, Q-08 | Supports completed-workflow queries and completion-date filtering. |
| `ix_*History_Record` | Each temporal history table: source record ID, ValidFrom, HistoryID | Q-05 | Supports record-specific historical timelines and chronological retrieval. |

The history indexes follow a consistent naming pattern across the five temporal history tables. By placing the source record identifier first, they allow record-specific queries to narrow the relevant history rows before ordering the results by their temporal attributes. This avoids requiring a scan of the complete history dataset to retrieve the timeline for an individual record.

Primary-key, foreign-key, and unique-constraint indexes provide additional access paths for entity relationships and integrity enforcement. These existing indexes are considered alongside workload-specific indexes when evaluating whether another index is necessary.

#### 8.3.3 Index Design Considerations

Composite index column order reflects the filtering, joining, sorting, and pagination requirements of the corresponding queries. For example, the workflow-grid indexes place the status or start-date columns before the workflow identifier. This ordering supports queries that filter on those leading columns and retrieve results using the corresponding date and identifier ordering. Similarly, the history indexes begin with the source record identifier so that the database can locate the relevant records before retrieving them chronologically.

Index selection also accounts for selectivity and write overhead. Although an additional index can reduce the amount of data examined by a query, it also requires storage and maintenance during inserts, updates, and deletes. Indexes on columns with low selectivity may provide limited benefit when a large proportion of the table matches the filter. The implementation therefore evaluates indexes using actual query plans and measured execution times rather than assuming that adding an index will improve every workload.

### 8.4 Query Optimization and Pagination

The workflow grid retrieves records through `vw_WorkflowGrid` and uses keyset pagination rather than increasingly expensive OFFSET-based pagination. The application uses the final workflow's sort values from the current page as the cursor for the next request. The subsequent query resumes from that position instead of locating and discarding all preceding rows.

The grid supports filtering by workflow owner, initiator, status, purpose, start date range, and title. The implemented workflow indexes support the common status- and date-based access paths. Owner and title filtering use a different access path: these filters reach Workflow through the Document lookup using `idx_Workflow_Document`. Consequently, the additional status and date indexes do not directly accelerate those filters.

Dashboard queries also benefit from the implemented workflow indexes. The recorded query plans show the use of `idx_Workflow_Status`, `idx_Workflow_StartDate_ID`, `idx_Workflow_Status_Completion`, and `idx_Workflow_Status_Expiration` across the dashboard's underlying queries. Together, these indexes support the status, date, completion, and expiration access patterns used to calculate the displayed metrics.

### 8.5 Performance Evaluation

Performance was evaluated using representative synthetic data and MySQL query-plan and execution-time comparisons. The scale-test dataset contained 10,005 Workflow records, 10,004 Document records, 21,054 WorkflowStep records, 21,054 WorkflowParticipant records, and 46,796 AuditLog records.

The before-and-after index comparison was performed by making the three additional workflow indexes invisible, executing the same representative queries, and then making the indexes visible again. This allowed query behavior without those indexes to be compared with behavior when they were available to the optimizer, while keeping the underlying test data and query patterns consistent.

Execution times were collected across five runs, with the median reported below.

#### 8.5.1 Measured Results

| Query / Operation | Before Optimization | After Optimization | Observed Result |
| --- | --- | --- | --- |
| Workflow grid first page | 10.53 ms | 2.06 ms | Approximately 5.1× faster. |
| Deep workflow page (row 5,002) | 28.32 ms using OFFSET | 1.90 ms using keyset pagination with indexes | Substantially faster deep-page retrieval. |
| Completed Today query | 9.19 ms | 0.82 ms | Approximately 11.2× faster. |
| Dashboard metrics | 10.23 ms | 1.91 ms | Approximately 5.3× faster. |

The deep-page comparison also measured keyset pagination without the additional workflow indexes. That query completed in 8.81 ms, compared with 28.32 ms using OFFSET pagination and 1.90 ms using keyset pagination with the indexes available.

These results distinguish the contribution of the pagination strategy from the additional benefit of indexing. Keyset pagination reduced the cost of retrieving a deep page by avoiding the need to skip preceding rows. The additional workflow indexes reduced the measured execution time further by providing more efficient access paths for the query.

#### 8.5.2 Historical Query Performance

Historical record retrieval was evaluated separately using approximately 72,000 temporal history rows. The measured results were:

| Historical Query | Execution Time |
| --- | --- |
| Retrieve history for one record | 3 ms |
| Retrieve history for one workflow | 0.7 s |
| Retrieve an unfiltered first page | 1.8 s |

Record-specific retrieval performs efficiently because the source-record history indexes narrow the search to the relevant records. Workflow-level and unfiltered queries examine a broader portion of the historical dataset, resulting in higher execution times.

If the history dataset grows substantially, a potential optimization is to materialize frequently requested audit or historical views, as discussed in `docs/Audit_Trail_Design.md`, Section 12.1. Materialization could reduce the work required to repeatedly assemble broad historical result sets at query time.

#### 8.5.3 Query Patterns with Limited Improvement

Not every query pattern experienced a meaningful performance improvement. Owner-based filtering and title searches showed little or no improvement in the measured tests because their access path reaches Workflow through the Document lookup using `idx_Workflow_Document`, rather than through the newly introduced status and date indexes.

Similarly, retrieving the count of all workflows requires examining the complete matching set of records. An additional index does not eliminate that work when the query must count every workflow. These results demonstrate that index effectiveness depends on query structure, filter selectivity, and data distribution. The presence of an index alone does not guarantee a performance improvement.

#### 8.5.4 Performance Evidence

| Evidence ID | Evaluation | Evidence Location |
| --- | --- | --- |
| PERF-E01 | Workflow grid first-page performance | `explain_gui_queries_20261207T012309.md` |
| PERF-E02 | Deep-page keyset versus OFFSET pagination | `explain_gui_queries_20261207T012309.md` |
| PERF-E03 | Completed Today query performance | `explain_gui_queries_20261207T012309.md` |
| PERF-E04 | Dashboard query performance | `explain_gui_queries_20261207T012309.md` |
| PERF-E05 | Earlier EXPLAIN run | `explain_gui_queries_20261207T011529.md` |
| PERF-E06 | Scale-test execution tooling | `07_scale_tests/010_scalability_performance_tests.sql` |
| PERF-E07 | Scale-test data generation tooling | `04_seed/scale/generate_scale_data.py` |
| PERF-E08 | GUI query-plan inspection tooling | `explain_gui_queries.py` |

The EXPLAIN files provide query-plan evidence, including index selection, estimated rows, and execution-plan details. The SQL test script and Python generator identify the tooling used to create and evaluate the scale-test workload.

### 8.6 Index Trade-offs

Indexes improve retrieval efficiency but introduce additional storage requirements and maintenance overhead during inserts, updates, and deletes. The implementation prioritizes indexes associated with frequently executed operational queries and measured performance bottlenecks. Composite indexes are structured around the filtering and ordering requirements of their corresponding queries, while existing primary-key and unique-constraint indexes are reused where appropriate.

The performance evaluation demonstrates that the benefits of indexing vary by workload. Workflow-grid retrieval, completed-workflow filtering, and dashboard queries showed substantial improvements, while owner-based filtering, title searches, and broad aggregation queries remained constrained by their underlying access patterns. Index design therefore balances retrieval performance with storage and write costs, using measured query behavior to guide optimization decisions.

## 9. Resiliency, Recovery, and Data Integrity

### 9.1 Purpose and Scope

This section documents the database mechanisms used to preserve data integrity, prevent partially completed business operations, enforce workflow rules, and support recovery. The implementation relies on MySQL transactions, stored procedures, relational constraints, workflow transition enforcement, append-only historical records, and database backup procedures.

The design addresses transaction failures, concurrent operations, invalid state changes, workflow termination, historical record preservation, and database recovery. Detailed entity definitions and constraints are documented in Section 2, while deployment and migration recovery are covered in Section 10, Build and Deployment Design.

### 9.2 Critical Transaction Inventory

Critical multi-step business operations are implemented through database stored procedures. Procedures that own transactions group related inserts and updates into a single unit of work. If a required operation fails, the transaction handler rolls back the changes rather than leaving partially committed business state.

| Transaction ID | Operation | Primary procedure | Failure behavior |
| --- | --- | --- | --- |
| TX-01 | Initiate workflow | `sp_initiate_workflow` | Rolls back workflow creation and associated records. |
| TX-02 | Record approval decision | `sp_record_approval_decision` | Rolls back the decision and associated state changes. |
| TX-03 | Record signature | `sp_record_signature` | Rolls back signature insertion and associated changes. |
| TX-04 | Cancel workflow | `sp_cancel_workflow` | Rolls back cancellation changes and the associated audit event. |
| TX-05 | Create document version | `sp_create_document_version` | Rolls back version creation and associated changes. |
| TX-06 | Complete review acknowledgement | `sp_complete_review_acknowledgement` | Rolls back the acknowledgement and associated state changes. |
| TX-07 | Advance workflow | `sp_advance_workflow` | Executes within the calling procedure's transaction. |
| TX-08 | Expire workflows | `sp_expire_workflows` | Rolls back the affected transaction if a required operation fails. |
| TX-09 | Execute workflow transition | `sp_transition_workflow` | Executes within the calling procedure's transaction. |

`sp_advance_workflow` and `sp_transition_workflow` are transactional helpers. They do not establish independent transaction boundaries or define their own transaction exit handlers. Errors propagate to the calling procedure, whose transaction handler rolls back the complete operation.

The application performs business writes through stored procedures rather than directly modifying operational tables. This centralizes transaction management and business-state enforcement within the database layer.

### 9.3 Transaction and Failure Handling

Critical procedures follow a consistent transaction pattern: validate the requested operation, verify the relevant workflow, assignment, or document state, perform the required changes, record the associated business audit event when applicable, and commit only after all required operations succeed. If an error occurs, the procedure rolls back its transaction and propagates the failure to the application.

Business audit events are written within the same transaction as their corresponding operations. For example, an approval decision and its audit event either commit together or are rolled back together.

The API translates database and application failures into HTTP responses:

| Failure condition | HTTP response |
| --- | --- |
| Procedure rule violation or invalid business operation | 400 |
| Missing workflow or user | 404 |
| Duplicate record or conflicting assignment state | 409 |
| Requested action is not offered or authorized | 403 |
| Database unavailable | 503 |
| Unexpected application or database error | 500 |

Operational reads use views or read-only queries, while business writes are routed through stored procedures. This separates data retrieval from controlled state-changing operations.

### 9.4 Integrity and Concurrency Controls

The database combines primary keys, foreign keys, unique constraints, stored-procedure validation, triggers, and database permissions to protect entity relationships and business rules.

| Integrity requirement | Implemented control | Verification |
| --- | --- | --- |
| Prevent duplicate document versions | Composite primary key on (DocumentID, VersionNumber) in DocumentVersion. | Attempt duplicate version insertion. |
| Prevent duplicate user-role assignments | Composite primary key on (UserID, RoleID) in UserRole. | Attempt duplicate assignment. |
| Prevent orphaned workflow steps | Foreign key from WorkflowStep to Workflow. | Attempt insertion with nonexistent WorkflowID. |
| Enforce coded-value domains | `*_IndicatorCheckInsert` and `*_IndicatorCheckUpdate` triggers. | Attempt invalid indicator values; inspect `vw_CodedValueIntegrity`. |
| Prevent duplicate approval decisions | Unique constraint on ApprovalDecision.WorkflowParticipantID. | Attempt a second decision for the same assignment. |
| Prevent duplicate signatures | Unique constraint on Signature.WorkflowParticipantID. | Attempt a second signature for the same assignment. |
| Enforce workflow transitions | `trg_Workflow_ProtectStatusTransition`. | Attempt a transition not defined as active and permitted. |
| Ensure assigned users hold the required role | Composite foreign key from WorkflowParticipant (UserID, RoleID) to UserRole. | Attempt assignment using an unassigned role. |
| Protect finalized decisions and signatures | Immutability triggers on ApprovalDecision and Signature. | Attempt UPDATE or DELETE. |
| Protect finalized document versions | `trg_DocumentVersion_PreventFinalizedUpdate` and `trg_DocumentVersion_PreventFinalizedDelete`. | Attempt to modify or delete a protected version. |
| Protect business audit records | `trg_AuditLog_PreventUpdate` and `trg_AuditLog_PreventDelete`. | Attempt UPDATE or DELETE. |
| Protect temporal history | Append-only triggers restrict updates to permitted version closure and reject all deletes. | Attempt to modify or delete historical records. |
| Prevent concurrent duplicate actions | Action procedures use `SELECT ... FOR UPDATE`. | Submit concurrent actions against the same assignment. |
| Close outstanding work when a workflow ends | `trg_Workflow_TerminalCascade`. | Terminate a workflow with outstanding assignments. |
| Prevent partial business operations | Transactional procedures and rollback handlers. | Force a required operation to fail and verify rollback. |
| Restrict unauthorized database changes | Database roles and grants. | Attempt prohibited operations using restricted accounts. |

Coded-value enforcement is performed by the indicator-check triggers on inserts and updates. `vw_CodedValueIntegrity` provides a reporting view for identifying coded-value issues; it does not itself enforce domain membership.

#### 9.4.1 Workflow State Enforcement

Workflow transitions are governed by WorkflowStatusTransition and WorkflowTransitionRole. These metadata tables define permitted source and destination statuses, whether a transition is active, which business roles may perform it, and whether a reason or user confirmation is required. They also provide action labels and display ordering for the interface.

The trigger `trg_Workflow_ProtectStatusTransition` rejects changes to Workflow.WorkflowStatusID when no corresponding active and permitted transition exists. This prevents direct status updates from bypassing the configured workflow rules.

The application retrieves available actions through `sp_get_allowed_workflow_transitions` and checks authorization before executing a requested operation. Unauthorized or unavailable actions are rejected with HTTP 403. Cancellation is performed through `sp_cancel_workflow`, while rejection is recorded through `sp_record_approval_decision`; both procedures invoke the required internal transition logic within their transactions.

#### 9.4.2 Concurrency and Duplicate Requests

Action procedures use `SELECT ... FOR UPDATE` to lock the relevant assignment rows before performing state changes. If two requests attempt to act on the same assignment, the second waits for the first transaction to finish. After the lock is released, the second request observes the updated assignment state and is rejected if the assignment is no longer eligible for the requested action.

Unique constraints provide an additional safeguard against duplicate approval decisions and signatures. Together, row locking, state validation, and uniqueness constraints prevent concurrent requests from independently completing the same protected business action.

These controls apply to the specific operations and records covered by the procedures and constraints. They do not constitute a general-purpose idempotency-key mechanism for every API request.

### 9.5 Workflow Recovery and Historical Preservation

When a workflow is cancelled, rejected, or expired, its terminal state prevents further ordinary workflow actions. The trigger `trg_Workflow_TerminalCascade` cancels workflow steps and participants that remain open, while preserving completed assignments and previously recorded business decisions.

| Scenario | Expected database behavior |
| --- | --- |
| Initiate a workflow | `sp_initiate_workflow` creates the workflow and its associated records. |
| Record an eligible approval | The decision is permitted when assignment, workflow-state, and authorization checks succeed. |
| Cancel an active workflow | Cancellation proceeds when the configured transition and required conditions are satisfied. |
| Reject an active workflow | The rejection is recorded and the workflow enters its terminal state. |
| Expire an eligible workflow | The system expiration procedure performs the configured operation. |
| End a workflow with open assignments | Outstanding steps and participants are cancelled; completed ones remain unchanged. |
| Act on an assignment after workflow termination | The operation is rejected because the workflow is no longer eligible. |
| Modify a finalized approval or signature | The immutability controls reject the modification. |

The terminal-state cascade preserves completed business activity while preventing unfinished work from remaining active after the parent workflow has ended.

### 9.6 Historical Record Protection

The database uses two complementary mechanisms to preserve system activity: business-event auditing and temporal record history.

**Business-event auditing.** AuditLog records events such as approvals, signatures, cancellations, and expirations. The triggers `trg_AuditLog_PreventUpdate` and `trg_AuditLog_PreventDelete` enforce append-only behavior.

**Temporal record history.** Five history tables preserve successive versions of selected operational entities:

- DocumentHistory
- DocumentVersionHistory
- WorkflowHistory
- WorkflowStepHistory
- WorkflowParticipantHistory

Each history record preserves source-record values alongside ValidFrom, ValidTo, ChangeType, ChangedByUserID, and ChangedByDbLogin.

Temporal-history protections include:

- History records cannot be deleted.
- Updates are restricted to closing an existing current version by setting ValidTo.
- Application, auditor, and administrator database roles have SELECT-only access to history tables.
- Database triggers enforce append-only behavior and temporal version closure.

The database validation suite checks that each live source record has exactly one current history version, deleted source records have no current version, current history values match their live source records, and the application login cannot modify or delete historical records.

ApprovalDecision and Signature do not have separate temporal history tables because they are immutable after insertion. Their associated business events are preserved through AuditLog.

Detailed temporal-history implementation and historical-query behavior are documented in `docs/Audit_Trail_Design.md`.

### 9.7 Database Backup and Restoration

The project provides `backup_database.sh` to create SQL dumps using `mysqldump`. The backup command uses `--single-transaction` to obtain a consistent snapshot of transactional tables without locking them for the duration of the dump. The `--databases` option includes database creation and selection statements in the resulting SQL file.

The backup includes:

- Database schema and table definitions.
- Stored procedures and functions.
- Triggers.
- Scheduled events.
- Table data.

Backup files are written to:

```
.build-work/backups/<database>-<timestamp>.sql
```

A backup can be restored using:

```bash
mysql -u <user> -p < backup.sql
```

Because the dump includes its own CREATE DATABASE and USE statements, the restore command does not require a separate database name. The target MySQL environment must permit database creation and provide the required privileges.

Restoration is performed manually using the generated SQL dump. Following restoration, the database validation scripts provide a means of checking database structure, data integrity, workflow behavior, and historical records.

### 9.8 Build and Migration Recovery Controls

Database build and migration behavior is managed by the separate Build, Deployment, and Versioning process. The deployment engine records successful build executions and applied migrations, verifies migration checksums, and distinguishes fresh installations from upgrades.

By default, the build process refuses to modify an existing database. `ALLOW_DATABASE_UPGRADE=YES` authorizes the application of unapplied migrations while preserving existing data, whereas `ALLOW_DATABASE_RECREATE=YES` authorizes a destructive rebuild.

Previously applied migrations are skipped when their checksums match the recorded values. Modified historical migrations are rejected rather than silently executed. Database validation scripts run after deployment, including during upgrades in which previously applied migrations are skipped.

### 9.9 Resiliency and Integrity Verification

Database and application behavior is evaluated through SQL validation scripts, functional demonstrations, and pytest tests.

| Verification area | Test location | Purpose |
| --- | --- | --- |
| Build validation | `05_validation/010` through `05_validation/120` | Evaluates database structure and integrity after deployment. |
| Transaction rollback | `06_demo_tests/010_exception_transaction_tests.sql` | Verifies rollback when a required transaction operation fails. |
| Resiliency behavior | `06_demo_tests/080_resiliency_demo.sql` | Exercises failure handling and database resiliency. |
| Workflow transition enforcement | `06_demo_tests/050_trigger_update_demo.sql` | Verifies metadata-driven transition restrictions. |
| Audit and history validation | `05_validation/120_audit_history_validation.sql` and `06_demo_tests/130_audit_history_demo.sql` | Evaluates historical records and audit protections. |
| API and database integration | `test_api.py`, `test_api_actions.py`, `test_audit.py`, `test_grid.py`, `test_grid2.py` | Exercises application operations, grid retrieval, and database behavior. |
| Schema upgrade | `06_demo_tests/090_v1_to_v2_pre_upgrade.sql` and `091_v1_to_v2_post_upgrade.sql` | Inspects database state before and after a schema upgrade. |

The pytest suite contains 114 collected tests across 104 test functions. Unit tests use a fake database, while integration tests exercise a MySQL database. The project also includes 21 functional and demonstration scripts under `06_demo_tests/`, covering transaction behavior, workflow lifecycle operations, metadata enforcement, audit history, and recovery scenarios.

Together, these verification mechanisms address transaction atomicity, relational integrity, workflow-state enforcement, concurrent operations, historical preservation, and database deployment behavior.
## 10. Build and Deployment Design

The database is deployed through an automated process that retrieves a tagged repository release, validates its deployment manifest, connects to the target MySQL instance, executes database scripts in a controlled order, and records deployment metadata. The implementation is divided across three components: `build_database.sh`, the command-line wrapper; `build_database.py`, the build coordinator; and `deployment_engine.py`, which handles manifest processing, migration checksums, and execution decisions.

The deployment process supports fresh installations and controlled upgrades of existing databases. Fresh builds construct the database from the selected release, while authorized upgrades apply new migrations without intentionally recreating the existing database.

### 10.1 Release Resolution and Source Provenance

The build accepts four required inputs: repository owner, repository name, Git release tag, and target database name. The wrapper retrieves the requested release, checks out the exact tag, and resolves its commit SHA. Deployment therefore uses the checked-out release as its source of truth rather than an uncommitted local working tree.

Three version identifiers are used:

| Version identifier | Purpose |
| --- | --- |
| Git release tag | Identifies the repository release being deployed, such as v1.2.1. |
| Schema version | Identifies the logical database schema version, read from `database/schema_version.txt`. |
| Migration version | Identifies an individual database change recorded in SchemaMigration. |

These identifiers serve different purposes and do not have to match. A repository release may include documentation, tooling, or test changes without changing the database schema.

### 10.2 Manifest-Controlled Deployment Order

The authoritative deployment sequence is defined in `database/manifest.txt`. Before execution, the deployment engine verifies that the manifest exists, contains executable SQL entries, and references files present in the checked-out repository. Scripts execute in manifest order, preserving dependencies between database objects.

The manifest consists of an initial base build, followed by ordered schema-version blocks and a final validation stage.

| Manifest block | Purpose |
| --- | --- |
| Base build | Creates the initial database structure and versioning objects. |
| Schema version 1.2.0 | Applies schema, programmability, security, and seed changes. |
| Schema version 1.3.0 | Applies the next release's database changes. |
| Schema version 1.4.0 | Applies the next release's database changes. |
| Schema version 1.5.0 | Applies the next release's database changes. |
| Schema version 1.6.0 | Applies the next release's database changes. |
| Schema version 1.7.0 | Applies integrity guards and the expiration audit fix. |
| Validation | Executes the 12 scripts under `database/05_validation/`, numbered 010 through 120. |

Within each version block, schema, programmability, security, and seed scripts execute in the required order. New changes are introduced through subsequent migrations, while previously applied migration files remain unchanged to preserve checksum and deployment-history consistency.

### 10.3 Fresh-Build Mode

When the target database does not exist, the deployment engine performs a fresh build. It resolves the repository release, validates the manifest, creates the database, initializes versioning structures, and executes the scripts in manifest order.

```
Resolve Git tag and commit SHA
              |
              v
Validate deployment manifest
              |
              v
Create database and initialize versioning
              |
              v
Execute manifest scripts in order
              |
              v
Run 12 validation scripts
              |
              v
Record build and migration metadata
              |
              v
        BUILD SUCCEEDED
```

A build is successful only after all deployment scripts and validation checks complete. The system then writes the corresponding DatabaseBuild and SchemaMigration records. Failed executions are captured in the build log and do not produce a successful build record.

### 10.4 Existing-Database Upgrade Mode

An existing database is not automatically dropped or recreated. Upgrade mode must be explicitly authorized through the deployment configuration. When enabled, the engine preserves the database and evaluates tracked migrations against SchemaMigration.

The upgrade process follows these rules:

- Database creation and versioning initialization are skipped when the corresponding structures already exist.
- Previously applied migrations are checked against their recorded SHA-256 checksums.
- Migrations with matching checksums are skipped.
- Unrecorded migrations are eligible for execution.
- A checksum mismatch causes the build to fail before the modified migration executes.
- All validation scripts run after migration processing, even when no new migrations are applied.

Upgrade and recreation are separate operations. Upgrade mode advances an existing database, while recreation intentionally replaces it with a fresh installation.

### 10.5 Migration Execution and Checksums

For each tracked migration, the deployment engine checks whether it has already been recorded in SchemaMigration. Unrecorded migrations are eligible for execution. Previously recorded migrations undergo SHA-256 checksum verification.

```
       Migration encountered
                |
                v
       Already recorded?
          /         \
        No           Yes
        |             |
        v             v
   Execute script  Calculate checksum
                        |
                        v
                 Compare with stored
                     checksum
                   /       \
                Match     Mismatch
                  |           |
                  v           v
             Skip script  Fail build
```

Migration-history records are written after all deployment scripts and validation checks complete successfully, rather than after each individual script. Consequently, a failure partway through deployment can leave earlier database changes without corresponding migration-history records. Subsequent executions may encounter those scripts again, so migration scripts must support safe re-execution without creating duplicate objects or seed data.

Checksum verification protects previously applied migrations from modification. Any subsequent database change must be introduced through a new migration rather than by editing historical scripts.

### 10.6 Idempotent Deployment Behavior

The deployment process is idempotent with respect to schema migrations. When an unchanged release is deployed again, migrations already recorded with matching checksums are skipped. Validation still runs against the existing database.

The two metadata tables have distinct responsibilities:

| Table | Recorded information | Behavior on an unchanged successful rerun |
| --- | --- | --- |
| DatabaseBuild | Successful deployment executions. | A new record is added. |
| SchemaMigration | Successfully recorded schema migrations. | No new records are added if no migrations were applied. |

Thus, a repeated deployment creates a new build record without duplicating migration-history records or reapplying previously recorded schema changes.

### 10.7 Validation and Fail-Closed Behavior

After migration processing, the engine executes all 12 validation scripts in `database/05_validation/`. These checks cover database objects, data invariants, workflow behavior, metadata, security, paging, dashboard behavior, performance-related indexes, and audit history. Validation scripts are separate from versioned migrations and run on both fresh builds and upgrades.

The deployment process terminates when a required condition is invalid or unauthorized. Examples include:

- An unresolved release tag or invalid manifest.
- A missing SQL file.
- An unauthorized operation against an existing database.
- A SQL execution or validation failure.
- A checksum mismatch for a previously applied migration.

Partial execution is not treated as a successful deployment. Since migration history is recorded only after the complete sequence succeeds, migration scripts must support safe re-execution following a failure.

### 10.8 Deployment Configuration

Existing-database behavior is controlled through `ALLOW_DATABASE_RECREATE` and `ALLOW_DATABASE_UPGRADE`.

| Target database state | Configuration | Result |
| --- | --- | --- |
| Database does not exist | Neither flag required | Perform a fresh build. |
| Database exists | `ALLOW_DATABASE_RECREATE=YES` | Intentionally recreate the database. |
| Database exists | `ALLOW_DATABASE_UPGRADE=YES` | Preserve the database and execute migrations and validation. |
| Database exists | Neither flag enabled | Fail without modifying the existing database. |

The two permissions are independent: authorization to apply migrations does not grant permission to destroy and recreate an existing database.

### 10.9 Build Metadata and Traceability

Deployment activity is recorded through execution logs and database-resident metadata. Build logs capture the resolved Git tag and commit SHA, manifest processing, selected build mode, executed and skipped migrations, validation results, and final execution status.

DatabaseBuild records successful deployment executions and their associated metadata. Its timestamps represent the successful build-recording event. Failed executions are captured in the build log but do not produce successful build records.

SchemaMigration maintains the history of successfully applied migrations, including their versions, checksums, and relationships to build records. Together, these records establish traceability between repository releases, database schema versions, and individual database changes.

## 11. Database Versioning Test Design

The database versioning implementation is tested separately from the business workflow test suite. Testing focuses on deployment traceability, migration history, checksum integrity, existing-database behavior, relational constraints, and the handling of failed or unauthorized deployments.

The test cases define the expected behavior of the deployment engine and the SQL operations used to verify it. Each case specifies its objective, execution procedure, expected outcome, and verification method.

### 11.1 Test Cases

| Test ID | Test objective | Test procedure | Expected result | Verification |
| --- | --- | --- | --- | --- |
| TC-VER-01 | Successful build metadata | Perform a fresh build and query DatabaseBuild. | A successful record contains the schema version, release tag, commit SHA, MySQL version, and COMPLETED status. | Build log and metadata query. |
| TC-VER-02 | Migration history | Complete a fresh build and query SchemaMigration. | Each successfully recorded migration has its version, name, script, checksum, application time, and associated build ID. | Migration-history query. |
| TC-VER-03 | Migration-to-build relationship | Join SchemaMigration with DatabaseBuild using BuildID. | Every migration references a valid build record; no orphan records exist. | Join and orphan-count queries. |
| TC-VER-04 | Migration version uniqueness | Attempt to insert a duplicate VersionNumber. | The unique constraint rejects the duplicate. | SQL error and before/after query. |
| TC-VER-05 | Migration script uniqueness | Attempt to insert a duplicate ScriptName. | The unique constraint rejects the duplicate. | SQL error and migration query. |
| TC-VER-06 | Build foreign-key integrity | Insert a migration referencing a nonexistent BuildID. | The foreign-key constraint rejects the insert. | SQL error and row-count query. |
| TC-VER-07 | Checksum correctness | Calculate an applied migration's SHA-256 checksum and compare it with the stored value. | The calculated and stored checksums match exactly. | `sha256sum` and SQL output. |
| TC-VER-08 | Repeated deployment | Deploy the same unchanged release twice with upgrade mode enabled. | The existing database is preserved, applied migrations are skipped, validation runs, and the second build succeeds. | Both build logs. |
| TC-VER-09 | Migration-history idempotency | Compare the SchemaMigration row count before and after an unchanged rerun. | The migration-history count remains unchanged. | Before/after count queries. |
| TC-VER-10 | Build execution history | Deploy the same release successfully twice and query DatabaseBuild. | Each successful deployment has a separate build record. | Ordered build query. |
| TC-VER-11 | Database creation during upgrade | Upgrade an existing versioned database. | `00_create_database.sql` is skipped and the existing database is preserved. | Upgrade build log. |
| TC-VER-12 | Versioning bootstrap during upgrade | Upgrade a database that already contains DatabaseBuild and SchemaMigration. | `005_versioning_tables.sql` is not re-executed. | Upgrade build log. |
| TC-VER-13 | Validation after skipped migrations | Rerun a release whose migrations have already been applied. | All tracked migrations are skipped, but all 12 validation scripts execute. | Build log and validation output. |
| TC-VER-14 | Historical migration modification | Modify an already-applied migration in a controlled test release and rerun deployment. | The checksum mismatch is detected and the modified migration is not executed. | Build error and checksum comparison. |
| TC-VER-15 | Existing-database protection | Run the build against an existing database with both authorization flags disabled. | The build fails without dropping or modifying the existing database. | Build log and before/after database queries. |

### 11.2 Build and Migration Metadata Verification

Successful build metadata is inspected through DatabaseBuild:

```sql
SELECT
    BuildID,
    SchemaVersion,
    ReleaseTag,
    CommitSHA,
    BuildStatus,
    BuildStartedDateTime,
    BuildCompletedDateTime,
    MySQLVersion
FROM DatabaseBuild
ORDER BY BuildID;
```

The query verifies release provenance, database version, build status, and the MySQL version associated with each successful deployment.

The current implementation inserts DatabaseBuild after deployment and validation complete. Both timestamp fields are set to CURRENT_TIMESTAMP at insertion, so they represent the successful build-recording event rather than the actual start and completion times. Failed executions are captured in the build log and do not produce successful build records.

Migration history is inspected separately:

```sql
SELECT
    MigrationID,
    VersionNumber,
    MigrationName,
    ScriptName,
    ScriptChecksum,
    AppliedDateTime,
    BuildID
FROM SchemaMigration
ORDER BY MigrationID;
```

DatabaseBuild records successful deployment executions, whereas SchemaMigration records successfully applied schema changes. This distinction allows a repeated deployment to create a new build record without adding migration records when no new migrations are applied.

### 11.3 Checksum Verification

The deployment engine uses SHA-256 checksums to verify that previously applied migration files have not been modified. The checksum of a local migration file can be calculated in WSL or Ubuntu:

```bash
sha256sum database/01_schema/010_reference_tables.sql
```

The corresponding database value can be retrieved with:

```sql
SELECT
    ScriptName,
    ScriptChecksum
FROM SchemaMigration
WHERE ScriptName =
    'database/01_schema/010_reference_tables.sql';
```

An exact match confirms that the current file contents correspond to the migration recorded in the database. If the checksums differ, the engine rejects the modified historical migration before execution. Subsequent schema changes must be introduced through new migration files rather than modifying previously applied scripts.

### 11.4 Repeated Deployment and Failure Handling

An unchanged release can be deployed again against an existing database with upgrade mode enabled. The engine compares tracked migrations against SchemaMigration, skips previously applied migrations with matching checksums, and executes the validation suite.

Migration history is recorded after the complete deployment and validation sequence succeeds, rather than after each individual script. Consequently, a failure partway through deployment may leave database changes without corresponding migration-history records. A subsequent execution may encounter those scripts again.

Migration scripts must therefore support safe re-execution. Operations such as `IF NOT EXISTS` and `WHERE NOT EXISTS` help prevent duplicate database objects and seed records. Migration-history tracking does not automatically roll back every schema change made before a failed deployment.

### 11.5 Acceptance Criteria

The versioning implementation satisfies its design requirements when the test cases establish that:

- Successful builds are traceable to a schema version, Git release tag, commit SHA, and MySQL version.
- Applied migrations are recorded with their script names, versions, and SHA-256 checksums.
- Migration versions and script names are unique, and migration records reference valid build records.
- Unchanged releases can be redeployed without reapplying recorded migrations or duplicating migration-history records.
- Each successful deployment execution receives its own DatabaseBuild record.
- Existing databases are preserved during authorized upgrades and protected when neither upgrade nor recreation is authorized.
- All 12 validation scripts execute after migration processing, including when no new migrations are required.
- Modified historical migrations are detected and rejected before execution.

These criteria provide the basis for evaluating deployment correctness, migration integrity, and the preservation of existing database state.

## 12. Database Upgrade Demonstration

### 12.1 Historical Schema Upgrade: 1.1.0 to 1.2.0

The database versioning system supports upgrading an existing database between schema versions while preserving its existing business records. The historical 1.1.0-to-1.2.0 upgrade illustrates this process using repository releases v1.1.1-demo and v1.2.1.

The upgrade begins with a database created from the baseline release, which identifies its schema version as 1.1.0. The subsequent release identifies schema version 1.2.0 and contains additional migrations. Rather than creating a replacement database, the deployment engine evaluates the existing migration history, verifies previously applied migrations, and executes the new migrations against the existing database.

The demonstration uses two SQL scripts to inspect the database before and after the upgrade:

| Script | Purpose |
| --- | --- |
| `090_v1_to_v2_pre_upgrade.sql` | Captures baseline build metadata and representative business-table row counts. |
| `091_v1_to_v2_post_upgrade.sql` | Captures post-upgrade build and migration metadata, object-version stamps, and business-table row counts. |

The upgrade sequence is:

1. Create the baseline database using v1.1.1-demo.
2. Capture its initial build metadata and business-table row counts.
3. Deploy v1.2.1 against the same database with `ALLOW_DATABASE_UPGRADE=YES`.
4. Inspect the resulting migration history, database object versions, and business-table counts.

This sequence illustrates the distinction between a fresh build and an upgrade: the existing database is retained while the deployment engine applies the changes associated with the newer schema version.

### 12.2 Schema Changes Introduced in Version 1.2.0

The 1.2.0 upgrade introduces two migrations related to database object versioning:

| Migration | Script | Purpose |
| --- | --- | --- |
| 014 | `database/01_schema/050_database_object_version.sql` | Creates the DatabaseObjectVersion metadata table. |
| 015 | `database/02_programability/050_object_version_stamps.sql` | Establishes initial version stamps for programmable database objects. |

Together, these changes introduce a mechanism for tracking the versions of database objects independently of the overall schema version. The DatabaseObjectVersion table provides the metadata structure, while the object-stamping script initializes version information for the relevant programmable objects.

The post-upgrade inspection focuses on three areas: the presence of the new metadata table, the availability of version stamps for programmable objects, and the preservation of existing business records.

### 12.3 Upgrade Verification and Data Preservation

Upgrade verification examines both the structural changes introduced by migrations and the continued integrity of existing data. The pre-upgrade and post-upgrade inspection scripts provide a consistent basis for comparing database metadata and representative business-table counts.

The business entities included in the comparison are:

| Entity | Verification purpose |
| --- | --- |
| Document | Confirms existing document records remain available. |
| DocumentVersion | Checks preservation of document-version records. |
| Workflow | Checks preservation of workflow records. |
| WorkflowParticipant | Verifies existing workflow participation records. |
| ApprovalDecision | Checks preservation of approval decisions. |
| Signature | Verifies existing signature records. |
| AuditLog | Checks preservation of audit events. |

The comparison evaluates whether the upgrade preserves the original business records while introducing the new database structures. Migration metadata and object-version stamps provide additional evidence that the intended schema changes are represented in the upgraded database.

The upgrade process is also subject to the deployment engine's standard validation sequence. This connects the version-specific upgrade checks with the broader database validation framework, ensuring that schema changes are evaluated alongside data integrity, workflow behavior, security, and other database requirements.


CREATE DATABASE IF NOT EXISTS document_portal_etl;

USE document_portal_etl;


-- ============================================================
-- One row per ETL execution.
-- ============================================================

CREATE TABLE IF NOT EXISTS ETLRun (
    RunID BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,

    StartDateTime DATETIME NOT NULL,
    EndDateTime DATETIME NULL,

    PreviousWatermark BIGINT UNSIGNED NOT NULL DEFAULT 0,
    NewWatermark BIGINT UNSIGNED NULL,

    RowsRead INT UNSIGNED NOT NULL DEFAULT 0,
    RowsLoaded INT UNSIGNED NOT NULL DEFAULT 0,
    RowsRejected INT UNSIGNED NOT NULL DEFAULT 0,

    RunStatus VARCHAR(20) NOT NULL,

    ErrorMessage TEXT NULL,

    CONSTRAINT chk_ETLRun_Status
        CHECK (RunStatus IN ('RUNNING', 'SUCCEEDED', 'FAILED'))
);


-- ============================================================
-- Records rejected during transformation.
-- Never silently throw data away.
-- ============================================================

CREATE TABLE IF NOT EXISTS ETLReject (
    RejectID BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,

    RunID BIGINT UNSIGNED NOT NULL,

    SourceTable VARCHAR(100) NOT NULL,
    SourceRecordID BIGINT UNSIGNED NULL,

    RejectReason VARCHAR(500) NOT NULL,
    SourcePayload JSON NULL,

    RejectedDateTime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_ETLReject_Run
        FOREIGN KEY (RunID)
        REFERENCES ETLRun(RunID)
);


-- ============================================================
-- Stable warehouse surrogate-key assignment.
--
-- One generic mapping table is enough for our small warehouse.
-- ============================================================

CREATE TABLE IF NOT EXISTS ETLDimensionKey (
    SurrogateKey BIGINT AUTO_INCREMENT PRIMARY KEY,

    DimensionName VARCHAR(100) NOT NULL,
    SourceNaturalKey VARCHAR(255) NOT NULL,

    CreatedDateTime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT uq_ETLDimensionKey
        UNIQUE (DimensionName, SourceNaturalKey)
);


-- ============================================================
-- Helps identify source AuditLog rows successfully processed.
--
-- SourceAuditLogID remains unique across ETL runs.
-- ============================================================

CREATE TABLE IF NOT EXISTS ETLLoadedAudit (
    SourceAuditLogID BIGINT UNSIGNED PRIMARY KEY,
    FirstRunID BIGINT UNSIGNED NOT NULL,
    LoadedDateTime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT fk_ETLLoadedAudit_Run
        FOREIGN KEY (FirstRunID)
        REFERENCES ETLRun(RunID)
);


CREATE INDEX idx_ETLRun_Status_Start
    ON ETLRun (RunStatus, StartDateTime);

CREATE INDEX idx_ETLReject_Run
    ON ETLReject (RunID);
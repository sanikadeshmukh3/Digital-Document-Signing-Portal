from __future__ import annotations

import json
import os
from datetime import date, datetime, timedelta
from pathlib import Path

import duckdb
import mysql.connector
import pandas as pd
from dotenv import load_dotenv


# ============================================================
# Configuration
# ============================================================

WAREHOUSE_ROOT = Path(__file__).resolve().parents[1]
PROJECT_ROOT = WAREHOUSE_ROOT.parent

load_dotenv(WAREHOUSE_ROOT / ".env")

ODS_HOST = os.getenv("ODS_DB_HOST", "127.0.0.1")
ODS_PORT = int(os.getenv("ODS_DB_PORT", "3306"))
ODS_USER = os.getenv("ODS_DB_USER", "root")
ODS_PASSWORD = os.getenv("ODS_DB_PASSWORD", "")
ODS_DB = os.getenv("ODS_DB_NAME", "document_portal_upgrade_demo")

WAREHOUSE_HOST = os.getenv("WAREHOUSE_DB_HOST", "127.0.0.1")
WAREHOUSE_PORT = int(os.getenv("WAREHOUSE_DB_PORT", "3306"))
WAREHOUSE_USER = os.getenv("WAREHOUSE_DB_USER")
WAREHOUSE_PASSWORD = os.getenv("WAREHOUSE_DB_PASSWORD")

ETL_DB = os.getenv("ETL_DB_NAME", "document_portal_etl")
REPORTING_DB = os.getenv(
    "REPORTING_DB_NAME",
    "document_portal_reporting",
)

OVERLAP = int(os.getenv("ETL_OVERLAP_ROWS", "500"))

DATA_DIR = PROJECT_ROOT / os.getenv(
    "WAREHOUSE_DATA_DIR",
    "warehouse/data",
)

DUCKDB_PATH = DATA_DIR / "warehouse.duckdb"


# ============================================================
# MySQL Helpers
# ============================================================

def mysql_connection(database: str):
    return mysql.connector.connect(
        host=ODS_HOST,
        port=ODS_PORT,
        user=ODS_USER,
        password=ODS_PASSWORD,
        database=database,
    )

def ods_connection():
    return mysql.connector.connect(
        host=ODS_HOST,
        port=ODS_PORT,
        user=ODS_USER,
        password=ODS_PASSWORD,
        database=ODS_DB,
    )


def warehouse_mysql_connection(database: str):
    return mysql.connector.connect(
        host=WAREHOUSE_HOST,
        port=WAREHOUSE_PORT,
        user=WAREHOUSE_USER,
        password=WAREHOUSE_PASSWORD,
        database=database,
    )

def query_df(connection, sql: str, params=None) -> pd.DataFrame:
    cursor = connection.cursor(dictionary=True)

    try:
        cursor.execute(sql, params or [])
        rows = cursor.fetchall()
        return pd.DataFrame(rows)
    finally:
        cursor.close()

def json_safe_value(value):
    """Convert pandas / datetime values into valid JSON values."""

    if pd.isna(value):
        return None

    if isinstance(value, (datetime, date)):
        return value.isoformat()

    # Convert numpy scalar types to native Python values.
    if hasattr(value, "item"):
        try:
            return value.item()
        except (ValueError, AttributeError):
            pass

    return value


def json_safe_record(record) -> str:
    """Serialize a pandas row/dict as standards-compliant JSON."""

    if hasattr(record, "to_dict"):
        record = record.to_dict()

    cleaned = {
        key: json_safe_value(value)
        for key, value in record.items()
    }

    return json.dumps(
        cleaned,
        allow_nan=False,
    )


# ============================================================
# Surrogate Keys
# ============================================================

def get_surrogate_key(
    etl_connection,
    dimension_name: str,
    source_key,
) -> int:

    source_key = str(source_key)

    cursor = etl_connection.cursor()

    try:
        cursor.execute(
            """
            INSERT INTO ETLDimensionKey (
                DimensionName,
                SourceNaturalKey
            )
            VALUES (%s, %s)
            ON DUPLICATE KEY UPDATE
                SurrogateKey = LAST_INSERT_ID(SurrogateKey)
            """,
            [dimension_name, source_key],
        )

        key = cursor.lastrowid

        if not key:
            cursor.execute(
                """
                SELECT SurrogateKey
                FROM ETLDimensionKey
                WHERE DimensionName = %s
                  AND SourceNaturalKey = %s
                """,
                [dimension_name, source_key],
            )

            key = cursor.fetchone()[0]

        return int(key)

    finally:
        cursor.close()


# ============================================================
# Parquet Helpers
# ============================================================

def write_parquet(
    duck,
    dataframe: pd.DataFrame,
    path: Path,
):
    path.parent.mkdir(parents=True, exist_ok=True)

    duck.register("etl_frame", dataframe)

    escaped_path = str(path).replace("'", "''")

    duck.execute(
        f"""
        COPY etl_frame
        TO '{escaped_path}'
        (
            FORMAT PARQUET,
            COMPRESSION ZSTD
        )
        """
    )

    duck.unregister("etl_frame")


# ============================================================
# Dimensions
# ============================================================

def build_dim_user(ods, etl) -> pd.DataFrame:

    source = query_df(
        ods,
        """
        SELECT
            UserID,
            CONCAT(FirstName, ' ', LastName) AS FullName,
            COALESCE(OrganizationalAffiliation, 'Unassigned')
                AS Organization
        FROM `User`
        ORDER BY UserID
        """,
    )

    rows = [{
        "UserKey": -1,
        "UserID": None,
        "FullName": "Unknown",
        "Organization": "Unknown",
    }]

    for _, row in source.iterrows():

        key = get_surrogate_key(
            etl,
            "dim_user",
            row["UserID"],
        )

        rows.append({
            "UserKey": key,
            "UserID": int(row["UserID"]),
            "FullName": row["FullName"],
            "Organization": row["Organization"],
        })

    return pd.DataFrame(rows)


def build_dim_document(ods, etl) -> pd.DataFrame:

    source = query_df(
        ods,
        """
        SELECT
            d.DocumentID,
            d.Title,
            COALESCE(classification.DisplayName, 'Unknown')
                AS Classification
        FROM Document d
        LEFT JOIN ReferenceData classification
            ON classification.ReferenceDataID =
               d.ClassificationID
        ORDER BY d.DocumentID
        """,
    )

    rows = [{
        "DocumentKey": -1,
        "DocumentID": None,
        "Title": "Unknown",
        "Classification": "Unknown",
    }]

    for _, row in source.iterrows():

        key = get_surrogate_key(
            etl,
            "dim_document",
            row["DocumentID"],
        )

        rows.append({
            "DocumentKey": key,
            "DocumentID": int(row["DocumentID"]),
            "Title": row["Title"],
            "Classification": row["Classification"],
        })

    return pd.DataFrame(rows)


def build_reference_dimension(
    ods,
    etl,
    domain_name: str,
    dimension_name: str,
    key_column: str,
) -> pd.DataFrame:

    source = query_df(
        ods,
        """
        SELECT
            ReferenceDataID,
            Code,
            DisplayName
        FROM ReferenceData
        WHERE DomainName = %s
        ORDER BY DisplayOrder, ReferenceDataID
        """,
        [domain_name],
    )

    rows = [{
        key_column: -1,
        "ReferenceDataID": None,
        "Code": "UNKNOWN",
        "DisplayName": "Unknown",
    }]

    for _, row in source.iterrows():

        key = get_surrogate_key(
            etl,
            dimension_name,
            row["ReferenceDataID"],
        )

        rows.append({
            key_column: key,
            "ReferenceDataID":
                int(row["ReferenceDataID"]),
            "Code": row["Code"],
            "DisplayName": row["DisplayName"],
        })

    return pd.DataFrame(rows)


def build_dim_event_type(ods, etl) -> pd.DataFrame:

    source = query_df(
        ods,
        """
        SELECT DISTINCT EventType
        FROM AuditLog
        WHERE EventType IS NOT NULL
        ORDER BY EventType
        """,
    )

    rows = [{
        "EventTypeKey": -1,
        "EventType": "UNKNOWN",
    }]

    for _, row in source.iterrows():

        event_type = row["EventType"]

        key = get_surrogate_key(
            etl,
            "dim_event_type",
            event_type,
        )

        rows.append({
            "EventTypeKey": key,
            "EventType": event_type,
        })

    return pd.DataFrame(rows)


def build_dim_date(ods) -> pd.DataFrame:

    source = query_df(
        ods,
        """
        SELECT MIN(d) AS MinDate, MAX(d) AS MaxDate
        FROM (
            SELECT DATE(StartDateTime) AS d
            FROM Workflow
            WHERE StartDateTime IS NOT NULL

            UNION ALL

            SELECT DATE(CompletionDateTime)
            FROM Workflow
            WHERE CompletionDateTime IS NOT NULL

            UNION ALL

            SELECT DATE(EventDateTime)
            FROM AuditLog
            WHERE EventDateTime IS NOT NULL
        ) dates
        """,
    )

    if source.empty or source.iloc[0]["MinDate"] is None:
        min_date = date.today()
        max_date = date.today()
    else:
        min_date = source.iloc[0]["MinDate"]
        max_date = max(
            source.iloc[0]["MaxDate"],
            date.today(),
        )

    rows = [{
        "DateKey": -1,
        "CalendarDate": None,
        "Year": None,
        "Quarter": None,
        "Month": None,
        "MonthName": "Unknown",
        "DayOfMonth": None,
        "DayOfWeek": "Unknown",
    }]

    current = min_date

    while current <= max_date:

        rows.append({
            "DateKey":
                int(current.strftime("%Y%m%d")),
            "CalendarDate": current,
            "Year": current.year,
            "Quarter":
                ((current.month - 1) // 3) + 1,
            "Month": current.month,
            "MonthName":
                current.strftime("%B"),
            "DayOfMonth": current.day,
            "DayOfWeek":
                current.strftime("%A"),
        })

        current += timedelta(days=1)

    return pd.DataFrame(rows)


# ============================================================
# Dimension Lookups
# ============================================================

def mapping(df, source_column, key_column):
    return {
        row[source_column]: int(row[key_column])
        for _, row in df.iterrows()
        if pd.notna(row[source_column])
    }


# ============================================================
# Incremental Event Extraction
# ============================================================

def get_previous_watermark(etl) -> int:

    df = query_df(
        etl,
        """
        SELECT COALESCE(MAX(NewWatermark), 0) AS Watermark
        FROM ETLRun
        WHERE RunStatus = 'SUCCEEDED'
        """,
    )

    return int(df.iloc[0]["Watermark"] or 0)


def get_current_watermark(ods) -> int:

    df = query_df(
        ods,
        """
        SELECT COALESCE(MAX(AuditLogID), 0) AS Watermark
        FROM AuditLog
        """,
    )

    return int(df.iloc[0]["Watermark"] or 0)


def extract_events(
    ods,
    lower_watermark: int,
    upper_watermark: int,
) -> pd.DataFrame:

    return query_df(
        ods,
        """
        SELECT
            a.AuditLogID,
            a.ActorUserID,
            a.EventDateTime,
            a.EventType,
            a.AffectedRecordType,
            a.AffectedRecordID,

            CASE
                WHEN a.AffectedRecordType = 'Workflow'
                    THEN a.AffectedRecordID

                WHEN a.AffectedRecordType =
                     'WorkflowParticipant'
                    THEN ws_participant.WorkflowID

                WHEN a.AffectedRecordType =
                     'ApprovalDecision'
                    THEN ws_approval.WorkflowID

                WHEN a.AffectedRecordType =
                     'Signature'
                    THEN ws_signature.WorkflowID

                ELSE NULL
            END AS WorkflowID

        FROM AuditLog a

        LEFT JOIN WorkflowParticipant wp_direct
            ON a.AffectedRecordType =
               'WorkflowParticipant'
           AND wp_direct.WorkflowParticipantID =
               a.AffectedRecordID

        LEFT JOIN WorkflowStep ws_participant
            ON ws_participant.WorkflowStepID =
               wp_direct.WorkflowStepID


        LEFT JOIN ApprovalDecision approval
            ON a.AffectedRecordType =
               'ApprovalDecision'
           AND approval.ApprovalID =
               a.AffectedRecordID

        LEFT JOIN WorkflowParticipant wp_approval
            ON wp_approval.WorkflowParticipantID =
               approval.WorkflowParticipantID

        LEFT JOIN WorkflowStep ws_approval
            ON ws_approval.WorkflowStepID =
               wp_approval.WorkflowStepID


        LEFT JOIN Signature signature_record
            ON a.AffectedRecordType =
               'Signature'
           AND signature_record.SignatureID =
               a.AffectedRecordID

        LEFT JOIN WorkflowParticipant wp_signature
            ON wp_signature.WorkflowParticipantID =
               signature_record.WorkflowParticipantID

        LEFT JOIN WorkflowStep ws_signature
            ON ws_signature.WorkflowStepID =
               wp_signature.WorkflowStepID

        WHERE a.AuditLogID > %s
          AND a.AuditLogID <= %s

          AND a.AffectedRecordType IN (
              'Workflow',
              'WorkflowParticipant',
              'ApprovalDecision',
              'Signature'
          )

        ORDER BY a.AuditLogID
        """,
        [lower_watermark, upper_watermark],
    )


# ============================================================
# Event Fact
# ============================================================

def build_fact_workflow_event(
    ods,
    events,
    run_id,
    user_map,
    document_map,
    purpose_map,
    event_type_map,
):

    loaded_rows = []
    rejects = []

    for _, event in events.iterrows():

        workflow_id = event["WorkflowID"]

        if pd.isna(workflow_id):

            rejects.append({
                "SourceTable": "AuditLog",
                "SourceRecordID":
                    int(event["AuditLogID"]),
                "RejectReason":
                    "Could not resolve AuditLog row "
                    "to a WorkflowID.",
                "SourcePayload":
                    json_safe_record(event),
            })

            continue

        workflow_id = int(workflow_id)

        wf = query_df(
            ods,
            """
            SELECT
                w.WorkflowID,
                w.DocumentID,
                w.WorkflowPurposeTypeID
            FROM Workflow w
            WHERE w.WorkflowID = %s
            """,
            [workflow_id],
        )

        if wf.empty:

            rejects.append({
                "SourceTable": "AuditLog",
                "SourceRecordID":
                    int(event["AuditLogID"]),
                "RejectReason":
                    f"Workflow {workflow_id} "
                    "does not exist.",
                "SourcePayload":
                    json_safe_record(event),
            })

            continue

        wf = wf.iloc[0]

        document_id = int(wf["DocumentID"])

        purpose_id = (
            int(wf["WorkflowPurposeTypeID"])
            if pd.notna(wf["WorkflowPurposeTypeID"])
            else None
        )

        event_time = event["EventDateTime"]

        loaded_rows.append({
            "EventKey":
                int(event["AuditLogID"]),
            "SourceAuditLogID":
                int(event["AuditLogID"]),
            "WorkflowID":
                workflow_id,
            "DateKey":
                int(event_time.strftime("%Y%m%d")),
            "UserKey":
                user_map.get(
                    int(event["ActorUserID"])
                    if pd.notna(
                        event["ActorUserID"])
                    else None,
                    -1,
                ),
            "DocumentKey":
                document_map.get(
                    document_id,
                    -1,
                ),
            "PurposeKey":
                purpose_map.get(
                    purpose_id,
                    -1,
                ),
            "EventTypeKey":
                event_type_map.get(
                    event["EventType"],
                    -1,
                ),
            "EventDateTime":
                event_time,
            "EventCount": 1,
            "LoadRunID": run_id,
        })

    return (
        pd.DataFrame(loaded_rows),
        rejects,
    )


# ============================================================
# Workflow Fact
# ============================================================

def build_fact_workflow(
    ods,
    workflow_ids,
    run_id,
    user_map,
    document_map,
    purpose_map,
    status_map,
):

    if not workflow_ids:
        return pd.DataFrame()

    placeholders = ",".join(
        ["%s"] * len(workflow_ids)
    )

    sql = f"""
        SELECT
            w.WorkflowID,
            w.DocumentID,
            w.WorkflowPurposeTypeID,
            w.WorkflowStatusID,

            w.StartDateTime,
            w.CompletionDateTime,
            w.ExpirationDateTime,

            d.OwnerUserID,

            status.Code AS StatusCode,

            (
                SELECT COUNT(*)
                FROM WorkflowStep ws
                JOIN WorkflowParticipant wp
                  ON wp.WorkflowStepID =
                     ws.WorkflowStepID
                WHERE ws.WorkflowID =
                      w.WorkflowID
            ) AS ParticipantCount

        FROM Workflow w

        JOIN Document d
          ON d.DocumentID = w.DocumentID

        JOIN ReferenceData status
          ON status.ReferenceDataID =
             w.WorkflowStatusID

        WHERE w.WorkflowID IN ({placeholders})
    """

    source = query_df(
        ods,
        sql,
        list(workflow_ids),
    )

    rows = []

    now = datetime.now()

    for _, wf in source.iterrows():

        start = wf["StartDateTime"]
        completion = wf["CompletionDateTime"]
        expiration = wf["ExpirationDateTime"]

        hours = None

        if (
            pd.notna(start)
            and pd.notna(completion)
        ):
            hours = (
                completion - start
            ).total_seconds() / 3600.0

        status_code = wf["StatusCode"]

        is_overdue = (
            status_code == "ACTIVE"
            and pd.notna(expiration)
            and expiration < now
        )

        rows.append({
            "WorkflowID":
                int(wf["WorkflowID"]),

            "StartDateKey":
                int(start.strftime("%Y%m%d"))
                if pd.notna(start)
                else -1,

            "CompletionDateKey":
                int(completion.strftime("%Y%m%d"))
                if pd.notna(completion)
                else -1,

            "OwnerUserKey":
                user_map.get(
                    int(wf["OwnerUserID"])
                    if pd.notna(
                        wf["OwnerUserID"])
                    else None,
                    -1,
                ),

            "DocumentKey":
                document_map.get(
                    int(wf["DocumentID"]),
                    -1,
                ),

            "PurposeKey":
                purpose_map.get(
                    int(
                        wf[
                            "WorkflowPurposeTypeID"
                        ]
                    )
                    if pd.notna(
                        wf[
                            "WorkflowPurposeTypeID"
                        ]
                    )
                    else None,
                    -1,
                ),

            "StatusKey":
                status_map.get(
                    int(wf["WorkflowStatusID"]),
                    -1,
                ),

            "IsCompleted":
                1 if status_code ==
                "COMPLETED" else 0,

            "IsRejected":
                1 if status_code ==
                "REJECTED" else 0,

            "IsCancelled":
                1 if status_code ==
                "CANCELLED" else 0,

            "IsExpired":
                1 if status_code ==
                "EXPIRED" else 0,

            "IsOverdue":
                1 if is_overdue else 0,

            "HoursToComplete":
                hours,

            "ParticipantCount":
                int(wf["ParticipantCount"]),

            "LoadRunID":
                run_id,

            "WarehouseLoadDateTime":
                now,
        })

    return pd.DataFrame(rows)


# ============================================================
# DuckDB Views
# ============================================================

def refresh_duckdb_views(duck):

    data = str(DATA_DIR).replace(
        "\\",
        "/",
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW dim_date AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_date.parquet'
        )
        """
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW dim_user AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_user.parquet'
        )
        """
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW dim_document AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_document.parquet'
        )
        """
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW
        dim_workflow_purpose AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_workflow_purpose.parquet'
        )
        """
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW
        dim_workflow_status AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_workflow_status.parquet'
        )
        """
    )

    duck.execute(
        f"""
        CREATE OR REPLACE VIEW
        dim_event_type AS
        SELECT *
        FROM read_parquet(
            '{data}/dim_event_type.parquet'
        )
        """
    )

    workflow_files = list(
        (DATA_DIR / "fact_workflow")
        .glob("run_*.parquet")
    )

    if workflow_files:

        duck.execute(
            f"""
            CREATE OR REPLACE VIEW
            fact_workflow_versions AS
            SELECT *
            FROM read_parquet(
                '{data}/fact_workflow/run_*.parquet'
            )
            """
        )

        duck.execute(
            """
            CREATE OR REPLACE VIEW
            fact_workflow AS

            SELECT * EXCLUDE (rn)

            FROM (
                SELECT
                    *,
                    ROW_NUMBER() OVER (
                        PARTITION BY WorkflowID
                        ORDER BY LoadRunID DESC
                    ) AS rn
                FROM fact_workflow_versions
            )

            WHERE rn = 1
            """
        )

    event_files = list(
        (DATA_DIR / "fact_workflow_event")
        .glob("year=*/month=*/*.parquet")
    )

    if event_files:

        duck.execute(
            f"""
            CREATE OR REPLACE VIEW
            fact_workflow_event_versions AS
            SELECT *
            FROM read_parquet(
                '{data}/fact_workflow_event/'
                'year=*/month=*/*.parquet',
                hive_partitioning = true
            )
            """
        )

        # Protect reporting from duplicate physical
        # rows if a load is retried after a partial
        # cross-system failure.
        duck.execute(
            """
            CREATE OR REPLACE VIEW
            fact_workflow_event AS

            SELECT * EXCLUDE (rn)

            FROM (
                SELECT
                    *,
                    ROW_NUMBER() OVER (
                        PARTITION BY
                            SourceAuditLogID
                        ORDER BY LoadRunID DESC
                    ) AS rn
                FROM fact_workflow_event_versions
            )

            WHERE rn = 1
            """
        )


# ============================================================
# Reporting Refresh
# ============================================================

def insert_dataframe(
    mysql_connection,
    table_name: str,
    dataframe: pd.DataFrame,
):

    if dataframe.empty:
        return

    columns = list(dataframe.columns)

    placeholders = ", ".join(
        ["%s"] * len(columns)
    )

    column_sql = ", ".join(
        f"`{c}`" for c in columns
    )

    sql = (
        f"INSERT INTO {table_name} "
        f"({column_sql}) "
        f"VALUES ({placeholders})"
    )

    values = [
        tuple(
            None if pd.isna(value)
            else value
            for value in row
        )
        for row in dataframe.itertuples(
            index=False,
            name=None,
        )
    ]

    cursor = mysql_connection.cursor()

    try:
        cursor.executemany(sql, values)
    finally:
        cursor.close()


def refresh_reporting(
    duck,
    reporting,
    data_as_of,
):

    quarterly = duck.execute(
        """
        SELECT
            d.Year AS ReportYear,
            d.Quarter AS ReportQuarter,
            u.Organization,
            p.DisplayName AS WorkflowPurpose,

            COUNT(*) AS WorkflowsStarted,

            SUM(f.IsCompleted)
                AS WorkflowsCompleted,

            SUM(f.IsRejected)
                AS WorkflowsRejected,

            SUM(f.IsCancelled)
                AS WorkflowsCancelled,

            SUM(f.IsExpired)
                AS WorkflowsExpired,

            CASE
                WHEN (
                    SUM(f.IsCompleted)
                    + SUM(f.IsRejected)
                    + SUM(f.IsCancelled)
                    + SUM(f.IsExpired)
                ) = 0
                THEN NULL

                ELSE
                    CAST(
                        SUM(f.IsCompleted)
                        AS DOUBLE
                    )
                    /
                    (
                        SUM(f.IsCompleted)
                        + SUM(f.IsRejected)
                        + SUM(f.IsCancelled)
                        + SUM(f.IsExpired)
                    )
            END AS CompletionRate,

            AVG(
                CASE
                    WHEN f.IsCompleted = 1
                    THEN f.HoursToComplete
                END
            ) AS AverageHoursToComplete,

            SUM(f.IsOverdue)
                AS OverdueWorkflowCount

        FROM fact_workflow f

        JOIN dim_date d
          ON d.DateKey =
             f.StartDateKey

        JOIN dim_user u
          ON u.UserKey =
             f.OwnerUserKey

        JOIN dim_workflow_purpose p
          ON p.PurposeKey =
             f.PurposeKey

        GROUP BY
            d.Year,
            d.Quarter,
            u.Organization,
            p.DisplayName

        ORDER BY
            d.Year,
            d.Quarter,
            u.Organization,
            p.DisplayName
        """
    ).df()

    quarterly["DataAsOf"] = data_as_of

    monthly_status = duck.execute(
        """
        SELECT
            d.Year AS ReportYear,
            d.Month AS ReportMonth,
            u.Organization,
            s.DisplayName AS WorkflowStatus,
            COUNT(*) AS WorkflowCount

        FROM fact_workflow f

        JOIN dim_date d
          ON d.DateKey =
             f.StartDateKey

        JOIN dim_user u
          ON u.UserKey =
             f.OwnerUserKey

        JOIN dim_workflow_status s
          ON s.StatusKey =
             f.StatusKey

        GROUP BY
            d.Year,
            d.Month,
            u.Organization,
            s.DisplayName

        ORDER BY
            d.Year,
            d.Month,
            u.Organization,
            s.DisplayName
        """
    ).df()

    monthly_status["DataAsOf"] = data_as_of

    # Event report only once events exist.
    try:
        monthly_events = duck.execute(
            """
            SELECT
                d.Year AS ReportYear,
                d.Month AS ReportMonth,
                u.Organization,
                e.EventType,
                SUM(f.EventCount)
                    AS EventCount

            FROM fact_workflow_event f

            JOIN dim_date d
              ON d.DateKey =
                 f.DateKey

            JOIN dim_user u
              ON u.UserKey =
                 f.UserKey

            JOIN dim_event_type e
              ON e.EventTypeKey =
                 f.EventTypeKey

            GROUP BY
                d.Year,
                d.Month,
                u.Organization,
                e.EventType

            ORDER BY
                d.Year,
                d.Month,
                u.Organization,
                e.EventType
            """
        ).df()

    except duckdb.CatalogException:
        monthly_events = pd.DataFrame(
            columns=[
                "ReportYear",
                "ReportMonth",
                "Organization",
                "EventType",
                "EventCount",
            ]
        )

    monthly_events["DataAsOf"] = data_as_of

    cursor = reporting.cursor()

    try:
        cursor.execute(
            "DELETE FROM "
            "rpt_quarterly_workflow_performance"
        )

        cursor.execute(
            "DELETE FROM "
            "rpt_monthly_workflow_status"
        )

        cursor.execute(
            "DELETE FROM "
            "rpt_monthly_event_volume"
        )

    finally:
        cursor.close()

    insert_dataframe(
        reporting,
        "rpt_quarterly_workflow_performance",
        quarterly,
    )

    insert_dataframe(
        reporting,
        "rpt_monthly_workflow_status",
        monthly_status,
    )

    insert_dataframe(
        reporting,
        "rpt_monthly_event_volume",
        monthly_events,
    )


# ============================================================
# Main ETL
# ============================================================

def main():

    DATA_DIR.mkdir(
        parents=True,
        exist_ok=True,
    )

    ods = ods_connection()
    etl = warehouse_mysql_connection(ETL_DB)
    reporting = warehouse_mysql_connection(REPORTING_DB)

    duck = duckdb.connect(
        str(DUCKDB_PATH)
    )

    run_id = None

    try:

        previous_watermark = (
            get_previous_watermark(etl)
        )

        current_watermark = (
            get_current_watermark(ods)
        )

        start = datetime.now()

        cursor = etl.cursor()

        cursor.execute(
            """
            INSERT INTO ETLRun (
                StartDateTime,
                PreviousWatermark,
                RunStatus
            )
            VALUES (%s, %s, 'RUNNING')
            """,
            [
                start,
                previous_watermark,
            ],
        )

        run_id = cursor.lastrowid

        cursor.close()
        etl.commit()

        print(
            f"ETL run {run_id} started "
            f"(watermark "
            f"{previous_watermark} -> "
            f"{current_watermark})"
        )

        # ------------------------------------
        # DIMENSIONS
        # ------------------------------------

        dim_user = build_dim_user(
            ods,
            etl,
        )

        dim_document = build_dim_document(
            ods,
            etl,
        )

        dim_purpose = (
            build_reference_dimension(
                ods,
                etl,
                "WORKFLOW_PURPOSE_TYPE",
                "dim_workflow_purpose",
                "PurposeKey",
            )
        )

        dim_status = (
            build_reference_dimension(
                ods,
                etl,
                "WORKFLOW_STATUS",
                "dim_workflow_status",
                "StatusKey",
            )
        )

        dim_event_type = (
            build_dim_event_type(
                ods,
                etl,
            )
        )

        dim_date = build_dim_date(ods)

        etl.commit()

        write_parquet(
            duck,
            dim_user,
            DATA_DIR /
            "dim_user.parquet",
        )

        write_parquet(
            duck,
            dim_document,
            DATA_DIR /
            "dim_document.parquet",
        )

        write_parquet(
            duck,
            dim_purpose,
            DATA_DIR /
            "dim_workflow_purpose.parquet",
        )

        write_parquet(
            duck,
            dim_status,
            DATA_DIR /
            "dim_workflow_status.parquet",
        )

        write_parquet(
            duck,
            dim_event_type,
            DATA_DIR /
            "dim_event_type.parquet",
        )

        write_parquet(
            duck,
            dim_date,
            DATA_DIR /
            "dim_date.parquet",
        )

        user_map = mapping(
            dim_user,
            "UserID",
            "UserKey",
        )

        document_map = mapping(
            dim_document,
            "DocumentID",
            "DocumentKey",
        )

        purpose_map = mapping(
            dim_purpose,
            "ReferenceDataID",
            "PurposeKey",
        )

        status_map = mapping(
            dim_status,
            "ReferenceDataID",
            "StatusKey",
        )

        event_type_map = mapping(
            dim_event_type,
            "EventType",
            "EventTypeKey",
        )

        # ------------------------------------
        # INCREMENTAL EVENTS
        # ------------------------------------

        lower_watermark = max(
            0,
            previous_watermark - OVERLAP,
        )

        events = extract_events(
            ods,
            lower_watermark,
            current_watermark,
        )

        # Remove source rows already known
        # to have loaded successfully.
        already_loaded = query_df(
            etl,
            """
            SELECT SourceAuditLogID
            FROM ETLLoadedAudit
            WHERE SourceAuditLogID > %s
              AND SourceAuditLogID <= %s
            """,
            [
                lower_watermark,
                current_watermark,
            ],
        )

        loaded_ids = set(
            already_loaded[
                "SourceAuditLogID"
            ].tolist()
            if not already_loaded.empty
            else []
        )

        new_events = events[
            ~events["AuditLogID"]
            .isin(loaded_ids)
        ].copy()

        fact_events, rejects = (
            build_fact_workflow_event(
                ods,
                new_events,
                run_id,
                user_map,
                document_map,
                purpose_map,
                event_type_map,
            )
        )

        # ------------------------------------
        # REJECTS
        # ------------------------------------

        reject_cursor = etl.cursor()

        for reject in rejects:

            reject_cursor.execute(
                """
                INSERT INTO ETLReject (
                    RunID,
                    SourceTable,
                    SourceRecordID,
                    RejectReason,
                    SourcePayload
                )
                VALUES (
                    %s, %s, %s, %s, %s
                )
                """,
                [
                    run_id,
                    reject["SourceTable"],
                    reject["SourceRecordID"],
                    reject["RejectReason"],
                    reject["SourcePayload"],
                ],
            )

        reject_cursor.close()

        # ------------------------------------
        # WRITE EVENT PARQUET
        # ------------------------------------

        if not fact_events.empty:

            fact_events["year"] = (
                fact_events[
                    "EventDateTime"
                ].dt.year
            )

            fact_events["month"] = (
                fact_events[
                    "EventDateTime"
                ].dt.month
            )

            for (
                year,
                month,
            ), group in fact_events.groupby(
                ["year", "month"]
            ):

                output = (
                    DATA_DIR
                    / "fact_workflow_event"
                    / f"year={year}"
                    / f"month={month:02d}"
                    / f"run_{run_id}.parquet"
                )

                write_parquet(
                    duck,
                    group.drop(
                        columns=[
                            "year",
                            "month",
                        ]
                    ),
                    output,
                )

            loaded_cursor = etl.cursor()

            for audit_id in (
                fact_events[
                    "SourceAuditLogID"
                ].tolist()
            ):

                loaded_cursor.execute(
                    """
                    INSERT IGNORE INTO
                        ETLLoadedAudit (
                            SourceAuditLogID,
                            FirstRunID
                        )
                    VALUES (%s, %s)
                    """,
                    [
                        int(audit_id),
                        run_id,
                    ],
                )

            loaded_cursor.close()

        # ------------------------------------
        # WORKFLOW SNAPSHOT FACT
        # ------------------------------------

        # First run = snapshot all workflows.
        if previous_watermark == 0:

            workflow_df = query_df(
                ods,
                """
                SELECT WorkflowID
                FROM Workflow
                """
            )

            workflow_ids = set(
                workflow_df[
                    "WorkflowID"
                ].tolist()
            )

        else:

            workflow_ids = set(
                int(x)
                for x in new_events[
                    "WorkflowID"
                ].dropna()
            )

            # Recalculate ACTIVE workflows
            # every intraday run because they can
            # become overdue without producing
            # another AuditLog record.
            active = query_df(
                ods,
                """
                SELECT w.WorkflowID

                FROM Workflow w

                JOIN ReferenceData s
                  ON s.ReferenceDataID =
                     w.WorkflowStatusID

                WHERE s.Code = 'ACTIVE'
                """
            )

            workflow_ids.update(
                active[
                    "WorkflowID"
                ].tolist()
            )

        fact_workflow = build_fact_workflow(
            ods,
            sorted(workflow_ids),
            run_id,
            user_map,
            document_map,
            purpose_map,
            status_map,
        )

        if not fact_workflow.empty:

            write_parquet(
                duck,
                fact_workflow,
                DATA_DIR
                / "fact_workflow"
                / f"run_{run_id}.parquet",
            )

        # ------------------------------------
        # ANALYTICAL VIEWS
        # ------------------------------------

        refresh_duckdb_views(duck)

        # ------------------------------------
        # REPORTING DB
        # ------------------------------------

        data_as_of = datetime.now()

        refresh_reporting(
            duck,
            reporting,
            data_as_of,
        )

        reporting.commit()

        # ------------------------------------
        # SUCCESS
        # ------------------------------------

        rows_read = len(new_events)
        rows_loaded = len(fact_events)
        rows_rejected = len(rejects)

        cursor = etl.cursor()

        cursor.execute(
            """
            UPDATE ETLRun
            SET
                EndDateTime = %s,
                NewWatermark = %s,
                RowsRead = %s,
                RowsLoaded = %s,
                RowsRejected = %s,
                RunStatus = 'SUCCEEDED'
            WHERE RunID = %s
            """,
            [
                datetime.now(),
                current_watermark,
                rows_read,
                rows_loaded,
                rows_rejected,
                run_id,
            ],
        )

        cursor.close()

        etl.commit()

        print(
            f"ETL run {run_id} succeeded."
        )

        print(
            f"Rows read={rows_read}, "
            f"loaded={rows_loaded}, "
            f"rejected={rows_rejected}"
        )

        print(
            f"New watermark="
            f"{current_watermark}"
        )

    except Exception as exc:

        etl.rollback()
        reporting.rollback()

        if run_id is not None:

            cursor = etl.cursor()

            cursor.execute(
                """
                UPDATE ETLRun
                SET
                    EndDateTime = %s,
                    RunStatus = 'FAILED',
                    ErrorMessage = %s
                WHERE RunID = %s
                """,
                [
                    datetime.now(),
                    str(exc),
                    run_id,
                ],
            )

            cursor.close()

            etl.commit()

        raise

    finally:

        duck.close()

        ods.close()
        etl.close()
        reporting.close()


if __name__ == "__main__":
    main()
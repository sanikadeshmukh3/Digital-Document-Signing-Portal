"""Data-access layer: the only module that talks to MySQL.

Connects as the application login (APP_DB_USER), which holds only the
document_portal_app role. Every value is passed as a bound parameter.

Important transaction boundary:
- SELECTs are executed here.
- Application-facing state-changing stored procedures own their own
  START TRANSACTION / COMMIT / ROLLBACK logic in MySQL.
"""
import os

import mysql.connector
from dotenv import load_dotenv

load_dotenv(os.path.join(os.path.dirname(__file__), ".env"))


def get_connection():
    return mysql.connector.connect(
        host=os.getenv("APP_DB_HOST", "127.0.0.1"),
        port=int(os.getenv("APP_DB_PORT", "3306")),
        user=os.getenv("APP_DB_USER"),
        password=os.getenv("APP_DB_PASSWORD"),
        database=os.getenv("APP_DB_NAME"),
        connection_timeout=5,
    )


def call_procedure(name, args, actor_user_id=None):
    """CALL a stored procedure and return the rows of its result sets.
    The protected write procedures in this project commit/rollback internally,
    so this function intentionally does not create a second transaction.

    actor_user_id: the portal user making the change. It is put in the
    session variable @audit_user_id on THIS connection, where the audit
    history triggers read it into ChangedByUserID (MySQL itself only
    sees the service login). Each call opens its own connection, so the
    value cannot leak into another request.
    """
    conn = get_connection()
    cur = None
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute("SET @audit_user_id = %s", (actor_user_id,))
        cur.callproc(name, args)
        return [
            row
            for result in cur.stored_results()
            for row in result.fetchall()
        ]
    finally:
        if cur is not None:
            cur.close()
        conn.close()


def query(sql, params):
    """Run one SELECT. `params` are bound, never pasted into `sql`."""
    conn = get_connection()
    cur = None
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        return cur.fetchall()
    finally:
        if cur is not None:
            cur.close()
        conn.close()

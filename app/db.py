"""Data-access layer: the only module that talks to MySQL.

Connects as the application login (APP_DB_USER), which holds only the
document_portal_app role. Every value is passed as a bound parameter.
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


def call_procedure(name, args):
    """CALL a stored procedure and return the rows of its result sets."""
    conn = get_connection()
    try:
        cur = conn.cursor(dictionary=True)
        cur.callproc(name, args)
        return [row for result in cur.stored_results() for row in result.fetchall()]
    finally:
        conn.close()


def query(sql, params):
    """Run one SELECT. `params` are bound, never pasted into `sql`."""
    conn = get_connection()
    try:
        cur = conn.cursor(dictionary=True)
        cur.execute(sql, params)
        return cur.fetchall()
    finally:
        conn.close()

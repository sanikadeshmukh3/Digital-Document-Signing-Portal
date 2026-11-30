"""Shared pytest fixtures.

Integration tests need a built database and two config files:
  app/.env    application login (document_portal_app role only)
  build/.env  admin login, used ONLY to set up / clean up test data

If the database cannot be reached, integration tests are skipped and
the unit tests (tests/test_grid.py) still run.
"""
import os

import mysql.connector
import pytest
from dotenv import dotenv_values

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _app_db_reachable():
    from app import db
    try:
        db.get_connection().close()
        return True
    except mysql.connector.Error:
        return False


@pytest.fixture(scope="session")
def client():
    if not _app_db_reachable():
        pytest.skip("Application database not reachable - check app/.env")
    from fastapi.testclient import TestClient
    from app.main import app
    return TestClient(app)


@pytest.fixture(scope="session")
def app_conn():
    """Raw connection as the application login (for permission tests)."""
    if not _app_db_reachable():
        pytest.skip("Application database not reachable - check app/.env")
    from app import db
    conn = db.get_connection()
    yield conn
    conn.close()


@pytest.fixture(scope="session")
def admin_conn():
    """Admin connection, only for inserting/removing test rows."""
    build_cfg = dotenv_values(os.path.join(ROOT, "build", ".env"))
    app_cfg = dotenv_values(os.path.join(ROOT, "app", ".env"))
    if not build_cfg.get("DB_ADMIN_USER") or not app_cfg.get("APP_DB_NAME"):
        pytest.skip("build/.env or app/.env not configured")
    try:
        conn = mysql.connector.connect(
            host=build_cfg.get("DB_HOST") or "127.0.0.1",
            port=int(build_cfg.get("DB_PORT") or 3306),
            user=build_cfg["DB_ADMIN_USER"],
            password=build_cfg.get("DB_ADMIN_PASSWORD"),
            database=app_cfg["APP_DB_NAME"],
            autocommit=True,
        )
    except mysql.connector.Error as e:
        pytest.skip(f"Admin connection failed: {e}")
    yield conn
    conn.close()

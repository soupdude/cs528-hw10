"""Cloud SQL access for HW10 (used by the web server and by show_db.py).

Connects with the Cloud SQL Python Connector (IAM-authorised, TLS, no authorised
networks needed) and reads the database password from Secret Manager.

Schema initialisation is safe when both web servers start at the same moment:
  - every statement is CREATE TABLE IF NOT EXISTS, so existing tables and rows
    are never dropped or changed
  - the statements run while holding the MySQL named lock 'hw10_schema_init',
    so only one server creates tables at a time
"""
import os
import threading

import sqlalchemy
from google.cloud import secretmanager
from google.cloud.sql.connector import Connector
from sqlalchemy import text

PROJECT = os.environ["PROJECT"]
INSTANCE = os.environ["DB_CONNECTION_NAME"]      # project:region:instance
DB_NAME = os.environ.get("DB_NAME", "hw10")
DB_USER = os.environ.get("DB_USER", "hw10app")
DB_SECRET = os.environ.get("DB_SECRET", "hw10-db-pass")
SCHEMA_LOCK = "hw10_schema_init"

SCHEMA = [
    """
    CREATE TABLE IF NOT EXISTS requests (
        id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        request_time   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        method         VARCHAR(10) NOT NULL,
        country        VARCHAR(64) NULL,
        client_ip      VARCHAR(45) NULL,
        gender         VARCHAR(16) NULL,
        age            VARCHAR(16) NULL,
        income         VARCHAR(16) NULL,
        is_banned      BOOLEAN NOT NULL DEFAULT FALSE,
        time_of_day    DATETIME NULL,
        requested_file VARCHAR(255) NULL,
        status_code    SMALLINT NOT NULL,
        server_zone    VARCHAR(32) NULL,
        PRIMARY KEY (id),
        KEY ix_requests_time (request_time)
    ) ENGINE=InnoDB
    """,
    """
    CREATE TABLE IF NOT EXISTS failed_requests (
        id             BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
        request_id     BIGINT UNSIGNED NULL,
        request_time   DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
        method         VARCHAR(10) NOT NULL,
        country        VARCHAR(64) NULL,
        client_ip      VARCHAR(45) NULL,
        requested_file VARCHAR(255) NULL,
        error_code     SMALLINT NOT NULL,
        server_zone    VARCHAR(32) NULL,
        PRIMARY KEY (id),
        KEY ix_failed_request (request_id)
    ) ENGINE=InnoDB
    """,
]

INSERT_REQUEST = text("""
    INSERT INTO requests (method, country, client_ip, gender, age, income, is_banned,
                          time_of_day, requested_file, status_code, server_zone)
    VALUES (:method, :country, :client_ip, :gender, :age, :income, :is_banned,
            :time_of_day, :requested_file, :status_code, :server_zone)
""")

INSERT_FAILED = text("""
    INSERT INTO failed_requests (request_id, method, country, client_ip,
                                 requested_file, error_code, server_zone)
    VALUES (:request_id, :method, :country, :client_ip,
            :requested_file, :status_code, :server_zone)
""")

_lock = threading.Lock()
_engine = None


def _password():
    client = secretmanager.SecretManagerServiceClient()
    name = f"projects/{PROJECT}/secrets/{DB_SECRET}/versions/latest"
    return client.access_secret_version(name=name).payload.data.decode().strip()


def engine():
    """A pooled SQLAlchemy engine, created on first use."""
    global _engine
    with _lock:
        if _engine is None:
            connector = Connector()
            password = _password()

            def getconn():
                return connector.connect(INSTANCE, "pymysql", user=DB_USER,
                                         password=password, db=DB_NAME)

            _engine = sqlalchemy.create_engine(
                "mysql+pymysql://", creator=getconn,
                pool_size=5, max_overflow=5, pool_timeout=10,
                pool_recycle=1800, pool_pre_ping=True)
        return _engine


def ensure_schema():
    """Create any missing table. Never drops or alters existing tables or rows."""
    with engine().connect() as conn:
        got = conn.execute(text("SELECT GET_LOCK(:n, 60)"), {"n": SCHEMA_LOCK}).scalar()
        if got != 1:
            raise RuntimeError("timed out waiting for the schema lock")
        try:
            for stmt in SCHEMA:
                conn.execute(text(stmt))
            conn.commit()
        finally:
            conn.execute(text("SELECT RELEASE_LOCK(:n)"), {"n": SCHEMA_LOCK})


def record_request(**row):
    """Insert one request; a non-200 request also goes into failed_requests.
    Both rows are written in one transaction. One retry on a dropped connection."""
    for attempt in (1, 2):
        try:
            with engine().begin() as conn:
                result = conn.execute(INSERT_REQUEST, row)
                if row["status_code"] != 200:
                    conn.execute(INSERT_FAILED, {**row, "request_id": result.lastrowid})
            return
        except sqlalchemy.exc.OperationalError:
            if attempt == 2:
                raise

import logging
import os

import psycopg
from psycopg.rows import dict_row

log = logging.getLogger(__name__)


class DatabaseDown(Exception):
    pass


class BookingError(Exception):
    pass


def connect():
    return psycopg.connect(
        host=os.environ.get("DB_HOST", "localhost"),
        port=os.environ.get("DB_PORT", "5432"),
        dbname=os.environ.get("DB_NAME", "airline_booking"),
        user=os.environ.get("DB_USER", "postgres"),
        password=os.environ.get("DB_PASSWORD", ""),
        connect_timeout=3,
        row_factory=dict_row,
    )


def query(sql, params=()):
    try:
        with connect() as conn:
            return conn.execute(sql, params).fetchall()
    except psycopg.errors.RaiseException as e:
        raise BookingError(e.diag.message_primary)
    except psycopg.IntegrityError:
        raise BookingError("This seat is already taken or the data is invalid.")
    except psycopg.OperationalError as e:
        log.error("Database is unavailable: %s", e)
        raise DatabaseDown()


def query_one(sql, params=()):
    rows = query(sql, params)
    return rows[0] if rows else None

import os
from pathlib import Path

import psycopg
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parent.parent
load_dotenv(ROOT / ".env")

FILES = [
    "01_schema.sql",
    "02_triggers.sql",
    "03_data_airports_airplanes.sql",
    "04_data_flights_passengers.sql",
    "05_data_bookings.sql",
    "06_functions.sql",
    "07_views_indexes.sql",
]

settings = {
    "host": os.environ.get("DB_HOST", "localhost"),
    "port": os.environ.get("DB_PORT", "5432"),
    "user": os.environ.get("DB_USER", "postgres"),
    "password": os.environ.get("DB_PASSWORD", ""),
}
db_name = os.environ.get("DB_NAME", "airline_booking")

with psycopg.connect(dbname="postgres", autocommit=True, **settings) as conn:
    if conn.execute("SELECT 1 FROM pg_database WHERE datname = %s", (db_name,)).fetchone() is None:
        conn.execute(f'CREATE DATABASE "{db_name}"')
        print(f"Created database {db_name}")

with psycopg.connect(dbname=db_name, **settings) as conn:
    for name in FILES:
        print(f"Running {name}")
        conn.execute((ROOT / "sql" / name).read_text(encoding="utf-8"))
    conn.commit()
    for table in ["airports", "airplanes", "flights", "passengers", "bookings", "booking_logs"]:
        count = conn.execute(f"SELECT COUNT(*) FROM {table}").fetchone()[0]
        print(f"{table:<14}{count}")

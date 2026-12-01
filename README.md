# SkyRoute: Airline Booking System

Group project for CSCI2204 Database Management Systems, KBTU, Fall 2026.

SkyRoute is a PostgreSQL application for a small airline. Passengers search flights, pick a free seat, book it and later confirm or cancel the booking. Airline staff see sales, aircraft load and the audit log of booking status changes. All business rules (seat capacity, double booking, aircraft availability, status transitions) are enforced inside the database with constraints, triggers and PL/pgSQL functions, so the web layer cannot put the data into an invalid state.

## Team

| Student | Group | Main area |
| --- | --- | --- |
| Student 1 |  | Schema, constraints, normalization (`sql/01_schema.sql`) |
| Student 2 |  | Test data, queries, views and indexes (`sql/03`-`05`, `sql/07`, `sql/08`) |
| Student 3 |  | Triggers, functions, procedure, tests (`sql/02`, `sql/06`, `sql/09`) |
| Student 4 |  | Flask backend, API and web interface (`web/`, `tests/`) |

## Technology stack

| Layer | Technology |
| --- | --- |
| Database | PostgreSQL 17 (local installation or Docker image `postgres:17`) |
| Backend | Python 3.12+, Flask 3, psycopg 3 |
| Frontend | Jinja2 templates, HTML forms, CSS, a small `fetch` script |
| Tests | pytest (integration tests against the real database), SQL test script |

## Repository layout

```text
airline-booking-system/
├── sql/
│   ├── 01_schema.sql                  tables, keys, CHECK constraints, partial unique indexes
│   ├── 02_triggers.sql                trigger functions and triggers
│   ├── 03_data_airports_airplanes.sql 51 airports, 50 aircraft
│   ├── 04_data_flights_passengers.sql 60 flights (dates relative to today), 60 passengers
│   ├── 05_data_bookings.sql           153 bookings, status changes that fill booking_logs
│   ├── 06_functions.sql               PL/pgSQL functions and the expire procedure
│   ├── 07_views_indexes.sql           3 views and 3 indexes
│   ├── 08_queries.sql                 5 analytical queries
│   ├── 09_tests.sql                   SQL test cases (run inside a rolled back transaction)
│   └── 10_index_benchmark.sql         EXPLAIN ANALYZE before and after the index
├── web/
│   ├── app.py          all routes: pages, staff dashboard, JSON API, validation
│   ├── db.py           database connection and error handling
│   ├── templates/      Jinja2 templates
│   └── static/         CSS and JavaScript
├── tests/test_app.py   pytest integration tests
├── scripts/
│   ├── init_db.py          creates the database, schema and demo data
│   └── make_admin_hash.py  generates the staff password hash
├── docs/
│   ├── TECHNICAL.md        technical documentation
│   ├── er_diagram.png
│   └── architecture.png
├── docker-compose.yml
├── requirements.txt
└── .env.example
```

## Setup

Requirements: PostgreSQL 15 or newer and Python 3.12 or newer. Docker is optional. A step-by-step guide in Russian is in [ИНСТРУКЦИЯ_ЗАПУСКА.md](ИНСТРУКЦИЯ_ЗАПУСКА.md).

### 1. Configuration

Copy `.env.example` to `.env` and set the database password of your PostgreSQL user.

| Variable | Meaning |
| --- | --- |
| `DB_HOST`, `DB_PORT` | database address, default `localhost:5432` |
| `DB_NAME` | database name, created automatically, default `airline_booking` |
| `DB_USER`, `DB_PASSWORD` | PostgreSQL user and password, default user `postgres` |
| `SECRET_KEY` | any long random string, used to sign session cookies |
| `ADMIN_USERNAME` | staff login |
| `ADMIN_PASSWORD_HASH` | hash produced by `scripts/make_admin_hash.py`, in single quotes |
| `FLASK_DEBUG` | `1` only for local development |

### 2. Windows (PostgreSQL installed locally)

Run in the project folder (PowerShell or cmd):

```bat
copy .env.example .env
notepad .env
py -m venv .venv
.venv\Scripts\pip install -r requirements.txt
.venv\Scripts\python scripts\init_db.py
.venv\Scripts\python scripts\make_admin_hash.py
.venv\Scripts\python -m web.app
```

In `.env` set `DB_PASSWORD` to the password chosen during the PostgreSQL installation. Put the hash printed by `make_admin_hash.py` into `ADMIN_PASSWORD_HASH` in single quotes. Then open http://127.0.0.1:5000.

### 3. Linux or macOS

```bash
cp .env.example .env
python3 -m venv .venv
.venv/bin/pip install -r requirements.txt
.venv/bin/python scripts/init_db.py
.venv/bin/python scripts/make_admin_hash.py
.venv/bin/python -m web.app
```

### 4. PostgreSQL in Docker instead of a local installation

```bash
docker compose up -d db
```

The container listens on port 5440, so set `DB_PORT=5440`, `DB_USER=airline` and any `DB_PASSWORD` in `.env` before starting it, then run `scripts/init_db.py` as above.

`scripts/init_db.py` creates the database if it does not exist and runs `sql/01` to `sql/07` in order. Running it again resets the demo data.

## Running the SQL scripts and tests

Open `psql` (or the Query Tool in pgAdmin) connected to the `airline_booking` database:

```sql
\i sql/08_queries.sql
\i sql/09_tests.sql
\i sql/10_index_benchmark.sql
```

Application tests:

```bash
.venv/bin/python -m pytest -v
```

On Windows use `.venv\Scripts\python -m pytest -v`.

`09_tests.sql` and `10_index_benchmark.sql` run inside a transaction that is rolled back, so they never change the demo data. The pytest suite deletes every record it creates.

## Main features

- Flight search by origin and destination, with free seat count
- Seat selection from the list of free seats generated by the database
- Booking, confirmation and cancellation; cancelled seats become free again
- "Manage booking" access by booking number and passport number
- Staff dashboard: totals, revenue by route, load factor, audit log, expiry of stale pending bookings
- JSON API for flights, seats and bookings

More details are in [docs/TECHNICAL.md](docs/TECHNICAL.md).

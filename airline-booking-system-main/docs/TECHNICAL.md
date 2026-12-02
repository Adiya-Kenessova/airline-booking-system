# Technical documentation

## 1. Architecture

![Architecture](architecture.png)

| Layer | Files | Responsibility |
| --- | --- | --- |
| Frontend | `web/templates/*.html`, `web/static/style.css`, `web/static/app.js` | HTML pages and forms; `app.js` loads the airport list from `/api/airports` with `fetch` |
| Backend | `web/app.py` | routes, input validation, sessions, access control, error pages, JSON API |
| Data access | `web/db.py` | opens a psycopg 3 connection, runs parameterised SQL, converts database errors |
| Database | `sql/*.sql` | tables, constraints, triggers, PL/pgSQL functions, views, indexes |

The browser and Flask communicate over HTTP. Searches and page views use `GET`, actions that change data use `POST` forms. The same data is also available as JSON under `/api`.

Flask talks to PostgreSQL with the psycopg 3 driver; SQL is written by hand, there is no ORM. Every call goes through `db.query(sql, params)`: it opens a connection, runs the statement inside a transaction, commits on success and rolls back on any error. Values are always passed as parameters (`%s`), never concatenated into the SQL text.

### Request trace: booking a seat

1. The passenger fills in the form on `/flights/55` and presses "Book".
2. The browser sends `POST /flights/55` with `full_name`, `passport_num`, `email`, `phone`, `seat_number`.
3. `app.flight()` calls `clean()`, which checks every field with a regular expression.
4. `app.book()` runs one SQL statement:
   `WITH p AS (SELECT register_passenger(...) AS id) SELECT p.id, create_booking(p.id, 55, '1A') FROM p`.
5. `register_passenger` finds the passenger by passport or inserts a new one.
6. `create_booking` locks the flight row (`FOR UPDATE`), checks that the flight is not full and inserts the booking.
7. Trigger `trg_bookings_rules` checks that the flight has not departed and the seat exists on the aircraft and copies the fare into `price_paid`. Trigger `trg_booking_status_log` writes the first row into `booking_logs`.
8. The partial unique index rejects the seat if someone else holds it.
9. The transaction commits and PostgreSQL returns `passenger_id` and `booking_id`.
10. Flask stores `passenger_id` in the signed session cookie and redirects to `/bookings/<id>`, which reads `v_passenger_bookings` and `booking_logs`.

If any step fails, the whole statement is rolled back, so a passenger is never created without the booking.

## 2. Database design

![ER diagram](er_diagram.png)

PostgreSQL was chosen because the data is relational (flights, seats, passengers and bookings reference each other), booking needs transactions and row locks, and the course requires PL/pgSQL triggers and functions.

### Tables

| Table | Purpose | Constraints |
| --- | --- | --- |
| `airports` | IATA airports | PK `airport_code`; CHECK 3 capital letters |
| `airplanes` | fleet | PK `plane_id`; CHECK seats 1-900; CHECK status active / maintenance / retired |
| `passengers` | passenger profiles | PK `passenger_id`; UNIQUE `passport_num`; CHECK passport, email, phone format |
| `flights` | scheduled flights | PK `flight_id`; FK to airports (origin, destination) and airplanes; CHECK origin <> destination, arrival > departure, price > 0 |
| `bookings` | seat reservations | PK `booking_id`; FK to passengers and flights; CHECK seat format, status, price; partial UNIQUE for active seat and for active passenger on a flight |
| `booking_logs` | audit log | PK `log_id`; FK to bookings (ON DELETE CASCADE); CHECK status |

### Normalization

All tables are in 3NF. Every table has a single-column key, so there are no partial dependencies. Aircraft capacity is stored only in `airplanes`, city and country only in `airports`. `country` depends on the airport, not on `city`, because city names are not unique. `price_paid` is the price at the moment of sale and can differ from the current `base_price`, so it is not a derived value. Free seats are never stored, they are calculated from `bookings`.

### Consistency and concurrency

- `create_booking` locks the flight row with `SELECT ... FOR UPDATE`, so parallel bookings on one flight run one after another and capacity cannot be exceeded.
- `ux_bookings_active_seat` (unique `flight_id, seat_number` where status is not CANCELLED) blocks double booking of a seat but lets a cancelled seat be sold again.
- `ux_bookings_active_passenger` blocks two active bookings of one passenger on the same flight.

### Triggers

| Trigger | Rule |
| --- | --- |
| `trg_flights_aircraft_check` | a flight can use only an `active` aircraft that has no other flight at the same time |
| `trg_bookings_rules` | no booking on a departed flight; the seat must exist on the aircraft; a cancelled booking cannot be reactivated; `price_paid` defaults to the fare |
| `trg_booking_status_log` | every new booking and every status change is written to `booking_logs` |

### Functions and procedure

| Routine | Description |
| --- | --- |
| `register_passenger(name, passport, email, phone)` | returns the passenger id for the passport, creating the passenger if needed |
| `find_flights(origin, destination)` | upcoming flights on a route with free seat count |
| `free_seats(flight_id)` | free seats generated from the aircraft capacity |
| `create_booking(passenger_id, flight_id, seat)` | creates a `PENDING` booking |
| `confirm_booking(id)` / `cancel_booking(id)` | change the booking status |
| `CALL expire_pending_bookings(days, NULL)` | cancels pending bookings older than N days, returns the count |

### Views and indexes

| Object | Purpose |
| --- | --- |
| `v_flight_overview` | flight with cities, aircraft, taken and free seats, load factor |
| `v_route_revenue` | confirmed bookings and revenue per route |
| `v_passenger_bookings` | booking with passenger and flight data |
| `idx_flights_route_departure` | flight search; on 196 137 rows: 45.9 ms with sequential scan, 0.12 ms with index scan |
| `idx_bookings_passenger` | "My bookings" page |
| `idx_booking_logs_booking` | booking status history |

## 3. Endpoints

| Method | Path | Access | Description |
| --- | --- | --- | --- |
| GET | `/` | public | search form, results, next departures |
| GET, POST | `/flights/<id>` | public | flight details; POST creates the booking |
| GET | `/bookings/<id>` | owner or staff | booking and status history |
| POST | `/bookings/<id>/confirm` | owner or staff | confirm booking |
| POST | `/bookings/<id>/cancel` | owner or staff | cancel booking |
| GET, POST | `/manage` | public | sign in with booking number and passport |
| GET | `/my-bookings` | passenger | list of own bookings |
| POST | `/logout` | any | sign out |
| GET, POST | `/admin/login` | public | staff sign in |
| GET | `/admin` | staff | dashboard |
| POST | `/admin/expire` | staff | run `expire_pending_bookings` |
| GET | `/api/health` | public | database check, 200 or 503 |
| GET | `/api/airports` | public | airport list |
| GET | `/api/flights?origin=ALA&destination=DXB` | public | flight search, 400 on bad codes |
| GET | `/api/flights/<id>/seats` | public | free seats |
| POST | `/api/bookings` | public | create booking from JSON, 201 / 400 / 409 |

```bash
curl -s "http://127.0.0.1:5000/api/flights?origin=ALA&destination=NQZ"
curl -s -X POST http://127.0.0.1:5000/api/bookings -H "Content-Type: application/json" \
     -d '{"flight_id": 51, "full_name": "Aigerim Sarsenova", "passport_num": "N12345678", "seat_number": "10C"}'
```

## 4. Security and error handling

- **Authentication.** Passengers sign in with booking number and passport number. Staff sign in with a password whose hash (werkzeug, scrypt) is kept in `.env`.
- **Authorization.** `own_booking()` returns 403 unless the booking belongs to the passenger in the session or the user is staff. Dashboard routes check `session["is_admin"]`.
- **Validation.** Regular expressions in `app.py`, then CHECK constraints and triggers in the database.
- **SQL injection.** Only parameterised queries.
- **Sessions.** Signed cookie, `SameSite=Lax`, so other sites cannot send forms with the user's session.
- **Secrets.** Only in `.env`, which is listed in `.gitignore`.

| Situation | Result |
| --- | --- |
| `RAISE EXCEPTION` in a function or trigger | `BookingError`: message on the form, or 409 in the API; transaction rolled back |
| Unique or CHECK violation | `BookingError` with a short message, 409 |
| Invalid input | form shown again with messages; API returns 400 |
| Database stopped or unreachable | `DatabaseDown`: error page or JSON with 503, error written to the log; the next request connects again |

## 5. Configuration and deployment

Settings come from environment variables in `.env` (see README). PostgreSQL can be a local installation (Windows, Linux, macOS) or the Docker container from `docker-compose.yml` with the named volume `airline-db-data`. `scripts/init_db.py` creates the database if needed and runs `sql/01` to `sql/07`; it is written in Python, so it works the same on every operating system. For production the app should run behind a WSGI server such as `gunicorn web.app:app` with `FLASK_DEBUG=0`.

## 6. Testing

`sql/09_tests.sql` (rolled back at the end):

| Test | Checks |
| --- | --- |
| T1-T3 | passenger registration, reuse of a passport, passport registered to another name |
| T4 | booking created |
| T5 | the same seat cannot be booked twice |
| T6 | seat 99F does not exist on the aircraft |
| T7 | confirm and cancel produce 3 log rows |
| T8 | cancelled booking cannot be reactivated |
| T9 | cancelled seat is free again |
| T10 | aircraft in maintenance cannot be scheduled |
| T11 | aircraft cannot have overlapping flights |
| T12 | CHECK rejects origin = destination |

`tests/test_app.py` (pytest against the real database): health check, search, API validation, full booking flow (create, read back, confirm, cancel, audit log), double booking through the API, access to another passenger's booking, staff access.

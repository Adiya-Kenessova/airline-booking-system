::: {custom-style="Title Block"}
Kazakh-British Technical University

School of Information Technology and Engineering

&nbsp;

&nbsp;

&nbsp;

CSCI2204 Database Management Systems

Group Project Report

&nbsp;

**SkyRoute: Airline Booking System**

&nbsp;

&nbsp;

&nbsp;

Group number: ______

Group members:

Student 1 ______________________

Student 2 ______________________

Student 3 ______________________

Student 4 ______________________

&nbsp;

Instructor: Abylay Salimzhanov

&nbsp;

&nbsp;

&nbsp;

Almaty, 2026
:::

```{=openxml}
<w:p><w:r><w:br w:type="page"/></w:r></w:p>
```

# 1. Problem Statement and Objectives

Small regional airlines often sell tickets through spreadsheets or simple forms. Such tools do not stop two agents from selling the same seat, do not know how many seats an aircraft really has and do not keep a history of what happened to a booking. The goal of the project was to build a relational database that keeps booking data correct by itself, and a small web application on top of it.

Objectives:

- design a normalized schema for airports, aircraft, flights, passengers, bookings and an audit log;
- enforce business rules inside PostgreSQL with constraints, triggers and PL/pgSQL functions;
- fill the database with realistic test data and write analytical queries, views and indexes;
- connect a web interface where users can search, book, confirm and cancel, and staff can monitor sales.

# 2. Business Description

SkyRoute stores the schedule of an airline and the reservations made for it. There are two groups of users. Passengers search flights between two airports, choose a free seat, enter passport details and book it. A new booking is PENDING until the passenger confirms it, after which it becomes CONFIRMED; a booking can be cancelled at any time and the seat becomes available again. Passengers return to their bookings with the booking number and passport number. Airline staff sign in with a password and see revenue by route, booking totals and the log of all status changes, and they can cancel bookings that stayed unconfirmed for too long.

# 3. Requirements

Functional requirements:

- search upcoming flights by origin and destination with the number of free seats;
- show free seats of a flight and book one of them;
- confirm and cancel a booking, keep the history of every status change;
- access to own bookings by booking number and passport number;
- staff dashboard with totals, revenue per route and the audit log;
- JSON API for airports, flights, free seats and booking creation.

Non-functional requirements:

- a seat cannot be sold twice even when two users book at the same moment;
- invalid data must be rejected by the database, not only by the web form;
- passwords and keys are kept out of the source code;
- the user gets a clear message, not a crash, when the database is unavailable;
- the flight search must stay fast when the flights table grows.

# 4. Architecture and Technologies

The project uses PostgreSQL 17 (a local installation or a Docker container), a Flask 3 backend written in Python and server-rendered HTML pages (Figure 1). The browser sends HTTP requests: searches and page views are GET requests, actions that change data are POST forms. A short JavaScript file requests /api/airports with fetch to fill the airport suggestions. Flask connects to the database with the psycopg 3 driver; no ORM is used, the SQL is written by hand and every value is passed as a query parameter.

![Figure 1 – System architecture](../docs/architecture.png){width=16cm}

The backend has two files. web/app.py contains the routes, validation, access checks and the JSON API. web/db.py opens the connection and runs every statement in a transaction: it commits on success and rolls back on any error. Errors raised by PL/pgSQL code and constraint violations are turned into a readable message (HTTP 409 in the API); a lost connection is turned into an error page with code 503, and the error is written to the log.

As an example, here is what happens when a passenger books seat 1A on flight 55. The form is posted to /flights/55; app.py checks each field with a regular expression and runs one SQL statement that calls register_passenger and create_booking. The database locks the flight row, checks capacity, the triggers check the seat and write the first log record, and the new booking id is returned. Flask saves the passenger id in the signed session and redirects to the booking page, which reads the booking and its history from the database.

# 5. Database Design

## 5.1 ER Diagram

![Figure 2 – ER diagram](../docs/er_diagram.png){width=16cm}

All relationships are one-to-many (Figure 2). An airport is the origin and the destination of many flights, an aircraft operates many flights, a flight has many bookings, a passenger makes many bookings, and a booking has many log records. Passengers and flights form a many-to-many relationship through bookings.

## 5.2 Schema Description

**airports.** Stores the IATA code (primary key, CHAR(3)), airport name, city and country. A CHECK constraint allows only three capital letters in the code. The table is the reference list for flight routes.

**airplanes.** Stores the aircraft fleet: plane_id (SERIAL primary key), model, total_seats and status. CHECK constraints limit seats to 1-900 and status to active, maintenance or retired. Only active aircraft can be scheduled.

**passengers.** Stores passenger_id (primary key), full_name, passport_num, email, phone and created_at. The passport number is UNIQUE, and CHECK constraints validate the format of the passport, email and phone. One passenger record is reused for all bookings with the same passport.

**flights.** Stores the schedule: flight_id (primary key), origin_code and destination_code (foreign keys to airports), plane_id (foreign key to airplanes), departure and arrival time and base_price. CHECK constraints require different origin and destination, arrival after departure and a positive price.

**bookings.** Links a passenger to a flight: booking_id (primary key), passenger_id and flight_id (foreign keys), seat_number, booking_date, price_paid and status. CHECK constraints validate the seat format (for example 12C), the status and the price. Two partial unique indexes allow only one active booking per seat and one active booking per passenger on a flight; cancelled bookings are ignored, so a released seat can be sold again.

**booking_logs.** Audit log filled by a trigger: log_id (primary key), booking_id (foreign key with ON DELETE CASCADE), old_status, new_status, changed_at and changed_by.

![Figure 3 – Structure of the bookings table (\\d bookings)](screenshots/02_d_bookings.png){width=16cm}

![Figure 4 – Number of rows in each table](screenshots/01_counts.png){width=6cm}

The test data contains 51 real airports, 50 aircraft models, 60 flights, 60 passengers, 153 bookings and 283 log records (Figure 4). Flight dates are written as CURRENT_DATE plus a number of days, so the flights are always in the future when the scripts are run.

## 5.3 Normalization

The schema is in third normal form. All attributes are atomic (1NF). Every table has a single-column key, so no attribute can depend on part of a key (2NF). There are no transitive dependencies (3NF): aircraft capacity is stored only in airplanes, and city and country only in airports, instead of being repeated in every flight. Country depends on the airport and not on the city, because the same city name exists in different countries. price_paid in bookings is not a copy of base_price: it is the price at the moment of sale and stays the same if the fare changes later. Free seats are never stored; they are always calculated from bookings, so they cannot become out of date.

# 6. Key Queries

**Query 1.** Top routes by confirmed revenue together with the average load factor. It uses the view v_flight_overview and a LATERAL subquery that sums confirmed bookings of each flight.

```sql
SELECT v.origin_code || ' -> ' || v.destination_code AS route,
       v.origin_city || ' -> ' || v.destination_city AS cities,
       COUNT(*) AS flights, SUM(r.confirmed) AS confirmed,
       SUM(r.revenue) AS revenue, ROUND(AVG(v.load_factor_pct), 1) AS avg_load_pct
FROM v_flight_overview v
CROSS JOIN LATERAL (
    SELECT COUNT(*) AS confirmed, COALESCE(SUM(b.price_paid), 0) AS revenue
    FROM bookings b
    WHERE b.flight_id = v.flight_id AND b.status = 'CONFIRMED'
) r
GROUP BY v.origin_code, v.destination_code, v.origin_city, v.destination_city
ORDER BY revenue DESC
LIMIT 10;
```

![Figure 5 – Result of query 1](screenshots/11_query1.png){width=13cm}

**Query 2.** Cancellation rate by country of departure, only for countries with at least four bookings. It joins three tables and uses conditional aggregation with FILTER and HAVING.

```sql
SELECT o.country, COUNT(*) AS bookings,
       COUNT(*) FILTER (WHERE b.status = 'CANCELLED') AS cancelled,
       ROUND(100.0 * COUNT(*) FILTER (WHERE b.status = 'CANCELLED') / COUNT(*), 1)
           AS cancel_rate_pct
FROM bookings b
JOIN flights f  ON f.flight_id = b.flight_id
JOIN airports o ON o.airport_code = f.origin_code
GROUP BY o.country
HAVING COUNT(*) >= 4
ORDER BY cancel_rate_pct DESC, bookings DESC;
```

![Figure 6 – Result of query 2](screenshots/12_query2.png){width=11cm}

**Query 3.** Aircraft ranked by confirmed revenue per offered seat. A CTE collects statistics per aircraft and the window function RANK orders them.

```sql
WITH plane_stats AS (
    SELECT a.plane_id, a.model, a.total_seats,
           COUNT(DISTINCT f.flight_id) AS flights,
           COALESCE(SUM(b.price_paid) FILTER (WHERE b.status = 'CONFIRMED'), 0) AS revenue
    FROM airplanes a
    JOIN flights f       ON f.plane_id = a.plane_id
    LEFT JOIN bookings b ON b.flight_id = f.flight_id
    GROUP BY a.plane_id, a.model, a.total_seats
)
SELECT model, total_seats, flights, revenue,
       ROUND(revenue / (total_seats * flights), 2) AS revenue_per_seat,
       RANK() OVER (ORDER BY revenue / (total_seats * flights) DESC) AS rnk
FROM plane_stats
ORDER BY rnk
LIMIT 10;
```

![Figure 7 – Result of query 3](screenshots/13_query3.png){width=12cm}

The file sql/08_queries.sql contains two more queries: the busiest airports by departures and arrivals (UNION ALL), and pending bookings with the time of their last status change (LATERAL join with booking_logs).

# 7. Views and Indexes

Three views hide the joins that the application needs often: v_flight_overview (flight with cities, aircraft, taken and free seats and load factor), v_route_revenue (revenue per route) and v_passenger_bookings (booking with passenger and flight data).

```sql
CREATE OR REPLACE VIEW v_route_revenue AS
SELECT f.origin_code || ' - ' || f.destination_code AS route,
       COUNT(DISTINCT f.flight_id) AS flights,
       COUNT(b.booking_id) FILTER (WHERE b.status = 'CONFIRMED') AS confirmed_bookings,
       COALESCE(SUM(b.price_paid) FILTER (WHERE b.status = 'CONFIRMED'), 0) AS revenue
FROM flights f
LEFT JOIN bookings b ON b.flight_id = f.flight_id
GROUP BY f.origin_code, f.destination_code;

CREATE INDEX idx_flights_route_departure
    ON flights (origin_code, destination_code, departure_time);
CREATE INDEX idx_bookings_passenger ON bookings (passenger_id);
CREATE INDEX idx_booking_logs_booking ON booking_logs (booking_id, changed_at);
```

![Figure 8 – Querying the view v_route_revenue](screenshots/07_view_revenue.png){width=8cm}

The most frequent query in the application is the flight search by route. With 60 flights PostgreSQL reads the whole table anyway, so the index was tested in sql/10_index_benchmark.sql. Inside a transaction that is rolled back at the end, the script adds 196 077 generated flights, drops the index, runs EXPLAIN ANALYZE, creates the index again and repeats the measurement.

![Figure 9 – EXPLAIN ANALYZE without the index](screenshots/20_explain_before.png){width=16cm}

![Figure 10 – EXPLAIN ANALYZE with the index](screenshots/21_explain_after.png){width=15cm}

Without the index PostgreSQL used a parallel sequential scan, removed about 196 000 rows with the filter and then sorted the result: 45.9 ms. With the composite index it used an index scan: 0.12 ms, more than 300 times faster. The column order matters: the two equality conditions come first and departure_time last, so the range condition and ORDER BY departure_time are both served by the index and no sort is needed.

# 8. PL/pgSQL Components

The database has six functions and one procedure: register_passenger, find_flights, free_seats, create_booking, confirm_booking, cancel_booking and the procedure expire_pending_bookings. The most important one is create_booking:

```sql
CREATE OR REPLACE FUNCTION create_booking(p_passenger_id INT, p_flight_id INT, p_seat VARCHAR)
RETURNS INT LANGUAGE plpgsql AS $$
DECLARE
    v_capacity INT;
    v_taken    INT;
    v_id       INT;
BEGIN
    SELECT a.total_seats INTO v_capacity
    FROM flights f JOIN airplanes a ON a.plane_id = f.plane_id
    WHERE f.flight_id = p_flight_id
    FOR UPDATE OF f;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % does not exist', p_flight_id;
    END IF;
    SELECT COUNT(*) INTO v_taken FROM bookings
    WHERE flight_id = p_flight_id AND status <> 'CANCELLED';
    IF v_taken >= v_capacity THEN
        RAISE EXCEPTION 'Flight % is fully booked', p_flight_id;
    END IF;
    INSERT INTO bookings (passenger_id, flight_id, seat_number)
    VALUES (p_passenger_id, p_flight_id, p_seat)
    RETURNING booking_id INTO v_id;
    RETURN v_id;
END;
$$;
```

SELECT ... FOR UPDATE locks the flight row until the end of the transaction. If two users book the same flight at the same time, the second one waits for the first, so the capacity check always sees the latest data. If both chose the same seat, the partial unique index rejects the second insert.

![Figure 11 – Calling find_flights](screenshots/08_find_flights.png){width=12cm}

The procedure expire_pending_bookings cancels bookings that stayed PENDING for more than the given number of days and returns their number through an INOUT parameter. Staff run it from the dashboard.

```sql
CREATE OR REPLACE PROCEDURE expire_pending_bookings(p_days INT, INOUT p_expired INT DEFAULT 0)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE bookings SET status = 'CANCELLED'
    WHERE status = 'PENDING' AND booking_date < CURRENT_DATE - p_days;
    GET DIAGNOSTICS p_expired = ROW_COUNT;
END;
$$;
```

![Figure 12 – Calling the procedure](screenshots/33_procedure.png){width=8cm}

# 9. Triggers

Three triggers enforce rules that need data from other tables, which a CHECK constraint cannot do.

| Trigger | Business rule |
|---|---|
| trg_flights_aircraft_check | a flight can use only an active aircraft that has no other flight at the same time |
| trg_bookings_rules | no booking on a departed flight; the seat must exist on the aircraft; a cancelled booking cannot be reactivated; price_paid is taken from the fare |
| trg_booking_status_log | every new booking and every status change is written to booking_logs |

```sql
CREATE OR REPLACE FUNCTION check_booking_rules() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
DECLARE
    v_departure TIMESTAMP; v_price NUMERIC; v_seats INT; v_position INT;
BEGIN
    IF TG_OP = 'UPDATE' THEN
        IF OLD.status = 'CANCELLED' AND NEW.status <> 'CANCELLED' THEN
            RAISE EXCEPTION 'Cancelled booking % cannot be reactivated', OLD.booking_id;
        END IF;
        RETURN NEW;
    END IF;
    SELECT f.departure_time, f.base_price, a.total_seats
    INTO v_departure, v_price, v_seats
    FROM flights f JOIN airplanes a ON a.plane_id = f.plane_id
    WHERE f.flight_id = NEW.flight_id;
    IF v_departure <= now() THEN
        RAISE EXCEPTION 'Flight % has already departed', NEW.flight_id;
    END IF;
    v_position := (left(NEW.seat_number, -1)::INT - 1) * 6
                  + position(right(NEW.seat_number, 1) IN 'ABCDEF');
    IF v_position > v_seats THEN
        RAISE EXCEPTION 'Seat % does not exist on this aircraft', NEW.seat_number;
    END IF;
    NEW.price_paid := COALESCE(NEW.price_paid, v_price);
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_bookings_rules
BEFORE INSERT OR UPDATE ON bookings
FOR EACH ROW EXECUTE FUNCTION check_booking_rules();

CREATE OR REPLACE FUNCTION log_booking_status() RETURNS TRIGGER
LANGUAGE plpgsql AS $$
BEGIN
    IF TG_OP = 'INSERT' OR NEW.status <> OLD.status THEN
        INSERT INTO booking_logs (booking_id, old_status, new_status)
        VALUES (NEW.booking_id, CASE WHEN TG_OP = 'UPDATE' THEN OLD.status END, NEW.status);
    END IF;
    RETURN NEW;
END;
$$;

CREATE OR REPLACE TRIGGER trg_booking_status_log
AFTER INSERT OR UPDATE OF status ON bookings
FOR EACH ROW EXECUTE FUNCTION log_booking_status();
```

Test case: a booking is created and confirmed, and the log receives two records written by the trigger. The second attempt to book the same seat is rejected by the unique index (Figure 13). Figure 14 shows the other rules: seat 99F does not exist on the aircraft, an aircraft in maintenance cannot be scheduled and a cancelled booking cannot be confirmed.

![Figure 13 – Audit log and double booking test](screenshots/31_trigger_demo.png){width=13cm}

![Figure 14 – Business rules enforced by triggers](screenshots/32_trigger_errors.png){width=14cm}

# 10. Implementation and Test Results

The application was tested in a browser against the running database. The search page calls find_flights and shows the free seats of each flight (Figure 15). The booking form is checked twice: by regular expressions in app.py and by CHECK constraints in the database; a wrong passport number returns the form with a message and nothing is written (Figure 16).

![Figure 15 – Flight search ALA to NQZ](screenshots/site_01_search.png){width=13cm}

![Figure 16 – Validation error on the booking form](screenshots/site_02_validation.png){width=13cm}

After a successful booking the page shows the new record with status PENDING. After "Confirm and pay" and a page reload the status is CONFIRMED and the history contains two rows written by the trigger, which shows that the data was saved and read back from the database (Figures 17 and 18). The cancel button works in the same way and releases the seat.

![Figure 17 – New booking with status PENDING](screenshots/site_04_booking_pending.png){width=13cm}

![Figure 18 – The same booking after confirmation](screenshots/site_05_booking_confirmed.png){width=13cm}

The staff dashboard (Figure 19) is available only after signing in. It shows booking totals, revenue from the view v_route_revenue and the latest records of booking_logs, and runs the procedure expire_pending_bookings. When the database container was stopped, the application did not crash: it logged the error and returned a page with code 503 (Figure 20). After the container was started again the next request worked without restarting Flask.

![Figure 19 – Staff dashboard](screenshots/site_09_admin.png){width=11cm}

![Figure 20 – Response when the database is unavailable](screenshots/site_10_db_down.png){width=13cm}

The JSON API returns 201 for a new booking, 409 when the seat is already taken and 400 for invalid input (Figure 21).

![Figure 21 – Requests to the JSON API](screenshots/35_api_curl.png){width=16cm}

The file sql/09_tests.sql contains 12 test cases that run inside a transaction and are rolled back, so the demo data does not change; all of them pass (Figure 22). The pytest suite in tests/test_app.py runs the Flask application against the real database and checks the search, API validation, the full booking flow (create, read back, confirm, cancel, audit log), double booking, access to another passenger's booking and the staff login; all 7 tests pass (Figure 23).

![Figure 22 – Result of the SQL tests](screenshots/30_sql_tests.png){width=12cm}

![Figure 23 – Result of the application tests](screenshots/34_pytest.png){width=10cm}

# 11. Reflection and Future Work

Most of the work went into deciding where each rule should live. At first seat availability and seat numbers were checked only in the booking function, but a direct INSERT could bypass them. Moving the checks into a trigger and a partial unique index made the database protect itself no matter which client writes to it. We also learned that a normal UNIQUE constraint on (flight_id, seat_number) is wrong for this domain, because it never lets a cancelled seat be sold again, and that an index cannot be justified on a small table: EXPLAIN ANALYZE only showed the difference after we generated about two hundred thousand rows.

Another problem was test data with fixed dates in October: after that month passed, every search returned nothing. Writing dates relative to CURRENT_DATE solved it.

If we started again, we would design the seat map per aircraft model instead of assuming six seats per row, and add fare classes. Next steps are real payment instead of the confirmation button, email notifications, roles for different staff members and deployment of the application to a cloud server.

DROP SCHEMA IF EXISTS public CASCADE;
CREATE SCHEMA public;

CREATE TABLE airports (
    airport_code CHAR(3)      PRIMARY KEY,
    airport_name VARCHAR(100) NOT NULL,
    city         VARCHAR(50)  NOT NULL,
    country      VARCHAR(50)  NOT NULL,
    CONSTRAINT chk_airport_code CHECK (airport_code ~ '^[A-Z]{3}$')
);

CREATE TABLE airplanes (
    plane_id    SERIAL      PRIMARY KEY,
    model       VARCHAR(50) NOT NULL,
    total_seats INT         NOT NULL,
    status      VARCHAR(20) NOT NULL DEFAULT 'active',
    CONSTRAINT chk_airplane_seats  CHECK (total_seats BETWEEN 1 AND 900),
    CONSTRAINT chk_airplane_status CHECK (status IN ('active', 'maintenance', 'retired'))
);

CREATE TABLE passengers (
    passenger_id SERIAL       PRIMARY KEY,
    full_name    VARCHAR(100) NOT NULL,
    passport_num VARCHAR(20)  NOT NULL UNIQUE,
    email        VARCHAR(100),
    phone        VARCHAR(20),
    created_at   TIMESTAMP    NOT NULL DEFAULT now(),
    CONSTRAINT chk_passenger_name     CHECK (length(btrim(full_name)) >= 2),
    CONSTRAINT chk_passenger_passport CHECK (passport_num ~ '^[A-Z0-9]{6,20}$'),
    CONSTRAINT chk_passenger_email    CHECK (email IS NULL OR email ~* '^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$'),
    CONSTRAINT chk_passenger_phone    CHECK (phone IS NULL OR phone ~ '^\+[0-9]{7,15}$')
);

CREATE TABLE flights (
    flight_id        SERIAL        PRIMARY KEY,
    origin_code      CHAR(3)       NOT NULL REFERENCES airports (airport_code),
    destination_code CHAR(3)       NOT NULL REFERENCES airports (airport_code),
    plane_id         INT           NOT NULL REFERENCES airplanes (plane_id),
    departure_time   TIMESTAMP     NOT NULL,
    arrival_time     TIMESTAMP     NOT NULL,
    base_price       NUMERIC(10,2) NOT NULL,
    CONSTRAINT chk_flight_route CHECK (origin_code <> destination_code),
    CONSTRAINT chk_flight_times CHECK (arrival_time > departure_time),
    CONSTRAINT chk_flight_price CHECK (base_price > 0)
);

CREATE TABLE bookings (
    booking_id   SERIAL        PRIMARY KEY,
    passenger_id INT           NOT NULL REFERENCES passengers (passenger_id),
    flight_id    INT           NOT NULL REFERENCES flights (flight_id),
    seat_number  VARCHAR(4)    NOT NULL,
    booking_date DATE          NOT NULL DEFAULT CURRENT_DATE,
    price_paid   NUMERIC(10,2) NOT NULL,
    status       VARCHAR(20)   NOT NULL DEFAULT 'PENDING',
    CONSTRAINT chk_booking_seat   CHECK (seat_number ~ '^[1-9][0-9]{0,2}[A-F]$'),
    CONSTRAINT chk_booking_price  CHECK (price_paid >= 0),
    CONSTRAINT chk_booking_status CHECK (status IN ('PENDING', 'CONFIRMED', 'CANCELLED'))
);

CREATE UNIQUE INDEX ux_bookings_active_seat
    ON bookings (flight_id, seat_number)
    WHERE status <> 'CANCELLED';

CREATE UNIQUE INDEX ux_bookings_active_passenger
    ON bookings (flight_id, passenger_id)
    WHERE status <> 'CANCELLED';

CREATE TABLE booking_logs (
    log_id     SERIAL      PRIMARY KEY,
    booking_id INT         NOT NULL REFERENCES bookings (booking_id) ON DELETE CASCADE,
    old_status VARCHAR(20),
    new_status VARCHAR(20) NOT NULL,
    changed_at TIMESTAMP   NOT NULL DEFAULT now(),
    changed_by VARCHAR(63) NOT NULL DEFAULT current_user,
    CONSTRAINT chk_log_new_status CHECK (new_status IN ('PENDING', 'CONFIRMED', 'CANCELLED'))
);

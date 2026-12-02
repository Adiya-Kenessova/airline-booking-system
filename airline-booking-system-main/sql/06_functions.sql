CREATE OR REPLACE FUNCTION register_passenger(
    p_full_name    VARCHAR,
    p_passport_num VARCHAR,
    p_email        VARCHAR,
    p_phone        VARCHAR
)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_id   INT;
    v_name VARCHAR;
BEGIN
    SELECT passenger_id, full_name INTO v_id, v_name
    FROM passengers
    WHERE passport_num = p_passport_num;

    IF NOT FOUND THEN
        INSERT INTO passengers (full_name, passport_num, email, phone)
        VALUES (p_full_name, p_passport_num, p_email, p_phone)
        RETURNING passenger_id INTO v_id;
    ELSIF lower(v_name) <> lower(p_full_name) THEN
        RAISE EXCEPTION 'Passport % is registered to a different name', p_passport_num;
    END IF;

    RETURN v_id;
END;
$$;

CREATE OR REPLACE FUNCTION find_flights(p_origin VARCHAR, p_destination VARCHAR)
RETURNS TABLE (
    flight_id       INT,
    departure_time  TIMESTAMP,
    arrival_time    TIMESTAMP,
    model           VARCHAR,
    base_price      NUMERIC,
    available_seats BIGINT
)
LANGUAGE sql
AS $$
    SELECT f.flight_id, f.departure_time, f.arrival_time, a.model, f.base_price,
           a.total_seats - COUNT(b.booking_id)
    FROM flights f
    JOIN airplanes a ON a.plane_id = f.plane_id
    LEFT JOIN bookings b ON b.flight_id = f.flight_id AND b.status <> 'CANCELLED'
    WHERE f.origin_code = p_origin
      AND f.destination_code = p_destination
      AND f.departure_time > now()
    GROUP BY f.flight_id, a.model, a.total_seats
    ORDER BY f.departure_time;
$$;

CREATE OR REPLACE FUNCTION free_seats(p_flight_id INT)
RETURNS TABLE (seat_number TEXT)
LANGUAGE sql
AS $$
    SELECT s.seat
    FROM flights f
    JOIN airplanes a ON a.plane_id = f.plane_id
    CROSS JOIN LATERAL generate_series(0, a.total_seats - 1) AS n
    CROSS JOIN LATERAL (SELECT (n / 6 + 1) || substr('ABCDEF', n % 6 + 1, 1) AS seat) s
    WHERE f.flight_id = p_flight_id
      AND s.seat NOT IN (
          SELECT b.seat_number FROM bookings b
          WHERE b.flight_id = p_flight_id AND b.status <> 'CANCELLED'
      )
    ORDER BY n;
$$;

CREATE OR REPLACE FUNCTION create_booking(p_passenger_id INT, p_flight_id INT, p_seat VARCHAR)
RETURNS INT
LANGUAGE plpgsql
AS $$
DECLARE
    v_capacity INT;
    v_taken    INT;
    v_id       INT;
BEGIN
    SELECT a.total_seats INTO v_capacity
    FROM flights f
    JOIN airplanes a ON a.plane_id = f.plane_id
    WHERE f.flight_id = p_flight_id
    FOR UPDATE OF f;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Flight % does not exist', p_flight_id;
    END IF;

    SELECT COUNT(*) INTO v_taken
    FROM bookings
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

CREATE OR REPLACE FUNCTION confirm_booking(p_booking_id INT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE bookings SET status = 'CONFIRMED'
    WHERE booking_id = p_booking_id AND status = 'PENDING';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking % is not pending', p_booking_id;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION cancel_booking(p_booking_id INT)
RETURNS VOID
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE bookings SET status = 'CANCELLED'
    WHERE booking_id = p_booking_id AND status <> 'CANCELLED';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Booking % is already cancelled', p_booking_id;
    END IF;
END;
$$;

CREATE OR REPLACE PROCEDURE expire_pending_bookings(p_days INT, INOUT p_expired INT DEFAULT 0)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE bookings SET status = 'CANCELLED'
    WHERE status = 'PENDING' AND booking_date < CURRENT_DATE - p_days;

    GET DIAGNOSTICS p_expired = ROW_COUNT;
END;
$$;
